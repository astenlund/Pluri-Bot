param([Parameter(Mandatory)][string]$Tag, [string]$BuildDirectory = (Join-Path $PSScriptRoot '..\build'), [switch]$AllowPublished)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow after the release checks pass: creates the tag's release as a draft holding the engine file, the hello-world
# base and their SHA-256 files. Nothing here publishes. The script finds the tag's release in the repository's release listing, so a listing
# that cannot be read stops the run rather than counting as no release. A rerun on the same tag finds the draft it created, uploads any built
# file the draft lacks, as after an upload that failed, and keeps the draft when its assets are the built bytes. It stops when they are not,
# when the release is no longer a draft, or when more than one release carries the tag. With -AllowPublished, a rerun that finds the
# release published leaves it as it is and succeeds, because the publication step then reads it back.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')
$repository = $script:PluriBotReleaseRepository
$names = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
$listing = Read-PluriBotReleaseListing
if ($null -eq $listing) { throw "The releases of $repository could not be listed, so whether $Tag already has a draft is unknown; nothing was created. Run the workflow again." }
$existing = @($listing | Where-Object { $_.tag -ceq $Tag })
if ($existing.Count -gt 1) { throw "$($existing.Count) releases carry the tag $Tag; remove the extra drafts and run the release again." }
$engine = (([IO.File]::ReadAllText((Join-Path $BuildDirectory 'engine.cmd.sha256'))).Trim() -split '\s+')[0]
if ($existing.Count -eq 0) {
    $files = @($names | ForEach-Object { Join-Path $BuildDirectory $_ })
    & gh release create $Tag @files --repo $repository --draft --verify-tag --title ('Pluri-Bot ' + $Tag) --notes ('Pluri-Bot engine version ' + $Tag.Substring(1) + '. Engine SHA-256 ' + $engine + '.')
    if ($LASTEXITCODE -ne 0) { throw "Creating the draft $Tag failed." }
    "created the draft $Tag, engine sha256 $engine"
    exit 0
}
if (-not $existing[0].draft -and $AllowPublished) { "the release $Tag is already published"; exit 0 }
if (-not $existing[0].draft) { throw "Release $Tag is already published." }
foreach ($name in $names) {
    if ($name -cin $existing[0].assets) { continue }
    # Without --clobber, gh refuses to replace an asset that an overlapping run uploaded meanwhile, so this run stops, and a rerun finds the
    # asset in the listing and leaves the decision to the comparison below.
    & gh release upload $Tag (Join-Path $BuildDirectory $name) --repo $repository
    if ($LASTEXITCODE -ne 0) { throw "Uploading $name to the draft $Tag failed." }
    "uploaded $name to the draft $Tag"
}
$download = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-draft-' + [Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Force -Path $download
try {
    $patterns = @($names | ForEach-Object { @('--pattern', $_) })
    & gh release download $Tag --repo $repository --dir $download @patterns
    if ($LASTEXITCODE -ne 0) { throw "The assets of the draft $Tag could not be read. Run the release again, and if this step stops here once more although GitHub otherwise answers, an upload may have been cut off: remove the draft and run the release again." }
    foreach ($name in $names) {
        if (-not [Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes((Join-Path $download $name)), [IO.File]::ReadAllBytes((Join-Path $BuildDirectory $name)))) { throw "The draft $Tag holds another $name than this build; remove the draft and run the release again." }
    }
}
finally { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
"the draft $Tag holds this build, engine sha256 $engine"
