param([string]$Root = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by a release workflow, first in a job of its own and again before the tag, and by Set-ReleaseSettings.ps1 -Apply: refuses unless
# GitHub holds the settings that the release procedure relies on. GitHub creates an environment that a workflow names but nobody has set
# up, and such an environment asks for no approval, so the workflow never takes the settings for granted. A setting that cannot be read
# refuses. GitHub shows the exceptions of a ruleset only to someone who may edit it, so the workflow checks the rest of each ruleset and
# Set-ReleaseSettings.ps1, which the author runs, checks the exceptions too. -Root names a mission repository, whose origin says which
# repository on GitHub to check; without it, the check is about Pluri-Bot's own.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $Root
$repository = 'repos/' + $(if ($Root.Length -gt 0) { Get-CandidateGitHubRepository } else { $script:EngineReleaseRepository })
$refusals = [Collections.Generic.List[string]]::new()
$read = {
    param([string]$Path)

    $text = & gh api ($repository + $Path) | Out-String
    if ($LASTEXITCODE -ne 0) { return $null }

    return ,($text | ConvertFrom-Json -NoEnumerate)
}
$field = { param($From, [string]$Name) $property = if ($null -eq $From) { $null } else { $From.PSObject.Properties[$Name] }; if ($null -eq $property) { $null } else { $property.Value } }

$owner = & $field (& $field (& $read '') 'owner') 'id'
if ($null -eq $owner) { $refusals.Add('The owner of the repository could not be read.') }
$environment = & $read '/environments/release'
if ($null -eq $environment) { $refusals.Add('The environment release does not exist or could not be read.') }
else {
    $approvals = @(@(& $field $environment 'protection_rules') | Where-Object { (& $field $_ 'type') -ceq 'required_reviewers' })
    $reviewers = @($approvals | ForEach-Object { @(& $field $_ 'reviewers') } | Where-Object { $null -ne $_ })
    if ($reviewers.Count -eq 0) { $refusals.Add('The environment release has no required reviewer, so a release would start without an approval.') }
    # The approval of any one listed reviewer is enough for GitHub, so nobody else may be listed.
    elseif ($reviewers.Count -gt 1 -or (& $field $reviewers[0] 'type') -cne 'User' -or (& $field (& $field $reviewers[0] 'reviewer') 'id') -ne $owner) { $refusals.Add('Someone other than the owner of the repository may approve in the environment release.') }
    if (@($approvals | Where-Object { (& $field $_ 'prevent_self_review') -eq $true }).Count -gt 0) { $refusals.Add('The environment release does not let the owner approve a run that the owner started.') }
    if ((& $field $environment 'can_admins_bypass') -isnot [bool] -or $environment.can_admins_bypass) { $refusals.Add('The environment release lets administrators bypass its approval.') }
    $policies = & $read '/environments/release/deployment-branch-policies'
    $names = @(@(& $field $policies 'branch_policies') | Where-Object { $null -ne $_ } | ForEach-Object { (& $field $_ 'type') + ' ' + $_.name })
    if (($names -join '|') -cne 'branch r/v*') { $refusals.Add("The environment release does not accept exactly the branches r/v*; it accepts '$($names -join ', ')'.") }
}

$listing = & $read '/rulesets'
$unseen = $false
foreach ($expected in @(@{ Name = 'release tags: creation'; Rules = @('creation'); Bypass = 'DeployKey' }, @{ Name = 'release tags: protection'; Rules = @('deletion', 'update'); Bypass = '' })) {
    $entry = @(@($listing) | Where-Object { $null -ne $_ -and $_.name -ceq $expected.Name })
    $ruleset = if ($entry.Count -eq 1) { & $read ('/rulesets/' + $entry[0].id) } else { $null }
    if ($null -eq $ruleset) { $refusals.Add("The ruleset '$($expected.Name)' does not exist or could not be read."); continue }
    $refs = & $field (& $field $ruleset 'conditions') 'ref_name'
    $covers = @(& $field $refs 'include') -ccontains 'refs/tags/v*' -and @(@(& $field $refs 'exclude') | Where-Object { $null -ne $_ }).Count -eq 0
    $rules = @(@(& $field $ruleset 'rules') | Where-Object { $null -ne $_ } | ForEach-Object { $_.type })
    if ($ruleset.target -cne 'tag' -or $ruleset.enforcement -cne 'active' -or -not $covers -or @($expected.Rules | Where-Object { $_ -cnotin $rules }).Count -gt 0) { $refusals.Add("The ruleset '$($expected.Name)' does not enforce its rules on every tag v*.") }
    if ($null -ne $ruleset.PSObject.Properties['bypass_actors']) {
        $actors = @(@($ruleset.bypass_actors) | Where-Object { $null -ne $_ } | ForEach-Object { $_.actor_type })
        if (($actors -join '|') -cne $expected.Bypass) { $refusals.Add("The ruleset '$($expected.Name)' has other exceptions than it needs: '$($actors -join ', ')'.") }
    }
    else { $unseen = $true }
}

foreach ($refusal in $refusals) { "REFUSED $refusal" }
if ($refusals.Count -gt 0) { 'Set up the GitHub settings with Set-ReleaseSettings.ps1 before you push a candidate.'; exit 1 }
'The approval and the tag rules that a release relies on are in force.'
if ($unseen) { 'GitHub did not show the exceptions of the tag rules to this account, so this run did not check them.' }
