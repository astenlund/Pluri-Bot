param([Parameter(Mandatory)][string]$UpdaterPath, [int]$Workers = 0, [int]$Minutes = 60)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The suite of a mission repository: deals the cases of Test-MissionCases.ps1 out to processes that run side by side, as the release suite of
# this repository does with its own. tools/Invoke-MissionSuite.ps1 runs it through the off-screen runner and names the mission repository
# in PLURI_BOT_MISSION_ROOT.
& (Join-Path $PSScriptRoot 'Test-PluriBotSuite.ps1') -UpdaterPath $UpdaterPath -Cases 'Test-MissionCases.ps1' -Workers $Workers -Minutes $Minutes
exit $LASTEXITCODE
