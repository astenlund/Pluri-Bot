param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][string]$Tested)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow of a mission once the tag exists: creates the release as a draft with the tested package and its SHA-256 file,
# reads the draft's files back, checks that Pluri-Bot has not given up the pinned engine since the tests and that the latest release is
# still the one that the tests used, and publishes the draft as the latest release. A rerun keeps a draft that holds the tested files,
# uploads a file that the draft lacks or whose upload GitHub cut off, and accepts a release that is already published with the tested files.
# It stops over other bytes and over a draft with any other file.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
. (Join-Path $PSScriptRoot 'Release-Draft.ps1')
$Tested = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Tested)
$result = Read-TestedMission -Folder $Tested
if ($result.tag -cne $Tag) { throw "The tests covered $($result.tag), not $Tag." }
$repository = Get-CandidateGitHubRepository
$names = @($result.package_file, ($result.package_file + '.sha256'))
$pair = $Tag.Substring(1).Split('-')
$title = $repository.Split('/')[1] + ' ' + $Tag
$notes = $title + ': engine version ' + $pair[0] + ', mission version ' + $pair[1] + '. Package SHA-256 ' + $result.package_sha256 + '.'
$draft = Save-ReleaseDraft -Repository $repository -Tag $Tag -Directory $Tested -Names $names -Title $title -Notes $notes -AllowPublished
foreach ($name in $draft.Uploaded) { "uploaded $name to the draft $Tag" }
Assert-ReleaseFiles -Repository $repository -Tag $Tag -Directory $Tested -Names $names -Published:($draft.State -ceq 'published')
if ($draft.State -ceq 'published') { "The release $Tag is already published with the tested package."; exit 0 }
$others = @($draft.Assets | Where-Object { $_ -cnotin $names })
if ($others.Count -gt 0) { throw "The draft $Tag also holds $($others -join ', '), which this release does not publish; remove the draft and run the release again." }
Assert-PinnedEngine
Assert-LatestMissionRelease -Repository $repository -Tested $result
& gh release edit $Tag --repo $repository --draft=false --latest | Out-Host
if ($LASTEXITCODE -ne 0) { throw "Publishing $Tag failed." }
"published $Tag, sha256 $($result.package_sha256)"
