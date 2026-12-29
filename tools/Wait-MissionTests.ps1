param(
    # The owner and the name of the mission repository on GitHub.
    [Parameter(Mandatory)][string]$Repository,
    [Parameter(Mandatory)][string]$Run,
    [Parameter(Mandatory)][string]$Attempt,
    [Parameter(Mandatory)][string]$Commit,
    # Gets the tested package, its SHA-256 file and tested.json.
    [Parameter(Mandatory)][string]$OutputDirectory,
    [int]$Minutes = 180,
    [int]$PollSeconds = 30
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release job of a mission once the user has approved the release, which may happen while the tests still run: waits until the
# test job of this run has ended, goes on only when that job passed, and fetches the package that it tested. It runs before the checkout
# of the mission repository, because that checkout puts the deploy key on the disk.
. (Join-Path $PSScriptRoot 'Candidate-Tests.ps1')
$OutputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$tested = Receive-CandidateTests -Repository $Repository -Run $Run -Attempt $Attempt -Commit $Commit -Folder $OutputDirectory -Minutes $Minutes -PollSeconds $PollSeconds
"The tests of $Commit passed on $($tested.package_file) $($tested.tag), sha256 $($tested.package_sha256)."
