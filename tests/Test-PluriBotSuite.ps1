param(
    [string]$UpdaterPath = (Join-Path $PSScriptRoot '..\build\Pluri-Bot.cmd'),
    # How many processes share the cases; 0 takes one for every two logical processors. Each of the two suites gets at least one, so a
    # run always starts at least two.
    [int]$Workers = 0,
    # How long the run may take before the suite ends the processes that still run and counts them as failed.
    [int]$Minutes = 60,
    # Another suite file to deal out to the processes instead of the two suites of this repository.
    [string]$Cases = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The whole release suite: the base cases (Test-PluriBotBase.ps1) and the engine cases (Test-PluriBotEngine.ps1). Each suite is dealt
# out in parts that run side by side, each part in its own process with its own isolated store. It prints each part's output once the
# part has ended, then every failure, then one verdict line for the whole run. A part that ends without a verdict of its own counts as
# failed, so a crash or a hang never reads as a pass. A run that a filter restricts ends with PARTIAL RUN PASSED instead of ALL TESTS
# PASSED, so it never reads as a pass of the whole suite. A run without a failure in which a case declared itself skipped ends with
# PASSED WITH SKIPPED CASES and names each such case with its reason. The verdict of a failing run names them after its counts. Run
# this file only through tools/Invoke-SuiteOffscreen.ps1, whose default suite it is, or for a mission through Test-MissionSuite.ps1.
if ($Workers -le 0) { $Workers = [int][Math]::Floor([Environment]::ProcessorCount / 2) }
$baseParts = [Math]::Max(1, [int][Math]::Floor($Workers / 4))
$partCounts = [ordered]@{}
if ($Cases.Length -gt 0) { $partCounts[$Cases] = [Math]::Max(1, $Workers) }
else {
    $partCounts['Test-PluriBotBase.ps1'] = $baseParts
    $partCounts['Test-PluriBotEngine.ps1'] = [Math]::Max(1, $Workers - $baseParts)
}

# The lines of a file that a process left behind by a part may still hold open for writing.
function Read-PluriBotPartLines {
    param([Parameter(Mandatory=$true)][string]$Path)

    $stream = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
    $reader = [IO.StreamReader]::new($stream)
    try { return @($reader.ReadToEnd() -split '\r?\n' | Where-Object { $_.Trim().Length -gt 0 }) }
    finally { $reader.Dispose() }
}

$filtered = -not ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_FILE_FILTER')) -and [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_CASE_FILTER')))
$UpdaterPath = [IO.Path]::GetFullPath($UpdaterPath)
$outputs = Join-Path $env:LOCALAPPDATA ('Pluri-Bot\test-runs\output-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Force $outputs
Write-Host "While it runs, each part writes its output to a file in $outputs."
# A part of a filtered run names its own pass partial, so the runner takes no other passing verdict from it.
$passing = if ($filtered) { '^PARTIAL RUN PASSED \((\d+)\): ' } else { '^ALL TESTS PASSED \((\d+)\)$' }
$prefix = if ($filtered) { 'PARTIAL RUN ' } else { '' }
$skipping = '^' + $prefix + 'PASSED WITH SKIPPED CASES \((\d+) passed, \d+ skipped\): .+$'
$running = [Collections.Generic.List[object]]::new()
$clock = [Diagnostics.Stopwatch]::StartNew()
$passed = 0
$skips = [Collections.Generic.List[string]]::new()
$failures = [Collections.Generic.List[string]]::new()
try {
    foreach ($suite in $partCounts.Keys) {
        for ($number = 1; $number -le $partCounts[$suite]; $number++) {
            $part = "$number/$($partCounts[$suite])"
            $output = Join-Path $outputs ("$([IO.Path]::GetFileNameWithoutExtension($suite))-$number.txt")
            $errors = [IO.Path]::ChangeExtension($output, '.errors.txt')
            $arguments = '-NoProfile -NonInteractive -File "{0}" -UpdaterPath "{1}" -Part {2}' -f (Join-Path $PSScriptRoot $suite), $UpdaterPath, $part
            $process = Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList $arguments -NoNewWindow -PassThru -RedirectStandardOutput $output -RedirectStandardError $errors
            # The exit code stays readable after the process ends only when its handle was opened while it ran.
            $null = $process.Handle
            $running.Add([pscustomobject]@{ Name = "$suite $part"; Process = $process; Output = $output; Errors = $errors })
        }
    }
    foreach ($worker in $running) {
        $left = [Math]::Max(0, [long]$Minutes * 60000 - $clock.ElapsedMilliseconds)
        $ended = $worker.Process.WaitForExit([int]$left)
        if (-not $ended) { $worker.Process.Kill($true); $null = $worker.Process.WaitForExit(60000) }
        $lines = @(Read-PluriBotPartLines $worker.Output)
        # Interpolated, so that a part that printed nothing has an empty verdict rather than a null one.
        $verdict = "$($lines | Select-Object -Last 1)"
        Write-Host "PART $($worker.Name)"
        # A part prints each skipped case as it happens, so a skip counts here even when the part ends without a verdict.
        foreach ($line in $lines) {
            if ($line.StartsWith('FAIL ', [StringComparison]::Ordinal)) { break }
            if ($line.StartsWith('SKIP ', [StringComparison]::Ordinal)) { $skips.Add($line.Substring(5)) }
        }
        # A part lists its failures directly before its verdict, each of them possibly over several lines. They are kept for the end.
        $failing = $false
        foreach ($line in ($lines | Select-Object -SkipLast 1)) {
            if ($line.StartsWith('FAIL ', [StringComparison]::Ordinal)) { $failing = $true; $failures.Add($line) }
            elseif ($failing) { $failures[$failures.Count - 1] += [Environment]::NewLine + $line }
            else { Write-Host $line }
        }
        foreach ($line in @(Read-PluriBotPartLines $worker.Errors)) { Write-Host $line }
        if (-not $ended) { $failures.Add("FAIL $($worker.Name): it still ran after $Minutes minutes and was stopped. Its last line: $verdict") }
        elseif ($worker.Process.ExitCode -eq 0 -and $verdict -cmatch $passing) { $passed += [int]$Matches[1] }
        elseif ($worker.Process.ExitCode -eq 0 -and $verdict -cmatch $skipping) { $passed += [int]$Matches[1] }
        elseif ($worker.Process.ExitCode -ne 0 -and $failing -and $verdict -cmatch '^\d+ FAILED, (\d+) PASSED(?:, \d+ SKIPPED: .+)?$') { $passed += [int]$Matches[1] }
        elseif ($worker.Process.ExitCode -eq 0 -and $verdict.StartsWith('NO CASES IN THIS PART', [StringComparison]::Ordinal)) { continue }
        elseif ($filtered -and $verdict.StartsWith('NO CASES RAN', [StringComparison]::Ordinal)) { continue }
        else { $failures.Add("FAIL $($worker.Name): it ended without a verdict (exit $($worker.Process.ExitCode)). Its last line: $verdict") }
    }
}
finally {
    foreach ($worker in $running) { if (-not $worker.Process.HasExited) { $worker.Process.Kill($true) } }
    Remove-Item -LiteralPath $outputs -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
    foreach ($failure in $failures) { Write-Host $failure }
    Write-Host "$($failures.Count) FAILED, $passed PASSED$(if ($skips.Count -gt 0) { ", $($skips.Count) SKIPPED: $($skips -join '; ')" })"
    exit 1
}
if ($passed + $skips.Count -eq 0) {
    Write-Host 'NO CASES RAN: the run selected nothing.'
    exit 1
}
if ($skips.Count -gt 0) { Write-Host "${prefix}PASSED WITH SKIPPED CASES ($passed passed, $($skips.Count) skipped): $($skips -join '; ')" }
elseif ($filtered) { Write-Host "PARTIAL RUN PASSED ($passed): a filter selected the cases, so this run does not show that the whole suite passes." }
else { Write-Host "ALL TESTS PASSED ($passed)" }
exit 0
