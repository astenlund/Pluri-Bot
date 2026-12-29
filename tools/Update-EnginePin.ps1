param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Tag)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Pins the engine of a published Pluri-Bot release in a mission repository: downloads its engine file and the SHA-256 that the release
# publishes for it, requires them to match, the file to be an engine file of the version that the tag names and the mission to assemble with
# it, and writes engine/engine.cmd and engine/pin.json together, so an engine update is one reviewable commit. A new repository gets its first
# pin in the same way. The release's record on Pluri-Bot's main decides whether the engine may be pinned: the tool refuses an engine that
# Pluri-Bot has given up, one without a passing readback, which only a published release gets, one that is not the engine that the record
# names, and one whose record cannot be read. It writes nothing until every check has passed.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$repository = $script:EngineReleaseRepository
$mission = Read-Mission
if ($Tag -cnotmatch '\Av[1-9][0-9]{0,8}\z') { throw "Not a Pluri-Bot engine release tag: $Tag" }
$work = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-pin-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Force -Path $work
try {
    & gh release download $Tag --repo $repository --pattern 'engine.cmd' --pattern 'engine.cmd.sha256' --dir $work
    if ($LASTEXITCODE -ne 0) { throw "Downloading release $Tag of $repository failed." }
    $commit = (& gh api "repos/$repository/commits/$Tag" --jq '.sha' | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $commit -cnotmatch '\A[0-9a-f]{40}\z') { throw "The commit of tag $Tag could not be read." }
    $refusal = Get-PluriBotEngineRefusal -Tag $Tag -Record ($record = Read-PluriBotEngineRecord -Tag $Tag)
    if ($null -ne $refusal) { throw $refusal }
    $engine = Join-Path $work 'engine.cmd'
    $published = (([IO.File]::ReadAllText($engine + '.sha256')).Trim() -split '\s+')[0]
    $actual = Get-FileSha256 $engine
    if ($actual -cne $published) { throw "The engine file $actual does not match the SHA-256 that release $Tag publishes, $published." }
    if ($actual -cne $record['engine_sha256']) { throw "The engine file $actual of release $Tag is not the engine that its release record names, $($record['engine_sha256'])." }
    . ([scriptblock]::Create((& (Join-Path $PSScriptRoot 'Get-PayloadDefinitions.ps1') -Path $engine))) -SelfPath $engine
    $form = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($engine)) -EngineForm
    if ($form.Version -ne [int]$Tag.Substring(1)) { throw "Release $Tag carries engine version $($form.Version), not the version that its tag names." }
    $null = & (Join-Path $PSScriptRoot 'Invoke-EngineAssembly.ps1') -Engine $engine -Mission $mission.Folder -Kind release -Output (Join-Path $work 'probe.cmd')
    $pin = [ordered]@{ engine_version = $form.Version; pluri_bot_tag = $Tag; pluri_bot_commit = $commit; engine_sha256 = $actual }
    $null = New-Item -ItemType Directory -Force -Path (Join-Path $script:CandidateRepository 'engine')
    [IO.File]::Copy($engine, (Join-Path $script:CandidateRepository 'engine\engine.cmd'), $true)
    Write-CandidateRecord -Path (Join-Path $script:CandidateRepository 'engine\pin.json') -Record $pin
    "pinned engine version $($form.Version) from $repository $Tag ($commit), sha256 $actual"
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
