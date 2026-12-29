param([Parameter(Mandatory)][string]$MissionRoot)
Set-StrictMode -Version Latest

# Dot-sourced by the tools that build, check and release the mission of the mission repository at -MissionRoot. The repository needs no
# settings file: its one mission folder names the mission ID, PROJECT.json there names the mission version and the package file,
# engine/pin.json names the engine, and Git knows the repository on GitHub. docs/mission-repositories.md describes such a repository.
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $MissionRoot
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')

function Read-Mission {
    # What the repository declares about its mission and its engine. The engine checks the project file itself when it assembles the package,
    # so this reads only what the tools need to find their way.
    $folders = @(Get-ChildItem -LiteralPath $script:CandidateRepository -Directory -Filter 'mission-*')
    if ($folders.Count -ne 1) { throw "A mission repository holds one folder named mission-<id>, but $script:CandidateRepository holds $($folders.Count)." }
    $project = Get-Content -LiteralPath (Join-Path $folders[0].FullName 'PROJECT.json') -Raw | ConvertFrom-Json -AsHashtable
    if ($folders[0].Name -cne ('mission-' + $project['mission_id'])) { throw "The folder $($folders[0].Name) holds the mission '$($project['mission_id'])', so its name must be mission-$($project['mission_id'])." }
    # The engine has a default name for a mission that declares none, but the packages of several repositories would then share that name.
    if ([string]::IsNullOrEmpty($project['package_file'])) { throw "$($folders[0].Name)/PROJECT.json declares no package_file, the file name that the package is published and runs under." }
    # The form that the engine requires. The tools put the name into paths that they delete and write before the engine sees it.
    if ($project['package_file'] -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,59}[.]cmd\z') { throw "$($folders[0].Name)/PROJECT.json declares the package_file '$($project['package_file'])', which is not a file name of the form Name.cmd." }
    # The engine accepts such a name, but GitHub joins the periods in the name of a release file, and the tag exists by then.
    if ($project['package_file'].Contains('..')) { throw "$($folders[0].Name)/PROJECT.json declares the package_file '$($project['package_file'])', which holds two periods in a row. GitHub would change that name in the release." }

    return [pscustomobject]@{
        Folder = $folders[0].FullName
        Id = $project['mission_id']
        Version = $project['mission_version']
        PackageFile = $project['package_file']
    }
}

function Read-EnginePin {
    # The published Pluri-Bot release that the vendored engine comes from. A new repository has none until Update-EnginePin.ps1 has run.
    $path = Join-Path $script:CandidateRepository 'engine\pin.json'
    if (-not (Test-Path -LiteralPath $path)) { throw "$script:CandidateRepository pins no engine. Run Update-EnginePin.ps1 first." }

    return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -DateKind String
}

function Get-PinnedEngine {
    # The path of the vendored engine, once its bytes are those that the pin names.
    $engine = [IO.Path]::GetFullPath((Join-Path $script:CandidateRepository 'engine\engine.cmd'))
    $pin = Read-EnginePin
    $sha256 = Get-FileSha256 $engine
    if ($sha256 -cne $pin.engine_sha256) { throw "The vendored engine $sha256 does not match its pin $($pin.engine_sha256)." }

    return $engine
}

function Assert-PinnedEngine {
    # Pluri-Bot can give up the pinned engine at any time, so the tag step and the publication ask again after the tests.
    $tag = (Read-EnginePin).pluri_bot_tag
    $refusal = Get-PluriBotEngineRefusal -Tag $tag -Record (Read-PluriBotEngineRecord -Tag $tag)
    if ($null -ne $refusal) { throw $refusal }
}

function Get-FileSha256 {
    param([Parameter(Mandatory)][string]$Path)

    return [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Path)))
}

function Get-LatestMissionRelease {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Listing)

    # The tag of the release that GitHub names as the latest, which is the one that every copy reads, or $null when the repository has no
    # published release. -Listing is the repository's release listing, which tells the two apart, because GitHub answers the question for the
    # latest release with the same error when there is none and when something else is wrong.
    if (@($Listing | Where-Object { -not $_.draft }).Count -eq 0) { return $null }
    $latest = (& gh api ('repos/' + $Repository + '/releases/latest') --jq '.tag_name' | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $latest.Length -eq 0) { throw "GitHub did not name the latest release of $Repository. Run the workflow again." }

    return $latest
}

function Read-MissionListing {
    param([Parameter(Mandatory)][string]$Repository)

    $listing = Read-PluriBotReleaseListing -Repository $Repository
    if ($null -eq $listing) { throw "The releases of $Repository could not be listed. Run the workflow again." }

    return ,$listing
}

function Read-TestedMission {
    param([Parameter(Mandatory)][string]$Folder)

    # What the test job kept: the tested package, its SHA-256 file and tested.json, which names the commit, the tag, the package and the
    # release that was the latest one during the tests ($null when there was none).
    $tested = Get-Content -LiteralPath (Join-Path $Folder 'tested.json') -Raw | ConvertFrom-Json -DateKind String
    $sha256 = Get-FileSha256 (Join-Path $Folder $tested.package_file)
    if ($sha256 -cne $tested.package_sha256) { throw "The package in $Folder has SHA-256 $sha256, not the tested $($tested.package_sha256)." }

    return $tested
}

function Assert-LatestMissionRelease {
    param([Parameter(Mandatory)][string]$Repository, [Parameter(Mandatory)]$Tested)

    # The version check and the interop cases compared the candidate with the release that was the latest one at that time.
    $latest = Get-LatestMissionRelease -Repository $Repository -Listing (Read-MissionListing -Repository $Repository)
    if ($latest -cne $Tested.latest) { throw "The latest release is now $($latest ?? 'missing'), but the tests used $($Tested.latest ?? 'no earlier release'). Rerun all jobs of this run, so that the tests use it." }
}
