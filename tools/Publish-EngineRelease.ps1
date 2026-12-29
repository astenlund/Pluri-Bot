param([Parameter(Mandatory)][string]$Tag, [string]$RecordsRoot = (Join-Path $env:LOCALAPPDATA 'Pluri-Bot\release-records'))
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow after the user has approved the release and the draft exists. It checks the draft's files against the release record at the remote tag and checks
# that the engine version is still higher than every published one and that the author has not given it up. After publication, it downloads the files again into a scratch
# folder and moves them into the readback folder only once they match the record. A retry reads back a release that an earlier attempt
# published. publication.json records the readback as pass, fail (a file is missing or differs from the record) or
# unanswered (the download or a local file operation failed before the comparison ended), and an unanswered readback keeps a passing readback recorded earlier for the same hashes, or a failing readback recorded earlier for the tag
# with the hashes it found, so it never erases the evidence of an earlier readback.
$RecordsRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RecordsRoot)
$repository = 'astenlund/Pluri-Bot'
$assets = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
$patterns = $assets | ForEach-Object { '--pattern', $_ }
if ($Tag -cnotmatch '\Av[1-9][0-9]{0,8}\z') { throw "Not an engine release tag: $Tag" }
$recordText = & gh api ('repos/' + $repository + '/contents/records/releases/' + $Tag + '.json?ref=refs%2Ftags%2F' + $Tag) -H 'Accept: application/vnd.github.raw+json' | Out-String
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($recordText)) { throw "The release record at tag $Tag could not be read." }
$record = $recordText | ConvertFrom-Json -DateKind String
if ($record.tag -cne $Tag) { throw "The release record names $($record.tag), not $Tag." }

$folder = Join-Path $RecordsRoot ('pluri-bot-' + $Tag)
$readback = Join-Path $folder 'readback'
$publication = Join-Path $folder 'publication.json'
# Created before anything is published, so a records folder that cannot be created stops the step while the release is still a draft.
$null = New-Item -ItemType Directory -Force -Path $folder
$view = (& gh release view $Tag --repo $repository --json isDraft | Out-String)
if ($LASTEXITCODE -ne 0) { throw "Release $Tag could not be read." }
if (($view | ConvertFrom-Json).isDraft) {
    $draft = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-publish-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $draft
    try {
        & gh release download $Tag --repo $repository --dir $draft @patterns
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
$earlier = $null
if (Test-Path -LiteralPath $publication) { try { $earlier = [IO.File]::ReadAllText($publication) | ConvertFrom-Json -AsHashtable } catch { $earlier = $null } }
$earlierPassed = $earlier -is [hashtable] -and $earlier['readback'] -ceq 'pass' -and $earlier['engine_sha256'] -ceq $record.engine_sha256 -and $earlier['base_sha256'] -ceq $record.base_sha256
# A failing readback holds the hashes it found rather than the recorded ones, so only its tag ties it to this release.
$earlierFailed = $earlier -is [hashtable] -and $earlier['readback'] -ceq 'fail' -and $earlier['tag'] -ceq $Tag
$download = Join-Path $folder ('.readback-' + [Guid]::NewGuid().ToString('N'))
# The readback counts as unanswered until every file is compared, so a download that ends with a terminating error, as gh's does in a session
# that sets $PSNativeCommandUseErrorActionPreference or when the author stops it, keeps an earlier readback as a failed exit code does.
$outcome = [ordered]@{ tag = $Tag; readback = 'unanswered'; engine_sha256 = $null; base_sha256 = $null }
# Set when this attempt leaves publication.json as it was: an unanswered readback after a passing or failing one, or a local readback file it refuses.
$keepEarlier = $earlierPassed -or $earlierFailed
# The error a download ended with, which the unanswered message names; stopping the script with Ctrl+C is not caught and ends it at once.
$downloadError = $null
try {
    # Inside the try, so the finally block records the publication also when this folder cannot be created.
    $null = New-Item -ItemType Directory -Path $download
    try { & gh release download $Tag --repo $repository --dir $download @patterns } catch { $downloadError = $_.Exception.Message }
    if ($null -eq $downloadError -and $LASTEXITCODE -eq 0) {
        $passed = @($assets | Where-Object { -not (Test-Path -LiteralPath (Join-Path $download $_)) }).Count -eq 0
        foreach ($pair in @(if ($passed) { @('engine.cmd', 'engine_sha256'), @('Pluri-Bot.cmd', 'base_sha256') })) {
            $actual = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes((Join-Path $download $pair[0]))))
            $listed = (([IO.File]::ReadAllText((Join-Path $download ($pair[0] + '.sha256')))).Trim() -split '\s+')[0]
            $outcome[$pair[1]] = $actual
            $passed = $passed -and $actual -ceq $record.($pair[1]) -and $listed -ceq $actual
        }
        $outcome.readback = if ($passed) { 'pass' } else { 'fail' }
        $keepEarlier = $false
        if ($passed) {
            foreach ($name in $assets) {
                $destination = Join-Path $readback $name
                if ((Test-Path -LiteralPath $destination) -and -not [Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes($destination), [IO.File]::ReadAllBytes((Join-Path $download $name)))) {
                    $keepEarlier = $true
                    throw "The local readback at $destination holds other bytes than the published release; move it aside to read back again."
                }
            }
            $null = New-Item -ItemType Directory -Force -Path $readback
            foreach ($name in $assets) {
                $destination = Join-Path $readback $name
                if (-not (Test-Path -LiteralPath $destination)) { [IO.File]::Move((Join-Path $download $name), $destination) }
            }
        }
    }
}
finally {
    try { if (-not $keepEarlier) { [IO.File]::WriteAllText($publication, ($outcome | ConvertTo-Json) + "`r`n", [Text.UTF8Encoding]::new($false)) } }
    finally { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
}
if ($outcome.readback -ceq 'unanswered') {
    $cause = if ($null -ne $downloadError) { " The download ended with: $downloadError" } else { '' }
    if ($earlierPassed) { throw "The assets of $Tag could not be downloaded; kept the passing readback recorded earlier. Retry once GitHub answers.$cause" }
    if ($earlierFailed) { throw "The assets of $Tag could not be downloaded; kept the failing readback recorded earlier, so the release stays recorded as failing its readback. Retry once GitHub answers.$cause" }
    throw "The assets of $Tag could not be downloaded; retry once GitHub answers.$cause"
}
"readback $($outcome.readback): engine $($outcome.engine_sha256), base $($outcome.base_sha256)"
if ($outcome.readback -cne 'pass') { throw "The readback of $Tag failed: the release stays published, and a later release supersedes it if it is bad." }
