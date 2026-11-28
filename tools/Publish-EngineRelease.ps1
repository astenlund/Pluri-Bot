param([Parameter(Mandatory)][string]$Tag, [string]$RecordsRoot = (Join-Path $env:LOCALAPPDATA 'DLSS5-ADDER\release-records'))
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The author runs this after approving the draft. It checks the draft's files against the release record at the remote tag and checks
# that the engine version is still higher than every published one. After publication, it downloads the files again for readback.
# A retry can read back a release that an earlier attempt published.
$repository = 'astenlund/Pluri-Bot'
if ($Tag -cnotmatch '\Av[1-9][0-9]{0,8}\z') { throw "Not an engine release tag: $Tag" }
$recordText = & gh api ('repos/' + $repository + '/contents/records/releases/' + $Tag + '.json?ref=refs%2Ftags%2F' + $Tag) -H 'Accept: application/vnd.github.raw+json' | Out-String
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($recordText)) { throw "The release record at tag $Tag could not be read." }
$record = $recordText | ConvertFrom-Json -DateKind String
if ($record.tag -cne $Tag) { throw "The release record names $($record.tag), not $Tag." }

$folder = Join-Path $RecordsRoot ('pluri-bot-' + $Tag)
$readback = Join-Path $folder 'readback'
if (Test-Path -LiteralPath $readback) { throw "A readback of $Tag is already recorded at $readback; move it aside to read back again." }
$view = (& gh release view $Tag --repo $repository --json isDraft | Out-String)
if ($LASTEXITCODE -ne 0) { throw "Release $Tag could not be read." }
if (($view | ConvertFrom-Json).isDraft) {
    $draft = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-publish-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $draft
    try {
        & gh release download $Tag --repo $repository --dir $draft --pattern 'engine.cmd' --pattern 'engine.cmd.sha256' --pattern 'Pluri-Bot.cmd' --pattern 'Pluri-Bot.cmd.sha256'
        if ($LASTEXITCODE -ne 0) { throw "The assets of the draft $Tag could not be read." }
        $taggedRecord = Join-Path $draft 'record.json'
        [IO.File]::WriteAllText($taggedRecord, $recordText, [Text.UTF8Encoding]::new($false))
        & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Test-EngineRelease.ps1') -Tag $Tag -BuildDirectory $draft -RecordPath $taggedRecord -Assets
        if ($LASTEXITCODE -ne 0) { throw "The release checks refused the draft $Tag." }
    }
    finally { Remove-Item -LiteralPath $draft -Recurse -Force -ErrorAction SilentlyContinue }
    & gh release edit $Tag --repo $repository --draft=false --latest
    if ($LASTEXITCODE -ne 0) { throw "Publishing $Tag failed." }
}
$null = New-Item -ItemType Directory -Force -Path $readback
$outcome = [ordered]@{ tag = $Tag; readback = 'fail'; engine_sha256 = $null; base_sha256 = $null }
try {
    & gh release download $Tag --repo astenlund/Pluri-Bot --dir $readback --pattern 'engine.cmd' --pattern 'engine.cmd.sha256' --pattern 'Pluri-Bot.cmd' --pattern 'Pluri-Bot.cmd.sha256'
    if ($LASTEXITCODE -ne 0) { throw "The assets of $Tag could not be downloaded." }
    $passed = $true
    foreach ($pair in @(@('engine.cmd', 'engine_sha256'), @('Pluri-Bot.cmd', 'base_sha256'))) {
        $actual = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes((Join-Path $readback $pair[0]))))
        $listed = (([IO.File]::ReadAllText((Join-Path $readback ($pair[0] + '.sha256')))).Trim() -split '\s+')[0]
        $outcome[$pair[1]] = $actual
        $passed = $passed -and $actual -ceq $record.($pair[1]) -and $listed -ceq $actual
    }
    if ($passed) { $outcome.readback = 'pass' }
}
finally { [IO.File]::WriteAllText((Join-Path $folder 'publication.json'), ($outcome | ConvertTo-Json) + "`r`n", [Text.UTF8Encoding]::new($false)) }
"readback $($outcome.readback): engine $($outcome.engine_sha256), base $($outcome.base_sha256)"
if ($outcome.readback -cne 'pass') { throw "The readback of $Tag failed: the release stays published, and a later release supersedes it if it is bad." }
