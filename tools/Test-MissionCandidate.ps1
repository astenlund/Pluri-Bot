param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Branch, [Parameter(Mandatory)][string]$Commit)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow of a mission before it builds and tests a candidate branch, so that a candidate that could never be released
# fails at once: the branch r/v<engine>-<mission> names the pinned engine version and the declared mission version, the checkout is the
# candidate commit, the branch still names it, main holds nothing that the candidate lacks, and no other commit has the tag. The tag may
# already mark this commit, because a run whose tests are out of date after the tag step reruns all its jobs.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$tag = Get-CandidateTag $Branch -Mission
$mission = Read-Mission
$declared = 'v' + (Read-EnginePin).engine_version + '-' + $mission.Version
if ($declared -cne $tag) { throw "The branch $Branch names $tag, but the pinned engine and the mission declare $declared." }
$head = (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]
if ($head -cne $Commit) { throw "The checkout is $head, not the candidate $Commit." }
Assert-CandidateCurrent -Branch $Branch -Commit $Commit
$tagged = Get-CandidateRemoteRef ('refs/tags/' + $tag)
if ($null -ne $tagged -and $tagged -cne $Commit) { throw "The tag $tag already marks $tagged. Release the change under a higher version." }
"$Branch at $Commit can become release $tag."
