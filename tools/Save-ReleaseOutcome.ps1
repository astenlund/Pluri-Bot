param([Parameter(Mandatory)][string]$Tag, [ValidateSet('pass', 'fail', '')][string]$Workflow = '', [Parameter(Mandatory)][string]$RecordsRoot, [int]$Attempts = 5)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow after the tag exists, whether or not the publication succeeded: fills in the tagged commit and the outcomes
# that the run reached in the release's record, on top of the newest main, and pushes that commit to main. -Workflow is the outcome of the
# release checks on the files built from the tag, or empty when the run never reached them. The publication and the readback come from the
# publication.json that Publish-EngineRelease.ps1 writes below -RecordsRoot once the release is published; a readback that GitHub did not
# answer leaves the recorded one as it is, so a failed download never erases an earlier readback. When main moves during the push, it
# starts over on the new main, because only this record changes. It ends on the commit that it started from, because a later step of
# the workflow must run the approved candidate's code and not the code of a newer main.
$RecordsRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RecordsRoot)
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1')
if ($Tag -cnotmatch '\Av[1-9][0-9]{0,8}\z') { throw "Not an engine release tag: $Tag" }
$relative = 'records/releases/' + $Tag + '.json'
$path = Join-Path $script:CandidateRepository $relative
$commit = Get-CandidateRemoteRef ('refs/tags/' + $Tag)
if ($null -eq $commit) { throw "The tag $Tag does not exist, so there is no release to record." }

$reached = [ordered]@{}
if ($Workflow.Length -gt 0) { $reached['workflow'] = $Workflow }
$publication = Join-Path $RecordsRoot ('pluri-bot-' + $Tag + '\publication.json')
if (Test-Path -LiteralPath $publication) {
    $outcome = Get-Content -LiteralPath $publication -Raw | ConvertFrom-Json -DateKind String
    if ($outcome.tag -cne $Tag) { throw "$publication names $($outcome.tag), not $Tag." }
    $reached['publication'] = 'pass'
    if ($outcome.readback -cin @('pass', 'fail')) { $reached['readback'] = $outcome.readback }
}

$started = (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]
$result = $null
try {
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        $null = Invoke-CandidateGit @('fetch', '--quiet', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main')
        $null = Invoke-CandidateGit @('checkout', '--quiet', '--detach', 'refs/remotes/origin/main')
        $record = [IO.File]::ReadAllText($path, [Text.UTF8Encoding]::new($false, $true)) | ConvertFrom-Json -DateKind String
        if ($record.tag -cne $Tag) { throw "$relative names $($record.tag), not $Tag." }
        $outcomes = [ordered]@{}
        foreach ($name in @('review', 'workflow', 'publication', 'readback')) {
            if ($reached.Contains($name)) { $outcomes[$name] = $reached[$name] }
            elseif ($null -ne $record.outcomes.PSObject.Properties[$name]) { $outcomes[$name] = $record.outcomes.$name }
        }
        $before = [IO.File]::ReadAllBytes($path)
        $record.commit = $commit
        $record.outcomes = $outcomes
        Write-CandidateRecord -Path $path -Record $record
        if ([Linq.Enumerable]::SequenceEqual[byte]($before, [IO.File]::ReadAllBytes($path))) { $result = "main already holds these outcomes of ${Tag}."; break }
        $recorded = Invoke-CandidateCommit -Path $relative -Subject "chore(release): record the $Tag engine release outcomes"
        $output = Invoke-CandidateGit @('push', '--quiet', 'origin', ($recorded + ':refs/heads/main')) -AllowFailure
        if ($LASTEXITCODE -eq 0) { $result = "main records the outcomes of ${Tag} in ${recorded}: $(@($outcomes.Keys | ForEach-Object { $_ + ' ' + $outcomes[$_] }) -join ', ')."; break }
    }
}
finally {
    # A commit that failed leaves the record changed, and Git would then refuse the checkout.
    $null = Invoke-CandidateGit @('checkout', '--quiet', 'HEAD', '--', $relative) -AllowFailure
    $null = Invoke-CandidateGit @('checkout', '--quiet', '--detach', $started)
}
if ($null -eq $result) { throw "The outcomes of $Tag could not be pushed to main after $Attempts attempts: $($output -join ' ')" }
$result
