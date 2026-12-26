param([Parameter(Mandatory)][string]$Run, [Parameter(Mandatory)][string]$Attempt, [Parameter(Mandatory)][string]$Commit, [Parameter(Mandatory)][string]$OutputPath, [int]$Minutes = 180, [int]$PollSeconds = 30)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release job once the user has approved the release, which may happen while the tests still run: waits until the test job of
# this run has ended, and goes on only when that job passed. It then appends the commit of main that the test job saw and the hashes of
# the tested build to -OutputPath as step outputs. The test job uploads them as its last step, and Push-EngineTag.ps1 refuses to tag
# without them. A question that GitHub does not answer is asked again until -Minutes have passed, and then the wait fails.
# GitHub's list of the jobs of an attempt also holds a job that the attempt did not run again, with its earlier result, so a rerun of only
# the release job finds the tests that passed before.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
$path = 'repos/' + $script:PluriBotReleaseRepository + '/actions/runs/' + $Run
$clock = [Diagnostics.Stopwatch]::StartNew()

# The answer to a question about the run, or $null when GitHub did not answer it.
function Read-RunAnswer {
    param([Parameter(Mandatory)][string]$Question)

    $text = & gh api ($path + $Question) | Out-String
    if ($LASTEXITCODE -ne 0) { return $null }
    try { return $text | ConvertFrom-Json }
    catch { return $null }
}

function Wait-NextQuestion {
    param([Parameter(Mandatory)][string]$Reason)

    if ($clock.Elapsed.TotalMinutes -ge $Minutes) { throw "$Reason after $Minutes minutes. This job stopped before its tag step. Rerun the failed jobs." }
    Start-Sleep -Seconds $PollSeconds
}

while ($true) {
    $answer = Read-RunAnswer "/attempts/$Attempt/jobs?per_page=100"
    $test = @(if ($null -ne $answer) { $answer.jobs | Where-Object { $_.name -ceq 'test' } })
    if ($test.Count -eq 1 -and $test[0].status -ceq 'completed') { break }
    Wait-NextQuestion 'The test job was not seen to end'
}
if ($test[0].conclusion -cne 'success') { throw "The test job ended with '$($test[0].conclusion)', so this job stopped before its tag step." }

# Each attempt that runs the tests again uploads its own result, and the newest is the one of the test job above.
while ($true) {
    $answer = Read-RunAnswer '/artifacts?per_page=100'
    $newest = if ($null -ne $answer) { $answer.artifacts | Where-Object { $_.name -cmatch '\Atested-candidate-[1-9][0-9]*\z' } | Sort-Object { [int]($_.name -creplace '\D') } | Select-Object -Last 1 }
    if ($null -ne $newest) { break }
    Wait-NextQuestion 'The result of the test job was not listed'
}
$folder = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-tested-' + [Guid]::NewGuid().ToString('N'))
try {
    while ($true) {
        $null = New-Item -ItemType Directory -Force $folder
        $null = & gh run download $Run --repo $script:PluriBotReleaseRepository --name $newest.name --dir $folder
        if ($LASTEXITCODE -eq 0) { break }
        # gh refuses to replace a file that a download cut short has left.
        Remove-Item -LiteralPath $folder -Recurse -Force
        Wait-NextQuestion 'The result of the test job could not be downloaded'
    }
    $tested = Get-Content -LiteralPath (Join-Path $folder 'tested.json') -Raw | ConvertFrom-Json
}
finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
if ($tested.commit -cne $Commit) { throw "The test job tested $($tested.commit), not the candidate $Commit, so this job stopped before its tag step." }
[IO.File]::AppendAllLines($OutputPath, [string[]]@("main=$($tested.main)", "engine_sha256=$($tested.engine_sha256)", "base_sha256=$($tested.base_sha256)"))
"The tests of $Commit passed."
