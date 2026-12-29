param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Branch, [Parameter(Mandatory)][string]$Commit, [Parameter(Mandatory)][string]$Tested)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow of a mission once the user has approved the release and the tests have passed. It pushes the tested commit to
# main and as the tag v<engine>-<mission> in one atomic push, so neither can land without the other. The workflow adds no commit, so the tag
# marks the tested commit itself. The tag can never be moved or deleted, so the tool first checks that the kept package is the tested one,
# that the branch still names the candidate, that main holds nothing that the candidate lacks, that Pluri-Bot has not given up the pinned engine
# since the tests, and that the latest release is still the one that the tests used. A rerun after the push finds the tag on the same commit and goes on from it.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$Tested = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Tested)
$tag = Get-CandidateTag $Branch -Mission
$result = Read-TestedMission -Folder $Tested
if ($result.commit -cne $Commit -or $result.tag -cne $tag) { throw "The tests covered $($result.tag) at $($result.commit), not $tag at $Commit." }
$tagged = Get-CandidateRemoteRef ('refs/tags/' + $tag)
if ($null -ne $tagged) {
    if ($tagged -cne $Commit) { throw "The tag $tag already marks $tagged, not the candidate $Commit. Release the change under a higher version." }
    "The tag $tag already marks the candidate $Commit."
    exit 0
}
Assert-CandidateCurrent -Branch $Branch -Commit $Commit
Assert-PinnedEngine
Assert-LatestMissionRelease -Repository (Get-CandidateGitHubRepository) -Tested $result
# The branch goes along unchanged, so that Git also refuses the push when the branch has moved by the time Git reads the remote refs. Git
# sends no update for it, so a newer candidate that arrives in the moment after that does not stop the push. It then needs a higher version,
# like any candidate that arrives after the push.
$candidate = 'refs/heads/' + $Branch
$null = Invoke-CandidateGit @('push', '--quiet', '--atomic', ('--force-with-lease=' + $candidate + ':' + $Commit), 'origin', ($Commit + ':refs/heads/main'), ($Commit + ':refs/tags/' + $tag), ($Commit + ':' + $candidate))
"main and the tag $tag name the tested commit $Commit."
