param(
    [string]$UpdaterPath = (Join-Path $PSScriptRoot '..\build\Pluri-Bot.cmd'),
    # The engine file the base was assembled from; by default the one built beside it.
    [string]$EnginePath = '',
    # The share of the cases that this process runs, which the harness describes.
    [string]$Part = '1/1'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The engine's own cases. They run against a package that this suite assembles from the base's engine and the fixture mission in
# fixtures/keyed-mission, of the same build kind as the base. That mission declares the dlss5 id because the engine keeps location
# records, game fingerprints, updates and releases only for that mission. It declares keyed stores and the display check so that the
# cases also exercise keyed notes and that check. Its text is a small stand-in, so no case here depends on the wording of the DLSS
# mission. The launches use isolated stores and a stub host; run this file only through tools/Invoke-SuiteOffscreen.ps1.
# Every other Test-PluriBot file here is a case file of this suite, loaded in the order of its name.
$caseFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'Test-PluriBot*.ps1' -File | Where-Object { $_.Name -cnotin @('Test-PluriBotSuite.ps1', 'Test-PluriBotEngine.ps1', 'Test-PluriBotBase.ps1') } | Sort-Object Name)
$basePath = [IO.Path]::GetFullPath($UpdaterPath)
if ($EnginePath.Length -eq 0) { $EnginePath = Join-Path (Split-Path -Parent $basePath) 'engine.cmd' }
$baseBytes = [IO.File]::ReadAllBytes($basePath)
$mark = [regex]::Match([Text.Encoding]::UTF8.GetString($baseBytes), '(?m)^rem PLURI_BOT_BUILD=(\w+)\r$')
$kind = if ($mark.Success) { $mark.Groups[1].Value } else { 'release' }
$packageFolder = Join-Path $env:LOCALAPPDATA ('Pluri-Bot\test-runs\keyed-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Force $packageFolder
try {
    $package = Join-Path $packageFolder 'DLSS5-Bot.cmd'
    $null = & (Join-Path $PSScriptRoot '..\tools\Invoke-EngineAssembly.ps1') -Engine $EnginePath -Mission (Join-Path $PSScriptRoot 'fixtures\keyed-mission') -Kind $kind -Output $package
    . (Join-Path $PSScriptRoot 'PluriBotHarness.ps1') -UpdaterPath $package -Part $Part
    try {
        if ((Get-PluriBotBootstrapIdentity -Bytes $baseBytes).EngineSha256 -cne $script:CandidateIdentity.EngineSha256) { throw "The engine file at $EnginePath is not the engine of $basePath." }
        foreach ($file in $caseFiles) { . $file.FullName }
    }
    finally { Remove-PluriBotSuiteScratch }
}
finally { Remove-Item -LiteralPath $packageFolder -Recurse -Force -ErrorAction SilentlyContinue }

exit (Complete-PluriBotSuite)
