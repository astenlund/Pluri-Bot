param([Parameter(Mandatory)][string]$UpdaterPath, [string]$Part = '1/1')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The cases of a mission repository on the shared harness, with the mission's package as the package under test. The case files are the files
# tests/Test-*.ps1 of the repository that PLURI_BOT_MISSION_ROOT names, loaded in the order of their names. Such a file only holds helper
# functions and Invoke-PluriBotCase calls. It finds the repository in $MissionRoot. When PLURI_BOT_INTEROP_PREVIOUS names the package of an
# earlier release, the interop cases run too, unless that release never looks for updates. A repository without cases of its own fails,
# because it would else pass on the interop cases.
$MissionRoot = [Environment]::GetEnvironmentVariable('PLURI_BOT_MISSION_ROOT')
if ([string]::IsNullOrEmpty($MissionRoot)) { throw 'PLURI_BOT_MISSION_ROOT names no mission repository. Run the cases with tools/Invoke-MissionSuite.ps1.' }
$interopPrevious = [Environment]::GetEnvironmentVariable('PLURI_BOT_INTEROP_PREVIOUS')
. (Join-Path $PSScriptRoot 'PluriBotHarness.ps1') -UpdaterPath $UpdaterPath -Part $Part
try {
    foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $MissionRoot 'tests') -Filter 'Test-*.ps1' -File -ErrorAction Ignore | Sort-Object Name)) { . $file.FullName }
    if ($script:CasesSelected -eq 0 -and -not (Test-PluriBotSuiteFiltered)) { Invoke-PluriBotCase 'mission repository declares cases of its own' { throw "$MissionRoot declares no case in tests/Test-*.ps1." } }
    if (-not [string]::IsNullOrEmpty($interopPrevious)) {
        # Every engine updates the mission dlss5. A mission other than dlss5 whose earlier release declares no release repository, as every
        # release before engine v6, has no updater. A candidate on such an engine has no update scopes either.
        $earlier = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($interopPrevious))
        $updates = $earlier.MissionId -ceq 'dlss5' -or ($null -ne (Get-Command Get-PluriBotUpdateScope -CommandType Function -ErrorAction Ignore) -and $null -ne (Get-PluriBotUpdateScope $earlier))
        if (-not $updates) { Write-Host "No interop case runs: the earlier release $($earlier.Version)-$($earlier.MissionVersion) declares no release repository, so its copies never update themselves." }
        else { . (Join-Path $PSScriptRoot 'Test-MissionInterop.ps1') }
    }
}
finally { Remove-PluriBotSuiteScratch }

exit (Complete-PluriBotSuite)
