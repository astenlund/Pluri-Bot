param([Parameter(Mandatory)][string]$Run, [Parameter(Mandatory)][string]$Attempt, [Parameter(Mandatory)][string]$Commit, [Parameter(Mandatory)][string]$OutputPath, [int]$Minutes = 180, [int]$PollSeconds = 30)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release job once the user has approved the release, which may happen while the tests still run: waits until the test job of
# this run has ended, and goes on only when that job passed. It then appends the commit of main that the test job saw and the hashes of
# the tested build to -OutputPath as step outputs. The test job uploads them as its last step, and Push-EngineTag.ps1 refuses to tag
# without them.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
. (Join-Path $PSScriptRoot 'Candidate-Tests.ps1')
$OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$folder = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-tested-' + [Guid]::NewGuid().ToString('N'))
try { $tested = Receive-CandidateTests -Repository $script:EngineReleaseRepository -Run $Run -Attempt $Attempt -Commit $Commit -Folder $folder -Minutes $Minutes -PollSeconds $PollSeconds }
finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
[IO.File]::AppendAllLines($OutputPath, [string[]]@("main=$($tested.main)", "engine_sha256=$($tested.engine_sha256)", "base_sha256=$($tested.base_sha256)"))
"The tests of $Commit passed."
