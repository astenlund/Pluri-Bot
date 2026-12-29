Set-StrictMode -Version Latest

# Dot-sourced by the tools that create a draft release on GitHub and compare its files with the build.
. (Join-Path $PSScriptRoot 'Release-Listing.ps1')

function Save-ReleaseDraft {
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Tag,
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string[]]$Names,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Notes,
        [switch]$AllowPublished
    )

    # Creates the tag's release as a draft that holds the named files of the folder, or completes the draft that an earlier run left. Returns
    # the state that it found or made (created, draft or published), the names of the files that it uploaded to an existing draft and the
    # names of the files that the release held before. It publishes nothing, replaces only a file whose upload GitHub cut off, and compares
    # no file: that is the work of Assert-ReleaseFiles.
    $listing = Read-PluriBotReleaseListing -Repository $Repository
    if ($null -eq $listing) { throw "The releases of $Repository could not be listed, so whether $Tag already has a draft is unknown; nothing was created. Run the workflow again." }
    $existing = @($listing | Where-Object { $_.tag -ceq $Tag })
    if ($existing.Count -gt 1) { throw "$($existing.Count) releases carry the tag $Tag; remove the extra drafts and run the release again." }
    if ($existing.Count -eq 0) {
        $files = @($Names | ForEach-Object { Join-Path $Directory $_ })
        & gh release create $Tag @files --repo $Repository --draft --verify-tag --title $Title --notes $Notes | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Creating the draft $Tag failed." }

        return [pscustomobject]@{ State = 'created'; Uploaded = @(); Assets = @() }
    }
    if (-not $existing[0].draft) {
        if (-not $AllowPublished) { throw "Release $Tag is already published." }

        return [pscustomobject]@{ State = 'published'; Uploaded = @(); Assets = $existing[0].assets }
    }
    $uploaded = @(foreach ($name in $Names) {
        if ($existing[0].unfinished.ContainsKey($name)) {
            # GitHub refuses an upload under a name that an unfinished asset still holds.
            $null = & gh api --method DELETE ('repos/' + $Repository + '/releases/assets/' + $existing[0].unfinished[$name])
            if ($LASTEXITCODE -ne 0) { throw "The unfinished $name in the draft $Tag could not be deleted. Run the release again." }
        }
        elseif ($name -cin $existing[0].assets) { continue }
        # Without --clobber, gh refuses to replace an asset that an overlapping run uploaded meanwhile, so this run stops, and a rerun finds
        # the asset in the listing and leaves the decision to the comparison.
        & gh release upload $Tag (Join-Path $Directory $name) --repo $Repository | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Uploading $name to the draft $Tag failed." }
        $name
    })

    return [pscustomobject]@{ State = 'draft'; Uploaded = $uploaded; Assets = $existing[0].assets }
}

function Assert-ReleaseFiles {
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Tag,
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string[]]$Names,
        [switch]$Published
    )

    # Downloads the named files of the tag's release and throws unless each one has the bytes of the folder's file. Nobody replaces the files
    # of a published release, so the advice there is another one than for a draft.
    $download = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-draft-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Force -Path $download
    try {
        $patterns = @($Names | ForEach-Object { @('--pattern', $_) })
        & gh release download $Tag --repo $Repository --dir $download @patterns | Out-Host
        if ($LASTEXITCODE -ne 0) {
            if ($Published) { throw "The files of the published release $Tag could not be read. Run the release again." }
            throw "The assets of the draft $Tag could not be read. Run the release again, and if this step stops here once more although GitHub otherwise answers, an upload may have been cut off: remove the draft and run the release again."
        }
        foreach ($name in $Names) {
            $file = Join-Path $download $name
            if ((Test-Path -LiteralPath $file) -and [Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes($file), [IO.File]::ReadAllBytes((Join-Path $Directory $name)))) { continue }
            if ($Published) { throw "The published release $Tag holds another $name than this build. It stays published; release the change under a higher version." }
            throw "The draft $Tag holds another $name than this build; remove the draft and run the release again."
        }
    }
    finally { Remove-Item -LiteralPath $download -Recurse -Force -ErrorAction SilentlyContinue }
}
