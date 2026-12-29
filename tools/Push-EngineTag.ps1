param([Parameter(Mandatory)][string]$Branch, [Parameter(Mandatory)][string]$Commit, [Parameter(Mandatory)][string]$Main, [Parameter(Mandatory)][string]$EngineSha256, [Parameter(Mandatory)][string]$BaseSha256, [string]$BuildDirectory = (Join-Path $PSScriptRoot '..\build'))
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow once the user has approved the release. It commits the release record, holding the hashes of the build that
# the release suite tested, on top of the tested candidate, and pushes that commit to main, as the tag v<n> and to the candidate branch in
# one atomic push, so none of them can land without the others. The tag can never be moved or deleted, so it first checks that this job's
# own build has the tested hashes, that the branch still names the candidate and that main still names -Main, the commit that it named
# when the test job checked the candidate. The push moves the branch too, so that GitHub itself refuses all of it when the branch or main
# moves after that check. A rerun after the push finds the tag, checks that it marks this candidate's record and goes on from it. The
# checkout then stands at the tagged commit, which the later steps build.
$BuildDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BuildDirectory)
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1')
$tag = Get-CandidateTag $Branch
$relative = 'records/releases/' + $tag + '.json'
$path = Join-Path $script:CandidateRepository $relative
if ($Main -cnotmatch '\A[0-9a-f]{40}\z') { throw "Not a commit: '$Main'." }
foreach ($hash in @($EngineSha256, $BaseSha256)) { if ($hash -cnotmatch '\A[0-9a-f]{64}\z') { throw "Not a SHA-256: '$hash'." } }

$tagged = Get-CandidateRemoteRef ('refs/tags/' + $tag)
if ($null -ne $tagged) {
    $null = Invoke-CandidateGit @('fetch', '--quiet', '--no-tags', 'origin', ('+refs/tags/' + $tag + ':refs/tags/' + $tag))
    $parent = (Invoke-CandidateGit @('rev-parse', ($tagged + '^')))[0]
    $changed = Invoke-CandidateGit @('diff', '--name-only', $parent, $tagged)
    $record = ((Invoke-CandidateGit @('show', ($tagged + ':' + $relative))) -join "`n") | ConvertFrom-Json -DateKind String
    if ($parent -cne $Commit -or ($changed -join '|') -cne $relative -or $record.engine_sha256 -cne $EngineSha256 -or $record.base_sha256 -cne $BaseSha256) { throw "The tag $tag already marks $tagged, which is not the release record of the candidate $Commit. Release the change under a new engine version." }
    $null = Invoke-CandidateGit @('checkout', '--quiet', '--detach', $tagged)
    "The tag $tag already marks this candidate's release record, $tagged."
    exit 0
}

$build = Get-Content -LiteralPath (Join-Path $BuildDirectory 'build-record.json') -Raw | ConvertFrom-Json -DateKind String
if ($build.base_kind -cne 'release' -or $build.release_candidate -cne $Commit -or -not $build.source_clean) { throw "The build is not the release kind from a clean tree at the candidate $Commit." }
if ($build.engine_version -ne [int]$tag.Substring(1)) { throw "The build declares engine version $($build.engine_version), not the version that $tag names." }
if ($build.engine_sha256 -cne $EngineSha256 -or $build.base_sha256 -cne $BaseSha256) { throw "This job built other files than the release suite tested: engine $($build.engine_sha256) and base $($build.base_sha256), not $EngineSha256 and $BaseSha256." }
Assert-CandidateCurrent -Branch $Branch -Commit $Commit
$current = (Invoke-CandidateGit @('rev-parse', 'refs/remotes/origin/main'))[0]
if ($current -cne $Main) { throw "main moved from $Main to $current after the test job checked the candidate. The candidate holds that commit, so rerun all jobs of this run." }
$null = Invoke-CandidateGit @('checkout', '--quiet', '--detach', $Commit)
if (Test-Path -LiteralPath $path) { throw "The candidate already holds a release record for $tag." }
# Pushing a candidate branch states that its commit passed the fresh-eyes review, which the release procedure requires first.
Write-CandidateRecord -Path $path -Record ([ordered]@{
    schema = 1; tag = $tag; engine_version = [int]$tag.Substring(1); engine_sha256 = $EngineSha256; base_sha256 = $BaseSha256
    commit = $null; outcomes = [ordered]@{ review = 'pass' }; superseded = $null
})
# A push by a deploy key starts workflows, and [skip ci] keeps this one from starting a run of the candidate branch.
$recorded = Invoke-CandidateCommit -Path $relative -Subject "chore(release): record the $tag engine release candidate [skip ci]"
$candidate = 'refs/heads/' + $Branch
$null = Invoke-CandidateGit @('push', '--quiet', '--atomic', ('--force-with-lease=' + $candidate + ':' + $Commit), ('--force-with-lease=refs/heads/main:' + $Main), 'origin', ($recorded + ':refs/heads/main'), ($recorded + ':refs/tags/' + $tag), ($recorded + ':' + $candidate))
"main, the tag $tag and the branch $Branch name $recorded, the release record of the candidate $Commit."
