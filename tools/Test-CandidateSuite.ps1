param(
    [Parameter(Mandatory)][string]$Commit,
    [Parameter(Mandatory)][string]$OutputPath,
    # What runs the suite; by default the off-screen runner, or for a mission repository Invoke-MissionSuite.ps1, which uses that runner.
    [string]$Runner = '',
    # A mission repository, the package under test, and the earlier release that the interop cases update, if there is one.
    [string]$Root = '',
    [string]$Package = '',
    [string]$Previous = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by a release workflow after the release-candidate build: runs the whole release suite off screen on that build and passes only when
# the runner exits with code 0, the output of this run ends with ALL TESTS PASSED, and the checkout still is the clean candidate commit,
# because the suite reads the case files and the release records while it runs. With -Root, the suite is the one of that mission
# repository, and without it the one of this repository. A filter variable would leave cases out, so it refuses one.
# The runner machine does nothing else, so the suite gets one process for each logical processor, twice its default share.
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $Root
$OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
if ($Runner.Length -eq 0) { $Runner = Join-Path $PSScriptRoot $(if ($Root.Length -gt 0) { 'Invoke-MissionSuite.ps1' } else { 'Invoke-SuiteOffscreen.ps1' }) }
$arguments = if ($Root.Length -gt 0) { @('-Root', $script:CandidateRepository, '-Package', $Package) + @(if ($Previous.Length -gt 0) { '-Previous', $Previous }) } else { @('-UpdaterPath', (Join-Path $script:CandidateRepository 'build\Pluri-Bot.cmd')) }
# The Pluri-Bot build is an ignored folder of a checkout whose other ignored files the build reads; a mission's build reads tracked files.
$watched = if ($Root.Length -gt 0) { @() } else { @('--ignored', '--', 'engine', 'missions/hello-world', 'tools', 'tests', 'records/releases') }
foreach ($name in @('PLURI_BOT_TEST_FILE_FILTER', 'PLURI_BOT_TEST_CASE_FILTER')) {
    if (-not [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable($name))) { throw "$name is set, so the suite would leave cases out." }
}
# The runner cannot always start the suite, and an output file of an earlier run must not read as this run's.
if (Test-Path -LiteralPath $OutputPath) { throw "$OutputPath already exists." }
$clock = [Diagnostics.Stopwatch]::StartNew()
& pwsh -NoProfile -File $Runner @arguments -OutputPath $OutputPath -Workers ([Environment]::ProcessorCount) -Minutes 120
$code = $LASTEXITCODE
$lines = @(if (Test-Path -LiteralPath $OutputPath) { Get-Content -LiteralPath $OutputPath | Where-Object { $_.Trim().Length -gt 0 } })
$lines | Select-Object -Last 60
$verdict = "$($lines | Select-Object -Last 1)"
if ($code -ne 0 -or $verdict -cnotmatch '\AALL TESTS PASSED \(\d+\)\z') { throw "The release suite did not pass: exit code $code, last line '$verdict'." }
$head = (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]
$status = Invoke-CandidateGit (@('status', '--porcelain', '--untracked-files=all') + $watched)
if ($head -cne $Commit -or $status.Count -gt 0) { throw "The checkout changed while the suite ran: HEAD is $head, and Git lists $($status.Count) changed files." }
"The release suite passed on $Commit in $([Math]::Round($clock.Elapsed.TotalMinutes, 1)) minutes."
