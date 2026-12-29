param([Parameter(Mandatory)][string]$Branch, [string]$Root = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by a release workflow as the last step of a finished release: deletes the candidate branch from origin, but only while the branch
# still names the tagged commit, where the tag step left it, so a newer candidate that someone pushed meanwhile stays. -Root names a
# mission repository; without it, the branch is an engine candidate of this repository.
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $Root
$tag = Get-CandidateTag $Branch -Mission:($Root.Length -gt 0)
$released = Get-CandidateRemoteRef ('refs/tags/' + $tag)
if ($null -eq $released) { throw "The tag $tag does not exist, so the branch $Branch is not released." }
$ref = 'refs/heads/' + $Branch
$head = Get-CandidateRemoteRef $ref
if ($null -eq $head) { "The branch $Branch is already gone."; exit 0 }
if ($head -cne $released) { "Kept the branch ${Branch}: it now names $head, not the released commit $released."; exit 0 }
# The lease makes origin itself refuse the deletion when the branch moves after the check above.
$null = Invoke-CandidateGit @('push', '--quiet', ('--force-with-lease=' + $ref + ':' + $released), 'origin', (':' + $ref))
"Deleted the branch $Branch."
