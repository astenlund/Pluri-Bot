param([Parameter(Mandatory)][string]$Branch, [Parameter(Mandatory)][string]$Commit)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow before it builds and tests a candidate branch, so that a candidate that could never be released fails at once
# rather than after the release suite: the branch r/v<n> names the engine version that both declarations carry, the checkout is the
# candidate commit, the branch still names it, main holds nothing that the candidate lacks, the version has no release record and no tag,
# and it is higher than every published engine version. A release listing that cannot be read refuses.
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1')
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
$tag = Get-CandidateTag $Branch
$version = [int]$tag.Substring(1)
$head = (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]
if ($head -cne $Commit) { throw "The checkout is $head, not the candidate $Commit." }
foreach ($declaration in @(@('engine\wrapper.cmd', '(?m)^rem PLURI_BOT_ENGINE_VERSION=(\d+)\r?$'), @('engine\payload.ps1', '(?m)^\$script:PluriBotEngineVersion = (\d+)\r?$'))) {
    $found = [regex]::Matches([IO.File]::ReadAllText((Join-Path $script:CandidateRepository $declaration[0])), $declaration[1])
    if ($found.Count -ne 1 -or $found[0].Groups[1].Value -cne [string]$version) { throw "$($declaration[0]) does not declare engine version $version, which the branch $Branch names." }
}
Assert-CandidateCurrent -Branch $Branch -Commit $Commit
if (Test-Path -LiteralPath (Join-Path $script:CandidateRepository ('records\releases\' + $tag + '.json'))) { throw "Engine version $version already has a release record." }
if ($null -ne (Get-CandidateRemoteRef ('refs/tags/' + $tag))) { throw "The tag $tag already exists." }
$listing = Read-PluriBotReleaseListing
if ($null -eq $listing) { throw "Pluri-Bot's release listing could not be read. Run the workflow again." }
$published = @($listing | Where-Object { -not $_.draft } | ForEach-Object { $match = [regex]::Match($_.tag, '\Av([1-9][0-9]{0,8})\z'); if ($match.Success) { [int]$match.Groups[1].Value } })
if (@($published | Where-Object { $_ -ge $version }).Count -gt 0) { throw "Engine version $version is not higher than every published engine release." }
"$Branch at $Commit can become release $tag."
