param(
    [Parameter(Mandatory)][string]$Root,
    # The package under test; by default the one that Build-MissionPackage.ps1 writes into build\.
    [string]$Package = '',
    # The package of an earlier release. When it is given, the interop cases run too, in which that release updates itself to -Package.
    [string]$Previous = '',
    [string]$OutputPath = '',
    # The suite's own limits; 0 leaves each at the suite's default.
    [int]$Workers = 0,
    [int]$Minutes = 0,
    # Only restores the console host setting that a killed run left changed.
    [switch]$RestoreOnly,
    [string]$Runner = (Join-Path $PSScriptRoot 'Invoke-SuiteOffscreen.ps1')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Runs the test cases of a mission repository on Pluri-Bot's harness and its off-screen runner. The cases are the files tests/Test-*.ps1 of
# that repository. The filters PLURI_BOT_TEST_FILE_FILTER and PLURI_BOT_TEST_CASE_FILTER select cases for a partial run. Prints the
# failures and the verdict, and ends with the exit code of the suite. The whole output goes to -OutputPath.
if ($RestoreOnly) {
    & pwsh -NoProfile -File $Runner -RestoreOnly
    exit $LASTEXITCODE
}
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$resolve = { param([string]$Path) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path) }
$Package = if ($Package.Length -gt 0) { & $resolve $Package } else { Join-Path $script:CandidateRepository ('build\' + (Read-Mission).PackageFile) }
$OutputPath = if ($OutputPath.Length -gt 0) { & $resolve $OutputPath } else { Join-Path $script:CandidateRepository 'build\suite-output.txt' }
if ($Previous.Length -gt 0) { $Previous = & $resolve $Previous }
foreach ($file in @($Package, $Previous)) { if ($file.Length -gt 0 -and -not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "There is no package at $file." } }
# The runner cannot always start the suite, and the output of an earlier run must not read as this run's.
Remove-Item -LiteralPath $OutputPath -Force -ErrorAction Ignore
$null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutputPath)

$variables = [ordered]@{ PLURI_BOT_MISSION_ROOT = $script:CandidateRepository; PLURI_BOT_INTEROP_PREVIOUS = $Previous }
$saved = @{}
$limits = @(if ($Workers -gt 0) { '-Workers', $Workers }) + @(if ($Minutes -gt 0) { '-Minutes', $Minutes })
try {
    foreach ($name in $variables.Keys) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name, $variables[$name])
    }
    & pwsh -NoProfile -File $Runner -UpdaterPath $Package -OutputPath $OutputPath -Suite (Join-Path $PSScriptRoot '..\tests\Test-MissionSuite.ps1') @limits | Out-Null
    $code = $LASTEXITCODE
}
finally { foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) } }
$lines = @(if (Test-Path -LiteralPath $OutputPath) { Get-Content -LiteralPath $OutputPath | Where-Object { $_.Trim().Length -gt 0 } })
$failure = [Array]::FindIndex([string[]]$lines, [Predicate[string]] { param($Line) $Line.StartsWith('FAIL ', [StringComparison]::Ordinal) })
if ($lines.Count -eq 0) { "The suite wrote no output to $OutputPath." }
elseif ($failure -ge 0) { $lines[$failure..($lines.Count - 1)] }
else { $lines[-1] }
exit $code
