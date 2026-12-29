param(
    [Parameter(Mandatory)][string]$Root,
    [string]$OutputDirectory = '',
    # A Pluri-Bot working tree whose engine source to use instead of the pinned engine, for testing a mission with an unreleased engine.
    [string]$PluriBotTree = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Builds the package of a mission repository through the engine's own assembly, by default into build/ of that repository: the package and
# its SHA-256 file. The engine is the vendored one, which must match its pin, and the package is then the release kind. With -PluriBotTree
# the package is the dev kind, which carries the engine mark, so no release check accepts it.
. (Join-Path $PSScriptRoot 'Mission-Repository.ps1') -MissionRoot $Root
$OutputDirectory = if ($OutputDirectory.Length -gt 0) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory) } else { Join-Path $script:CandidateRepository 'build' }
$mission = Read-Mission
$package = [IO.Path]::GetFullPath((Join-Path $OutputDirectory $mission.PackageFile))
$vendored = [IO.Path]::GetFullPath((Join-Path $script:CandidateRepository 'engine\engine.cmd'))
# The build deletes an earlier package first, and a mission may name its package engine.cmd.
if ($package -eq $vendored) { throw "The package $package would replace the pinned engine. Choose another output folder." }
if ($PluriBotTree.Length -eq 0) {
    $kind = 'release'
    $pin = Read-EnginePin
    $source = 'the pinned engine ' + $pin.pluri_bot_tag
    $engine = Get-PinnedEngine
}
else {
    $kind = 'dev'
    $PluriBotTree = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PluriBotTree)
    $source = 'the working tree ' + $PluriBotTree
    $work = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-build-' + [Guid]::NewGuid().ToString('N'))
    $engine = Join-Path $work 'engine.cmd'
}
$null = New-Item -ItemType Directory -Force -Path $OutputDirectory
foreach ($stale in @($package, ($package + '.sha256'))) { Remove-Item -LiteralPath $stale -Force -ErrorAction Ignore }
try {
    if ($kind -ceq 'dev') { & (Join-Path $PluriBotTree 'tools\Join-Engine.ps1') -Output $engine }
    $null = & (Join-Path $PSScriptRoot 'Invoke-EngineAssembly.ps1') -Engine $engine -Mission $mission.Folder -Kind $kind -Output $package
    . ([scriptblock]::Create((& (Join-Path $PSScriptRoot 'Get-PayloadDefinitions.ps1') -Path $engine))) -SelfPath $engine
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($package)) -Strict
    $engineSha256 = Get-FileSha256 $engine
}
finally { if ($kind -ceq 'dev') { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue } }
if ($identity.EngineSha256 -cne $engineSha256) { throw "The package engine $($identity.EngineSha256) differs from the engine file $engineSha256." }
if ($kind -ceq 'release' -and $identity.Version -ne [int]$pin.engine_version) { throw "The vendored engine is version $($identity.Version), but its pin names $($pin.engine_version)." }
[IO.File]::WriteAllText($package + '.sha256', $identity.Sha256 + '  ' + $mission.PackageFile + "`n", [Text.UTF8Encoding]::new($false))
"engine version $($identity.Version) sha256 $engineSha256 from $source"
"$($mission.PackageFile) ($kind) mission version $($identity.MissionVersion) sha256 $($identity.Sha256)"
