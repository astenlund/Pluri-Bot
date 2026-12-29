param([Parameter(Mandatory)][string]$Engine, [Parameter(Mandatory)][string]$Mission, [Parameter(Mandatory)][string]$WorkDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Proves that the engine's own assembly of a release package equals the import tooling's assembly adapted to v1's package format, given the
# same engine file and mission. The import assembly is kept here, after Assemble-Package.ps1 retired, and calls no engine function, so a
# defect in the engine's section functions shows as a difference: it writes each mission file, in ordinal name order, as an @file line and
# its base64 in 76-character lines into the engine file's empty MISSION section, leaves STATE empty and adds no mark. It lists the mission
# folder as the engine does: hidden files included, the folder metadata Windows Explorer writes (desktop.ini, Thumbs.db) skipped.
$Engine = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Engine)
$Mission = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Mission)
$WorkDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($WorkDirectory)
$null = New-Item -ItemType Directory -Force -Path $WorkDirectory
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$newline = [string][char]13 + [char]10
$engineLines = [Collections.Generic.List[string]]::new([string[]]$utf8.GetString([IO.File]::ReadAllBytes($Engine)).Split($newline, [StringSplitOptions]::None))
$missionBegin = $engineLines.IndexOf('### === DLSS5_SECTION_' + 'MISSION_BEGIN ===')
if ($missionBegin -lt 0 -or $engineLines[$missionBegin + 1] -cne ('### === DLSS5_SECTION_' + 'MISSION_END ===')) { throw "The engine file has no empty MISSION section: $Engine" }
$files = @(Get-ChildItem -LiteralPath $Mission -File -Force | Where-Object { $_.Name -notin @('desktop.ini', 'Thumbs.db') })
$names = [string[]]@($files | ForEach-Object { $_.Name })
[Array]::Sort($names, [StringComparer]::Ordinal)
$body = [Collections.Generic.List[string]]::new()
foreach ($name in $names) {
    $body.Add('@file ' + $name)
    $encoded = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Mission $name)))
    for ($offset = 0; $offset -lt $encoded.Length; $offset += 76) { $body.Add($encoded.Substring($offset, [Math]::Min(76, $encoded.Length - $offset))) }
}
$engineLines.InsertRange($missionBegin + 1, $body)
$imported = $utf8.GetBytes([string]::Join($newline, $engineLines))
$output = Join-Path $WorkDirectory ('engine-assembly-' + [Guid]::NewGuid().ToString('N') + '.cmd')
try {
    $null = & (Join-Path $PSScriptRoot 'Invoke-EngineAssembly.ps1') -Engine $Engine -Mission $Mission -Kind release -Output $output
    $assembled = [IO.File]::ReadAllBytes($output)
}
finally { Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue }
$equal = [Linq.Enumerable]::SequenceEqual([byte[]]$imported, [byte[]]$assembled)
$sha256 = { param($bytes) [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([byte[]]$bytes)) }
"engine $Engine sha256 $(& $sha256 ([IO.File]::ReadAllBytes($Engine)))"
"mission $Mission"
"import assembly sha256 $(& $sha256 $imported)"
"engine assembly sha256 $(& $sha256 $assembled)"
"equal: $equal"
if (-not $equal) { exit 1 }
