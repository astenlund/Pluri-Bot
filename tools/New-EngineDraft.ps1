param([Parameter(Mandatory)][string]$Tag, [string]$BuildDirectory = (Join-Path $PSScriptRoot '..\build'))
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow after the release checks pass: creates the tag's release as a draft holding the engine file, the hello-world
# base and their SHA-256 files. Nothing here publishes. A rerun on the same tag keeps a draft that already holds these files and stops when the
# draft holds other files or the release is no longer a draft.
$repository = 'astenlund/Pluri-Bot'
$names = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
$files = @($names | ForEach-Object { Join-Path $BuildDirectory $_ })
$existing = (& gh release view $Tag --repo $repository --json isDraft 2>$null | Out-String)
if ($LASTEXITCODE -eq 0) {
    if (-not ($existing | ConvertFrom-Json).isDraft) { throw "Release $Tag is already published." }
    $download = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-draft-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Force -Path $download
    try {
        $patterns = @($names | ForEach-Object { @('--pattern', $_) })
        & gh release download $Tag --repo $repository --dir $download @patterns
        if ($LASTEXITCODE -ne 0) { throw "The assets of the draft $Tag could not be read." }
        foreach ($name in $names) {
            if (-not [Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes((Join-Path $download $name)), [IO.File]::ReadAllBytes((Join-Path $BuildDirectory $name)))) { throw "The draft $Tag holds another $name than this build; remove the draft and run the release again." }
        }
    }
    finally { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
    "the draft $Tag already holds this build"
    exit 0
}
$engine = (([IO.File]::ReadAllText((Join-Path $BuildDirectory 'engine.cmd.sha256'))).Trim() -split '\s+')[0]
& gh release create $Tag @files --repo $repository --draft --verify-tag --title ('Pluri-Bot ' + $Tag) --notes ('Pluri-Bot engine version ' + $Tag.Substring(1) + '. Engine SHA-256 ' + $engine + '.')
if ($LASTEXITCODE -ne 0) { throw "Creating the draft $Tag failed." }
"created the draft $Tag, engine sha256 $engine"
