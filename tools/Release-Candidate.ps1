param([string]$CandidateRoot = '')
Set-StrictMode -Version Latest

# Dot-sourced by the tools that a release workflow runs on a candidate branch. The script that dot-sources it sets no repository path of
# its own: every Git command runs in one repository, whose origin is the remote it reads and pushes to. That is the mission repository at
# -CandidateRoot, or the repository that holds this folder when -CandidateRoot is empty.
$candidateRootNamed = $CandidateRoot.Length -gt 0
if (-not $candidateRootNamed) { $CandidateRoot = Join-Path $PSScriptRoot '..' }
$script:CandidateRepository = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CandidateRoot)

function Invoke-CandidateGit {
    param([Parameter(Mandatory)][string[]]$Arguments, [switch]$AllowFailure)

    # Returns Git's output lines, and throws with Git's own message when it fails, unless the caller reads $LASTEXITCODE itself.
    $output = @(& git -C $script:CandidateRepository @Arguments 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -ne 0 -and -not $AllowFailure) { throw "git $($Arguments -join ' ') failed: $($output -join ' ')" }

    return ,$output
}

if ($candidateRootNamed) {
    # Git takes the repository around a folder that has no complete one of its own, and then names the folder's path inside that repository.
    $prefix = Invoke-CandidateGit @('rev-parse', '--show-prefix') -AllowFailure
    if ($LASTEXITCODE -ne 0 -or "$prefix".Length -gt 0) { throw "$script:CandidateRepository is not the root of a Git repository." }
}

function Get-CandidateTag {
    param([Parameter(Mandatory)][string]$Branch, [switch]$Mission)

    # An engine release is named by its engine version, and a mission release by its engine version and its mission version.
    $pattern = if ($Mission) { '\Ar/(v[1-9][0-9]{0,8}-[1-9][0-9]{0,8})\z' } else { '\Ar/(v[1-9][0-9]{0,8})\z' }
    $match = [regex]::Match($Branch, $pattern)
    if (-not $match.Success) { throw "Not a release candidate branch: $Branch. $(if ($Mission) { 'The branch of a mission release is named r/v<engine>-<mission>.' } else { 'The branch of engine version <n> is named r/v<n>.' })" }

    return $match.Groups[1].Value
}

function Get-CandidateGitHubRepository {
    # The owner and the name of the repository on GitHub, as origin's configured address gives them.
    $address = "$(Invoke-CandidateGit @('config', '--get', 'remote.origin.url') -AllowFailure)"
    $match = [regex]::Match($address, '\A(?:https://(?:[^/@]+@)?github[.]com/|git@github[.]com:|ssh://git@github[.]com/)([A-Za-z0-9-]+/[A-Za-z0-9._-]+?)(?:[.]git)?/?\z')
    if (-not $match.Success) { throw "The remote origin of $script:CandidateRepository is not a repository on GitHub: '$address'." }

    return $match.Groups[1].Value
}

function Get-CandidateRemoteRef {
    param([Parameter(Mandatory)][string]$Ref)

    # The commit that origin's ref names, with an annotated tag resolved to its commit, or $null when origin has no such ref. A remote
    # that cannot be read throws, so it never reads as a missing ref.
    $lines = Invoke-CandidateGit @('ls-remote', 'origin', $Ref, ($Ref + '^{}'))
    $commit = $null
    foreach ($line in $lines) {
        $match = [regex]::Match($line, '\A([0-9a-f]{40})\t(.+)\z')
        if (-not $match.Success) { continue }
        if ($match.Groups[2].Value -ceq ($Ref + '^{}')) { return $match.Groups[1].Value }
        if ($match.Groups[2].Value -ceq $Ref) { $commit = $match.Groups[1].Value }
    }

    return $commit
}

function Assert-CandidateCurrent {
    param([Parameter(Mandatory)][string]$Branch, [Parameter(Mandatory)][string]$Commit)

    # main moves forward to the candidate, or to an engine release's record on top of it, so main must not hold anything that the
    # candidate lacks.
    $head = Get-CandidateRemoteRef ('refs/heads/' + $Branch)
    if ($head -cne $Commit) { throw "The branch $Branch no longer names the candidate $Commit; it names $(if ($null -eq $head) { 'nothing' } else { $head }). The run of its newest commit is the one to release." }
    $null = Invoke-CandidateGit @('fetch', '--quiet', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main')
    $null = Invoke-CandidateGit @('merge-base', '--is-ancestor', 'refs/remotes/origin/main', $Commit) -AllowFailure
    if ($LASTEXITCODE -ne 0) { throw "main holds commits that the candidate $Commit lacks. Bring the candidate up to date with main, review what changed, and push the branch $Branch again." }
}

function Invoke-CandidateCommit {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Subject)

    # Commits one file as the workflow's own identity, the account that GitHub shows for Actions.
    $null = Invoke-CandidateGit @('add', '--', $Path)
    $identity = @('-c', 'user.name=github-actions[bot]', '-c', 'user.email=41898282+github-actions[bot]@users.noreply.github.com')
    $null = Invoke-CandidateGit ($identity + @('commit', '--quiet', '-m', $Subject, '--', $Path))

    return (Invoke-CandidateGit @('rev-parse', 'HEAD'))[0]
}

function Write-CandidateRecord {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Record)

    [IO.File]::WriteAllText($Path, (($Record | ConvertTo-Json -Depth 4) -replace '\r?\n', "`r`n") + "`r`n", [Text.UTF8Encoding]::new($false))
}
