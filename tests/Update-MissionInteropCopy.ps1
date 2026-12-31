param(
    [Parameter(Mandatory=$true)][string]$Previous,
    [Parameter(Mandatory=$true)][string]$Candidate,
    [Parameter(Mandatory=$true)][string]$Scratch,
    [Parameter(Mandatory=$true)][ValidateSet('stock', 'recorded', 'edited')][string]$Scenario
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by Test-MissionInterop.ps1. Runs the previous release's own updater, in this process, on a copy of the previous release, with the
# candidate as the latest release: the worker's fetch and staging, then the next launch's startup, which applies the staged release to the copy. Each scenario
# runs in its own child process, because dot-sourcing the previous release's payload defines its functions in this script's scope, and
# under its own isolated store, because the previous release is a release build that writes trust in any store. Recorded API responses
# stand in for GitHub, which the previous release honors only in a store holding the test-store marker. The scenarios are a copy that
# this machine holds no release record for (stock), a copy whose release this machine has recorded (recorded), and a copy whose mission
# an agent edited (edited). The result is one JSON line that describes the copy after the update.
if (Test-Path -LiteralPath $Scratch) { throw "The scratch folder already exists: $Scratch" }
$localAppData = Join-Path $Scratch 'localappdata'
$store = Join-Path $localAppData 'Pluri-Bot'
$game = Join-Path $Scratch 'game'
$responses = Join-Path $Scratch 'responses'
foreach ($folder in @($store, $game, $responses)) { New-Item -ItemType Directory -Force $folder | Out-Null }
[IO.File]::WriteAllText((Join-Path $store 'test-store.marker'), "isolated test store`r`n", [Text.ASCIIEncoding]::new())
$env:LOCALAPPDATA = $localAppData
[Environment]::SetEnvironmentVariable('PLURI_BOT_TEST_RECORDED_RESPONSES', $responses, 'Process')
$copy = Join-Path $game ([IO.Path]::GetFileName($Previous))

$definitions = & (Join-Path $PSScriptRoot '..\tools\Get-PayloadDefinitions.ps1') -Path $Previous
. ([scriptblock]::Create($definitions)) -SelfPath $copy
if ((Get-PluriBotStorePath) -cne [IO.Path]::GetFullPath($store)) { throw "The previous release resolves another store: $(Get-PluriBotStorePath)" }

$previousBytes = [IO.File]::ReadAllBytes($Previous)
$previousIdentity = Get-PluriBotBootstrapIdentity -Bytes $previousBytes -Strict
$candidateBytes = [IO.File]::ReadAllBytes($Candidate)
# Without -Strict, as the previous release's updater reads a release, because the candidate can declare fields that a later engine added.
$candidateIdentity = Get-PluriBotBootstrapIdentity -Bytes $candidateBytes
$copyBytes = $previousBytes
$editLine = 'Interop edit: an agent added this line, and the update must keep it.'
if ($Scenario -ceq 'edited') {
    $files = [ordered]@{}
    foreach ($name in $previousIdentity.MissionFiles.Keys) { $files[$name] = [byte[]]$previousIdentity.MissionFiles[$name] }
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $files['MISSION.md'] = $utf8.GetBytes($utf8.GetString($files['MISSION.md']).TrimEnd([char]13, [char]10) + "`r`n`r`n" + $editLine + "`r`n")
    $copyBytes = Set-PluriBotPackageSections -Bytes $previousBytes -Bodies ([ordered]@{ MISSION = (ConvertTo-PluriBotMissionBody $files) })
}
[IO.File]::WriteAllBytes($copy, $copyBytes)
$local = Read-PluriBotInstalledBootstrap -Path $copy -GamePath
$script:PluriBotExecutingIdentity = $local
$script:PluriBotExecutingEngineSha256 = $previousIdentity.EngineSha256

# The trust the copy's first use left: its engine version's engine, and for a recorded copy its release too, as the worker records it.
$lock = Enter-PluriBotBootstrapLock
try {
    Write-PluriBotEngineTrust $previousIdentity
    if ($Scenario -ceq 'recorded') { Write-PluriBotReleaseTrust $previousIdentity }
}
finally { Exit-PluriBotBootstrapLock $lock }

# The candidate as the latest release of the mission's repository, behind GitHub's asset redirect. An engine from v6 on reads the mission's
# repository from an update scope, and an earlier one updates only the mission dlss5.
$scope = if ($null -ne (Get-Command Get-PluriBotUpdateScope -CommandType Function -ErrorAction SilentlyContinue)) { Get-PluriBotUpdateScope $previousIdentity } else { $null }
if ($null -eq $scope -and $previousIdentity.MissionId -cne 'dlss5') { throw "The previous release cannot update the mission $($previousIdentity.MissionId): its engine or its PROJECT.json names no release repository." }
$api = if ($null -ne $scope) { $script:PluriBotRepositoryApi + $scope.Repository } else { $script:PluriBotReleaseApi }
$assetHost = 'https://' + $script:PluriBotReleaseAssetHosts[0] + '/github-production-release-asset/1/'
$name = [IO.Path]::GetFileName($Candidate)
$hash = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($candidateBytes))
$sum = [Text.Encoding]::ASCII.GetBytes($hash + '  ' + $name + "`n")
[IO.File]::WriteAllBytes((Join-Path $responses 'package.bin'), $candidateBytes)
[IO.File]::WriteAllBytes((Join-Path $responses 'sum.bin'), $sum)
$tag = 'v' + (Get-PluriBotPairKey $candidateIdentity)
$assets = @(
    [ordered]@{ id = 11; name = $name; size = $candidateBytes.Length; state = 'uploaded'; digest = ('sha256:' + $hash) },
    [ordered]@{ id = 12; name = ($name + '.sha256'); size = $sum.Length; state = 'uploaded'; digest = $null })
$latest = [ordered]@{ tag_name = $tag; draft = $false; prerelease = $false; assets = $assets }
[IO.File]::WriteAllText((Join-Path $responses 'latest.json'), ($latest | ConvertTo-Json -Depth 5 -Compress), [Text.UTF8Encoding]::new($false))
$index = [ordered]@{}
$index[$api + '/releases/latest'] = @{ status = 200; body = 'latest.json' }
$index[$api + '/releases/assets/11'] = @{ status = 302; location = ($assetHost + 'package') }
$index[$api + '/releases/assets/12'] = @{ status = 302; location = ($assetHost + 'sum') }
$index[$assetHost + 'package'] = @{ status = 200; body = 'package.bin' }
$index[$assetHost + 'sum'] = @{ status = 200; body = 'sum.bin' }
if ($null -ne $scope) {
    # The engine release that the vendor of the candidate's engine published, which such an engine checks before it takes the candidate.
    $engineBytes = ConvertTo-PluriBotEngineFormBytes $candidateBytes
    $engineSum = [Text.Encoding]::ASCII.GetBytes($candidateIdentity.EngineSha256 + "  engine.cmd`n")
    [IO.File]::WriteAllBytes((Join-Path $responses 'engine-sum.bin'), $engineSum)
    $engineAssets = @(
        [ordered]@{ id = 21; name = 'engine.cmd'; size = $engineBytes.Length; state = 'uploaded'; digest = ('sha256:' + $candidateIdentity.EngineSha256) },
        [ordered]@{ id = 22; name = 'engine.cmd.sha256'; size = $engineSum.Length; state = 'uploaded'; digest = $null })
    $engineRelease = [ordered]@{ tag_name = 'v' + $candidateIdentity.Version; draft = $false; prerelease = $false; assets = $engineAssets }
    [IO.File]::WriteAllText((Join-Path $responses 'engine-release.json'), ($engineRelease | ConvertTo-Json -Depth 5 -Compress), [Text.UTF8Encoding]::new($false))
    $vendorApi = $script:PluriBotRepositoryApi + $candidateIdentity.EngineVendor
    $index[$vendorApi + '/releases/tags/v' + $candidateIdentity.Version] = @{ status = 200; body = 'engine-release.json' }
    $index[$vendorApi + '/releases/assets/22'] = @{ status = 302; location = ($assetHost + 'engine-sum') }
    $index[$assetHost + 'engine-sum'] = @{ status = 200; body = 'engine-sum.bin' }
}
[IO.File]::WriteAllText((Join-Path $responses 'index.json'), ($index | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))

# The worker's fetch and staging, with the launching copy described as the worker describes it.
$self = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($copy))
$recordedOwn = $null -ne $self.State -and $null -ne $self.State.PSObject.Properties['OwnRelease'] -and $null -ne $self.State.OwnRelease
$release = if ($Scenario -ceq 'recorded') { Get-PluriBotPairKey $previousIdentity } else { 'none' }
$current = [pscustomobject]@{ Engine = $previousIdentity.Version; MissionVersion = [int]$self.MissionVersion; Release = $release; PublishedSha256 = $self.PublishedSha256; Unedited = $null -ne $self.State -and -not $self.State.MissionEdited -and -not $recordedOwn }
# An engine before v6 names no vendor.
if ($null -ne $self.PSObject.Properties['EngineVendor']) { $current | Add-Member -NotePropertyName EngineVendor -NotePropertyValue $self.EngineVendor }
$remote = if ($null -ne $scope) { Get-PluriBotRemoteCandidate -Scope $scope } else { Get-PluriBotRemoteCandidate }
$staging = Invoke-PluriBotRemoteStaging -Remote $remote -Current $current

# The next launch of the copy, which nobody can answer, as when its user does not watch the console.
$launching = Read-PluriBotInstalledBootstrap -Path $copy -GamePath
if ($previousIdentity.MissionId -ceq 'dlss5') { $null = Invoke-PluriBotStartupReconciliation -Path $copy -Executing $launching }
else { $null = Invoke-PluriBotMissionUpdate -Path $copy -Executing $launching }
$after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($copy))
$text = [Text.UTF8Encoding]::new($false).GetString($after.MissionFiles['MISSION.md'])
[ordered]@{
    staging = [string]$staging.State
    engineSha256 = [string]$after.EngineSha256
    candidateEngineSha256 = [string]$candidateIdentity.EngineSha256
    missionSha256 = [string]$after.MissionSha256
    previousMissionSha256 = [string]$previousIdentity.MissionSha256
    candidateMissionSha256 = [string]$candidateIdentity.MissionSha256
    publishedSha256 = [string]$after.PublishedSha256
    candidatePublishedSha256 = [string]$candidateIdentity.PublishedSha256
    missionEdited = [bool]($null -ne $after.State -and $after.State.MissionEdited)
    keepsEdit = $text.Contains($editLine)
} | ConvertTo-Json -Compress
