Set-StrictMode -Version Latest

# Dot-sourced by the release tools that read the release listing of Pluri-Bot or of a mission repository, or an engine release's record.
# The name differs from the engine's own variable for the repository that copies update from, because some tools also load the payload.
$script:EngineReleaseRepository = 'astenlund/Pluri-Bot'

function Read-PluriBotReleaseListing {
    param([string]$Repository = $script:EngineReleaseRepository)

    # Every release of the repository, drafts included, each as {tag, draft, assets}, where assets holds the asset names. Returns $null when gh
    # cannot read the listing, so that a caller never mistakes an unread listing for one without releases.
    $text = (& gh api --paginate --slurp ('repos/' + $Repository + '/releases?per_page=100') 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }

    return ,@(foreach ($page in ($text | ConvertFrom-Json -DateKind String -NoEnumerate)) {
        foreach ($release in $page) { [pscustomobject]@{ tag = [string]$release.tag_name; draft = [bool]$release.draft; assets = @($release.assets | ForEach-Object { [string]$_.name }) } }
    })
}

function Read-PluriBotEngineRecord {
    param([Parameter(Mandatory)][string]$Tag)

    # The record of an engine release on Pluri-Bot's main, or $null when it cannot be read.
    $text = (& gh api -H 'Accept: application/vnd.github.raw+json' ('repos/' + $script:EngineReleaseRepository + '/contents/records/releases/' + $Tag + '.json?ref=main') 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }
    try { return $text | ConvertFrom-Json -DateKind String }
    catch { return $null }
}
