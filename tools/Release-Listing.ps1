Set-StrictMode -Version Latest

# Dot-sourced by the release tools that read Pluri-Bot's release listing.
$script:PluriBotReleaseRepository = 'astenlund/Pluri-Bot'

function Read-PluriBotReleaseListing {
    # Every release of the repository, drafts included, each as {tag, draft, assets}, where assets holds the asset names. Returns $null when gh
    # cannot read the listing, so that a caller never mistakes an unread listing for one without releases.
    $text = (& gh api --paginate --slurp ('repos/' + $script:PluriBotReleaseRepository + '/releases?per_page=100') 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }

    return ,@(foreach ($page in ($text | ConvertFrom-Json -DateKind String -NoEnumerate)) {
        foreach ($release in $page) { [pscustomobject]@{ tag = [string]$release.tag_name; draft = [bool]$release.draft; assets = @($release.assets | ForEach-Object { [string]$_.name }) } }
    })
}
