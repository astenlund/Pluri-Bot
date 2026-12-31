param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Tag,
    # A new folder. It gets tested\ with the package, its SHA-256 file and tested.json, and interop\ with the release to update, if any.
    [Parameter(Mandatory)][string]$OutputDirectory,
    # The package to check; by default the one that Build-MissionPackage.ps1 writes into build\.
    [string]$Package = '',
    # The published release that the interop cases update, instead of the latest one.
    [string]$InteropRelease = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The checks of a mission's package before its release, run by the release workflow on the package that it built from the candidate:
#  - The package is in published form, carries no build mark, has the file name that the mission declares, and its versions are those of -Tag.
#  - Its copies look for updates in the repository that releases it. A release with another repository could not be corrected by a later
#    one, because the copies would never see it. An engine before v6 has no update scopes, and only DLSS5-Bot's packages update on it.
#  - Its engine is the pinned engine, and a published Pluri-Bot release has that engine. The pin tool refused an engine that Pluri-Bot had
#    given up by then, and this check also refuses one that was given up after it was pinned.
#  - Against the latest published release of the repository, neither half of the version goes down, at least one goes up, and an unchanged
#    mission version has an unchanged mission. Copies take an update only under these rules.
# As long as GitHub reports no published release, the comparison with the latest release is skipped, and there is no release for the interop
# cases. A listing or a release that cannot be read stops the checks. Prints each refusal and exits 1 when there is any.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$OutputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $OutputDirectory) { throw "$OutputDirectory already exists." }
$mission = Read-Mission
$Package = if ($Package.Length -gt 0) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Package) } else { Join-Path $script:CandidateRepository ('build\' + $mission.PackageFile) }
$repository = Get-CandidateGitHubRepository
# The pinned engine reads the package, so nothing of the package runs before it is known to hold that engine.
$engine = Get-PinnedEngine
. ([scriptblock]::Create((& (Join-Path $PSScriptRoot 'Get-PayloadDefinitions.ps1') -Path $engine))) -SelfPath $engine
$identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($Package)) -Strict
$refusals = [Collections.Generic.List[string]]::new()

if ($identity.Sha256 -cne $identity.PublishedSha256) { $refusals.Add('The package is not in published form.') }
if ($null -ne $identity.Mark) { $refusals.Add("The package carries the $($identity.Mark) build mark, which no release carries.") }
if ($identity.MissionId -cne $mission.Id) { $refusals.Add("The package carries the mission $($identity.MissionId), not $($mission.Id).") }
if ($identity.PackageFile -cne $mission.PackageFile -or [IO.Path]::GetFileName($Package) -cne $mission.PackageFile) { $refusals.Add("The package's mission declares the file name $($identity.PackageFile), and the file is $([IO.Path]::GetFileName($Package)), not $($mission.PackageFile).") }
if ("v$($identity.Version)-$($identity.MissionVersion)" -cne $Tag) { $refusals.Add("The package is v$($identity.Version)-$($identity.MissionVersion), not $Tag.") }

if ($null -ne (Get-Command Get-PluriBotUpdateScope -CommandType Function -ErrorAction SilentlyContinue)) {
    $scope = Get-PluriBotUpdateScope $identity
    if ($null -eq $scope) { $refusals.Add("The package's mission declares no release repository, so its copies never look for updates. Add release_repository to PROJECT.json.") }
    elseif (-not (Test-PluriBotSameRepository $scope.Repository $repository)) { $refusals.Add("Copies of the package look for updates in $($scope.Repository), not in $repository, which would release it.") }
}
# An engine before v6 reads updates only for the mission dlss5, from the one repository that it names.
elseif ($identity.MissionId -ceq 'dlss5') {
    if ($script:PluriBotReleaseRepository -ine $repository) { $refusals.Add("Copies of the package look for updates in $script:PluriBotReleaseRepository, not in $repository, which would release it.") }
}
else { $refusals.Add("The pinned engine v$($identity.Version) never looks for updates of the mission $($identity.MissionId), so its copies would never update. Pin engine v6 or later and add release_repository to PROJECT.json.") }

$pin = Read-EnginePin
if ($identity.EngineSha256 -cne $pin.engine_sha256) { $refusals.Add("The package's engine $($identity.EngineSha256) is not the pinned engine $($pin.engine_sha256).") }
$engines = Read-PluriBotReleaseListing
$record = if ($pin.pluri_bot_tag -cmatch '\Av[1-9][0-9]{0,8}\z') { Read-PluriBotEngineRecord -Tag $pin.pluri_bot_tag }
$engineRefusal = Get-PluriBotEngineRefusal -Tag $pin.pluri_bot_tag -Record $record
if ($null -eq $engines) { $refusals.Add("Pluri-Bot's releases could not be listed, so the engine cannot be checked. Run the workflow again.") }
elseif ($null -ne $engineRefusal) { $refusals.Add($engineRefusal) }
elseif (@($engines | Where-Object { $_.tag -ceq $pin.pluri_bot_tag -and -not $_.draft }).Count -ne 1 -or $record.engine_sha256 -cne $pin.engine_sha256) { $refusals.Add("The pinned engine is not the engine of the published Pluri-Bot release $($pin.pluri_bot_tag).") }

$tested = Join-Path $OutputDirectory 'tested'
$interop = Join-Path $OutputDirectory 'interop'
$null = New-Item -ItemType Directory -Force -Path $tested
$download = {
    param([string]$Release, [string]$Directory)

    # A published release's package, which must have the SHA-256 that its release publishes.
    $null = New-Item -ItemType Directory -Force -Path $Directory
    & gh release download $Release --repo $repository --dir $Directory --pattern $mission.PackageFile --pattern ($mission.PackageFile + '.sha256') | Out-Host
    $file = Join-Path $Directory $mission.PackageFile
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $file) -or -not (Test-Path -LiteralPath ($file + '.sha256'))) { throw "The files $($mission.PackageFile) and $($mission.PackageFile).sha256 of the release $Release could not be read." }
    if ((([IO.File]::ReadAllText($file + '.sha256')).Trim() -split '\s+')[0] -cne (Get-FileSha256 $file)) { throw "The package of the release $Release does not have the SHA-256 that the release publishes." }

    return $file
}
$listing = Read-MissionListing -Repository $repository
$latest = Get-LatestMissionRelease -Repository $repository -Listing $listing
if ($InteropRelease.Length -gt 0 -and @($listing | Where-Object { $_.tag -ceq $InteropRelease -and -not $_.draft }).Count -ne 1) { $refusals.Add("The workflow file names $InteropRelease for the interop cases, which is no published release of $repository.") }
if ($null -eq $latest) { "$repository has no published release, so there is none to compare with and no interop case runs." }
else {
    $latestPath = & $download $latest (Join-Path $OutputDirectory 'latest')
    $published = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($latestPath)) -Strict
    $lower = $identity.Version -lt $published.Version -or $identity.MissionVersion -lt $published.MissionVersion
    $same = $identity.Version -eq $published.Version -and $identity.MissionVersion -eq $published.MissionVersion
    if ($lower -or $same) { $refusals.Add("$Tag is not higher than the latest release $latest in one half and at least as high in the other.$(if ($latest -ceq $Tag) { ' It is already published. When a later step of its run failed, rerun only the failed jobs.' })") }
    elseif ($identity.MissionVersion -eq $published.MissionVersion -and $identity.MissionSha256 -cne $published.MissionSha256) { $refusals.Add("The mission differs from the one of the latest release $latest, but its version is still $($identity.MissionVersion). Raise mission_version in PROJECT.json.") }
    if ($refusals.Count -eq 0) { $null = & $download $(if ($InteropRelease.Length -gt 0) { $InteropRelease } else { $latest }) $interop }
}

foreach ($refusal in $refusals) { "REFUSED $refusal" }
if ($refusals.Count -gt 0) { exit 1 }
[IO.File]::Copy($Package, (Join-Path $tested $mission.PackageFile))
[IO.File]::WriteAllText((Join-Path $tested ($mission.PackageFile + '.sha256')), $identity.Sha256 + '  ' + $mission.PackageFile + "`n", [Text.UTF8Encoding]::new($false))
Write-CandidateRecord -Path (Join-Path $tested 'tested.json') -Record ([ordered]@{ commit = (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]; tag = $Tag; latest = $latest; package_file = $mission.PackageFile; package_sha256 = $identity.Sha256 })
"PACKAGE CHECKS PASSED for $Tag, sha256 $($identity.Sha256)"
