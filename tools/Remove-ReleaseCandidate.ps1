param([Parameter(Mandatory)][string]$Branch, [string]$Root = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by a release workflow as the last step of a finished release: deletes the candidate branch from origin, but only while the branch
# still names the tagged commit, where the tag step left it, so a newer candidate that someone pushed meanwhile stays. -Root names a
# mission repository, whose release must also be published; without it, the branch is an engine candidate of this repository, and the
# release procedure also removes the branch of a version that was given up unpublished.
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $Root
$tag = Get-CandidateTag $Branch -Mission:($Root.Length -gt 0)
$released = Get-CandidateRemoteRef ('refs/tags/' + $tag)
if ($null -eq $released) { throw "The tag $tag does not exist, so the branch $Branch is not released." }
if ($Root.Length -gt 0) {
    . (Join-Path $PSScriptRoot 'Release-Listing.ps1')
    $repository = Get-CandidateGitHubRepository
    $listing = Read-PluriBotReleaseListing -Repository $repository
    if ($null -eq $listing) { throw "The releases of $repository could not be listed, so the branch $Branch stays. Run this again." }
    if (@($listing | Where-Object { $_.tag -ceq $tag -and -not $_.draft }).Count -eq 0) { throw "The release $tag is not published, so the branch $Branch stays. Delete it on GitHub if you have given up this version." }
}
$ref = 'refs/heads/' + $Branch
$head = Get-CandidateRemoteRef $ref
if ($null -eq $head) { "The branch $Branch is already gone."; exit 0 }
if ($head -cne $released) { "Kept the branch ${Branch}: it now names $head, not the released commit $released."; exit 0 }
# The lease makes origin itself refuse the deletion when the branch moves after the check above.
$null = Invoke-CandidateGit @('push', '--quiet', ('--force-with-lease=' + $ref + ':' + $released), 'origin', (':' + $ref))
"Deleted the branch $Branch."
