param([string]$OutputDirectory = (Join-Path $PSScriptRoot '..\build'), [string]$ReleaseCandidate = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Builds a Pluri-Bot release's files: the engine file, joined from the wrapper and payload.ps1, and the hello-world base, which the engine
# file's own assembly builds with the hello-world mission, each with a .sha256 file. With -ReleaseCandidate the base is the release kind, and
# the build is refused unless HEAD is that commit and the sources are clean; without it the base is the dev kind and carries the engine mark.
# Joining and assembly read the working tree, untracked and ignored files included, and so does the release suite that then tests the base.
# The suite also reads the release records. So build-record.json says whether the engine source, the mission folder, the tools, the tests
# and the release records matched HEAD.
# The build refuses a base whose parsed project lacks approval mode default or declares a target, before it writes a .sha256 file or the record.
# It also refuses, at the same point, unless every file of missions/hello-world/ and the assembled base hold only ASCII bytes.
$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$commit = (& git -C $repository rev-parse HEAD | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $commit -cnotmatch '^[0-9a-f]{40}$') { throw "Git cannot read the HEAD of $repository" }
$sourceStatus = @(& git -C $repository status --porcelain --untracked-files=all --ignored -- engine missions/hello-world tools tests records/releases)
if ($LASTEXITCODE -ne 0) { throw "Git cannot read the status of $repository" }
$sourceClean = $sourceStatus.Count -eq 0
$kind = 'dev'
if ($ReleaseCandidate.Length -gt 0) {
    $candidate = (& git -C $repository rev-parse --verify --quiet ($ReleaseCandidate + '^{commit}') | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $candidate -cnotmatch '^[0-9a-f]{40}$') { throw "The release-candidate commit $ReleaseCandidate does not name a commit." }
    if ($candidate -cne $commit -or -not $sourceClean) { throw "A release build needs a clean tree at the release-candidate commit $candidate; HEAD is $commit and the sources are $(if ($sourceClean) { 'clean' } else { 'dirty' })." }
    $kind = 'release'
}
$OutputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$null = New-Item -ItemType Directory -Force -Path $OutputDirectory
$engine = Join-Path $OutputDirectory 'engine.cmd'
# The base carries the file name its mission declares, the name the engine runs it under.
$base = Join-Path $OutputDirectory 'Pluri-Bot.cmd'
foreach ($stale in @($base, ($base + '.sha256'), ($engine + '.sha256'), (Join-Path $OutputDirectory 'build-record.json'))) { Remove-Item -LiteralPath $stale -Force -ErrorAction SilentlyContinue }
& (Join-Path $PSScriptRoot 'Join-Engine.ps1') -Output $engine
$null = & (Join-Path $PSScriptRoot 'Invoke-EngineAssembly.ps1') -Engine $engine -Mission (Join-Path $repository 'missions\hello-world') -Kind $kind -Output $base
. ([scriptblock]::Create((& (Join-Path $PSScriptRoot 'Get-PayloadDefinitions.ps1') -Path $engine))) -SelfPath $engine
$engineSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($engine)))
$baseIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($base)) -Strict
$expectedMark = if ($kind -ceq 'release') { $null } else { $kind }
if ($baseIdentity.EngineSha256 -cne $engineSha256) { throw "The base engine $($baseIdentity.EngineSha256) differs from the engine file $engineSha256." }
if ($baseIdentity.Sha256 -cne $baseIdentity.PublishedSha256 -or $baseIdentity.MissionId -cne 'hello-world' -or $baseIdentity.PackageFile -cne [IO.Path]::GetFileName($base) -or $baseIdentity.Mark -cne $expectedMark) { throw "The base is not a published hello-world package of the $kind kind." }
if ($baseIdentity.Project.ApprovalMode -cne 'default' -or $null -ne $baseIdentity.Project.Target) { throw "The base's project has approval mode $($baseIdentity.Project.ApprovalMode) and $(if ($null -eq $baseIdentity.Project.Target) { 'no target' } else { 'a target' }), not approval mode default and no target." }
# Latin-1 decodes every byte to its own code point while ASCII decodes a byte above 127 to '?', so the two texts differ exactly when a file
# holds such a byte.
$missionFolder = Join-Path $repository 'missions\hello-world'
$nonAsciiFiles = @(foreach ($file in @(@(Get-ChildItem -LiteralPath $missionFolder -File -Recurse -Force | ForEach-Object FullName) + $base)) {
    $fileBytes = [IO.File]::ReadAllBytes($file)
    if (-not [string]::Equals([Text.Encoding]::Latin1.GetString($fileBytes), [Text.Encoding]::ASCII.GetString($fileBytes), [StringComparison]::Ordinal)) {
        if ($file -ceq $base) { $file } else { [IO.Path]::GetRelativePath($repository, $file).Replace('\', '/') }
    }
})
if ($nonAsciiFiles.Count -gt 0) { throw "The hello-world mission files and the base must hold only ASCII bytes, but these hold a byte above 127: $($nonAsciiFiles -join ', ')." }
$utf8 = [Text.UTF8Encoding]::new($false)
foreach ($file in @(@($engine, $engineSha256), @($base, $baseIdentity.Sha256))) {
    [IO.File]::WriteAllText($file[0] + '.sha256', $file[1] + '  ' + [IO.Path]::GetFileName($file[0]) + "`n", $utf8)
}
$record = [ordered]@{ engine_version = $baseIdentity.Version; engine_sha256 = $engineSha256; base_sha256 = $baseIdentity.Sha256; base_kind = $kind; release_candidate = $(if ($kind -ceq 'release') { $commit } else { $null }); commit = $commit; source_clean = $sourceClean }
[IO.File]::WriteAllText((Join-Path $OutputDirectory 'build-record.json'), ($record | ConvertTo-Json) + "`n", $utf8)
"engine version $($baseIdentity.Version) sha256 $engineSha256"
"base ($kind) sha256 $($baseIdentity.Sha256)"
