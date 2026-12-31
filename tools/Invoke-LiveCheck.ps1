param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Tag,
    # The package that was published as -Tag; by default the one that Build-MissionPackage.ps1 writes into build\.
    [string]$Package = '',
    [int]$Minutes = 20,
    [int]$PollSeconds = 60
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The live check of a published mission release: the package itself reads and verifies the latest release on GitHub, through the reader that
# every copy uses, and must find the release -Tag with its own bytes. The engine runs this check only from the shared copy in its store, so
# the package runs as the shared copy of a scratch store, and this machine's own store stays untouched. GitHub can still name the previous
# release for a while, and the reader asks GitHub without a sign-in, whose limit a hosted runner shares with other jobs, so every other
# answer than a pass is asked again until -Minutes have passed. The exception is an engine that refuses to run the check from this package,
# because it allows the check only under another file name, or because the mission declares no release repository. The engine reads only the
# releases of the repository that the mission updates from, so a package that is released elsewhere cannot pass.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$Package = if ($Package.Length -gt 0) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Package) } else { Join-Path $script:CandidateRepository ('build\' + (Read-Mission).PackageFile) }
$sha256 = Get-FileSha256 $Package
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-live-' + [Guid]::NewGuid().ToString('N'))
$copy = Join-Path $scratch ('Pluri-Bot\' + [IO.Path]::GetFileName($Package))
# cmd expands the variable once, so a percent sign in the path stays as it is.
$info = [Diagnostics.ProcessStartInfo]::new('cmd.exe', '/d /s /c ""%PLURI_BOT_LIVE_CHECK_COPY%" --internal-live-check"')
$info.Environment['PLURI_BOT_LIVE_CHECK_COPY'] = $copy
$info.Environment['LOCALAPPDATA'] = $scratch
$info.UseShellExecute = $false
$info.CreateNoWindow = $true
$info.RedirectStandardInput = $true
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
# One question to the package. Returns nothing when it passed, and otherwise what was wrong.
$ask = {
    $process = [Diagnostics.Process]::Start($info)
    try {
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(300000)) { $process.Kill($true); return 'the package did not answer within five minutes' }
        $process.WaitForExit()
        $line = @($stdout.Result -split "`r?`n" | Where-Object { $_.StartsWith('{', [StringComparison]::Ordinal) }) | Select-Object -Last 1
        $report = try { $line | ConvertFrom-Json -AsHashtable -DateKind String } catch { $null }
        # Such an engine prints its usage and ends with this exit code, before it asks GitHub anything.
        if ($report -isnot [Collections.IDictionary] -and $process.ExitCode -eq 2 -and $stderr.Result.StartsWith('Usage: ', [StringComparison]::Ordinal)) { throw "The engine of this package refuses to run the live check of $Tag, so asking again cannot help: $($stderr.Result.Trim()) The release stays published." }
        if ($report -isnot [Collections.IDictionary]) { return "the package ended with exit code $($process.ExitCode) and without a report: $($stderr.Result.Trim())" }
        if ($process.ExitCode -eq 0 -and $report['outcome'] -ceq 'current' -and $report['tag'] -ceq $Tag -and $report['release_sha256'] -ceq $sha256) { return }

        return "the package ended with exit code $($process.ExitCode) and reported $line"
    }
    finally { $process.Dispose() }
}
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $copy)
    [IO.File]::Copy($Package, $copy)
    while ($true) {
        $problem = & $ask
        if ($null -eq $problem) { break }
        "$([int]$clock.Elapsed.TotalSeconds) s: $problem"
        if ($clock.Elapsed.TotalMinutes -ge $Minutes) { throw "The live check of $Tag did not pass within $Minutes minutes: $problem. The release stays published. Rerun the failed jobs, or release a fix under a higher version if the release is bad." }
        Start-Sleep -Seconds $PollSeconds
    }
}
finally { Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue }
"The live check passed after $([int]$clock.Elapsed.TotalSeconds) seconds: copies find $Tag, sha256 $sha256."
