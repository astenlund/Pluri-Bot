param([switch]$Apply, [string]$Root = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The author runs this once, before the release workflow's first release: it gives the repository the GitHub settings that the workflow
# relies on. -Root names a mission repository, whose origin says which repository on GitHub gets the settings; without it, Pluri-Bot's own
# gets them. Without -Apply it changes nothing and prints what it would create. A rerun after a failure goes on where the failure stopped,
# but when only one half of the deploy key was stored, it first asks the author to remove that half.
# It writes the approval rule of the environment even when the environment exists, because GitHub creates an environment without any rule
# when a workflow names it. It changes no other setting that exists. With -Apply it ends with Test-ReleaseSettings.ps1, so it succeeds only
# when GitHub reports every setting as the workflow needs it.
#  - The environment "release" has the author as its required reviewer, lets no administrator bypass the approval and accepts only branches
#    named r/v*. GitHub gives a job the environment's secrets only after the approval.
#  - The deploy key may push to the repository. Its private half exists only as the environment's secret RELEASE_DEPLOY_KEY. A ruleset
#    cannot tell deploy keys apart, so this stops before any change while another deploy key may push, also without -Apply.
#  - The ruleset "release tags: creation" lets only a deploy key create a tag named v*.
#  - The ruleset "release tags: protection" has no bypass, so nobody can move or delete such a tag. A bypass applies to every rule of its
#    ruleset, which is why creation has a ruleset of its own.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
. (Join-Path $PSScriptRoot 'Release-Candidate.ps1') -CandidateRoot $Root
$name = if ($Root.Length -gt 0) { Get-CandidateGitHubRepository } else { $script:EngineReleaseRepository }
$repository = 'repos/' + $name
$keyTitle = 'release workflow'
$secret = 'RELEASE_DEPLOY_KEY'

function Read-Setting {
    param([Parameter(Mandatory)][string]$Path, [switch]$Pages)

    $options = @(if ($Pages) { '--paginate', '--slurp' })
    $text = & gh api @options $Path | Out-String
    if ($LASTEXITCODE -ne 0) { throw "GitHub did not answer for $Path; nothing more was changed." }

    return ,($text | ConvertFrom-Json -NoEnumerate)
}

function Write-Setting {
    param([Parameter(Mandatory)][string]$What, [Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Body)

    $json = $Body | ConvertTo-Json -Depth 8
    if (-not $Apply) { "WOULD CREATE $What with $Method ${Path}:"; $json; return }
    $file = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($file, $json, [Text.UTF8Encoding]::new($false))
        $null = & gh api --method $Method $Path --input $file
        if ($LASTEXITCODE -ne 0) { throw "Creating $What failed." }
    }
    finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
    "created $What"
}

$tags = @{ ref_name = @{ include = @('refs/tags/v*'); exclude = @() } }
$rulesets = @(
    [ordered]@{ name = 'release tags: creation'; target = 'tag'; enforcement = 'active'; conditions = $tags; rules = @(@{ type = 'creation' }); bypass_actors = @(@{ actor_id = $null; actor_type = 'DeployKey'; bypass_mode = 'always' }) }
    [ordered]@{ name = 'release tags: protection'; target = 'tag'; enforcement = 'active'; conditions = $tags; rules = @(@{ type = 'update'; parameters = @{ update_allows_fetch_and_merge = $false } }, @{ type = 'deletion' }); bypass_actors = @() }
)

# GitHub lists the keys in pages and allows several keys with one title.
$pushKeys = @(Read-Setting ($repository + '/keys?per_page=100') -Pages | ForEach-Object { $_ } | ForEach-Object { $_ } | Where-Object { -not $_.read_only })
$others = @($pushKeys | Where-Object { $_.title -cne $keyTitle })
if ($others.Count -gt 0 -or $pushKeys.Count -gt 1) { throw "Only one deploy key named '$keyTitle' may push, because every such key could create release tags. These may push now: $(@($pushKeys | ForEach-Object { $_.title }) -join ', '). Remove the others, then run this again. Nothing was changed." }
$environments = Read-Setting ($repository + '/environments')
$environment = @($environments.environments | Where-Object { $_.name -ceq 'release' })
$hasEnvironment = $environment.Count -gt 0
# The author both pushes the candidate and approves it, so GitHub must not refuse the approval of one's own run. GitHub's documentation of
# this request leaves out can_admins_bypass, although its answers hold the field, so the check at the end shows whether GitHub took it.
$author = Read-Setting 'user'
Write-Setting 'the approval rule of the environment release' 'PUT' ($repository + '/environments/release') ([ordered]@{ prevent_self_review = $false; can_admins_bypass = $false; reviewers = @(@{ type = 'User'; id = $author.id }); deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true } })
# GitHub answers "Not Found" for the policies of an environment that has none of its own. With -Apply, the request above has just allowed them.
$hasPolicies = $hasEnvironment -and ($Apply -or ($null -ne $environment[0].deployment_branch_policy -and $environment[0].deployment_branch_policy.custom_branch_policies))
$policies = if ($hasPolicies) { @((Read-Setting ($repository + '/environments/release/deployment-branch-policies')).branch_policies) } else { @() }
if (@($policies | Where-Object { $_.type -ceq 'branch' -and $_.name -ceq 'r/v*' }).Count -gt 0) { 'the environment accepts r/v* branches' }
else { Write-Setting 'the branch policy r/v* of the environment' 'POST' ($repository + '/environments/release/deployment-branch-policies') ([ordered]@{ name = 'r/v*'; type = 'branch' }) }

$secrets = if ($hasEnvironment) { @((Read-Setting ($repository + '/environments/release/secrets')).secrets) } else { @() }
$hasSecret = @($secrets | Where-Object { $_.name -ceq $secret }).Count -gt 0
if ($hasSecret -and $pushKeys.Count -gt 0) { "the deploy key and the secret $secret exist" }
elseif ($hasSecret -or $pushKeys.Count -gt 0) { throw "Only one of the deploy key '$keyTitle' and the secret $secret exists, and the other cannot be recovered. Remove the one that exists on GitHub, then run this again." }
elseif (-not $Apply) { "WOULD CREATE a deploy key '$keyTitle' that may push, and store its private half only as the secret $secret of the environment release" }
else {
    $folder = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-key-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $folder
    try {
        $key = Join-Path $folder 'key'
        & ssh-keygen -q -t ed25519 -N '' -C $keyTitle -f $key
        if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen failed.' }
        # The secret goes first: a secret whose key GitHub does not know opens nothing.
        Get-Content -LiteralPath $key -Raw | & gh secret set $secret --env release --repo $name
        if ($LASTEXITCODE -ne 0) { throw "Storing the secret $secret failed." }
        Write-Setting 'the deploy key' 'POST' ($repository + '/keys') ([ordered]@{ title = $keyTitle; key = [IO.File]::ReadAllText($key + '.pub').Trim(); read_only = $false })
    }
    finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
}

$existing = Read-Setting ($repository + '/rulesets')
foreach ($ruleset in $rulesets) {
    if (@($existing | Where-Object { $_.name -ceq $ruleset.name }).Count -gt 0) { "the ruleset '$($ruleset.name)' exists" }
    else { Write-Setting "the ruleset '$($ruleset.name)'" 'POST' ($repository + '/rulesets') $ruleset }
}
if (-not $Apply) { 'Nothing was changed. Run this again with -Apply to create these settings.'; exit 0 }
& (Join-Path $PSScriptRoot 'Test-ReleaseSettings.ps1') -Root $Root
if ($LASTEXITCODE -ne 0) { throw 'GitHub does not hold every setting yet. Correct each refused setting on the settings pages of the repository, and run this again. If only the bypass is refused, clear "Allow administrators to bypass configured protection rules" in the environment release.' }
