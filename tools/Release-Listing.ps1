Set-StrictMode -Version Latest

# Dot-sourced by the release tools that read the release listing of Pluri-Bot or of a mission repository, or an engine release's record.
# The name differs from the engine's own variable for the repository that copies update from, because some tools also load the payload.
$script:EngineReleaseRepository = 'astenlund/Pluri-Bot'

function Read-PluriBotReleaseListing {
    param([string]$Repository = $script:EngineReleaseRepository)

    # Every release of the repository, drafts included, each as {tag, draft, assets, unfinished}. assets holds the names of all its assets, and
    # unfinished maps the name of each asset whose upload GitHub cut off to its ID; GitHub gives such an asset the state starter. Returns
    # $null when gh cannot read the listing, so that a caller never mistakes an unread listing for one without releases.
    $text = (& gh api --paginate --slurp ('repos/' + $Repository + '/releases?per_page=100') 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }

    return ,@(foreach ($page in ($text | ConvertFrom-Json -DateKind String -NoEnumerate)) {
        foreach ($release in $page) {
            $unfinished = [Collections.Generic.Dictionary[string, long]]::new([StringComparer]::Ordinal)
            foreach ($asset in $release.assets) { if ($asset.state -ceq 'starter') { $unfinished[$asset.name] = $asset.id } }
            [pscustomobject]@{ tag = [string]$release.tag_name; draft = [bool]$release.draft; assets = @($release.assets | ForEach-Object { [string]$_.name }); unfinished = $unfinished }
        }
    })
}

function Read-PluriBotEngineRecord {
    param([Parameter(Mandatory)][string]$Tag)

    # The record of an engine release on Pluri-Bot's main, or $null when it cannot be read.
    $text = (& gh api -H 'Accept: application/vnd.github.raw+json' ('repos/' + $script:EngineReleaseRepository + '/contents/records/releases/' + $Tag + '.json?ref=main') 2>$null | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }
    try { return $text | ConvertFrom-Json -AsHashtable -DateKind String }
    catch { return $null }
}

function Get-PluriBotEngineRefusal {
    param([Parameter(Mandatory)][string]$Tag, [Parameter(Mandatory)][AllowNull()]$Record)

    # Why a mission must not use the engine of the release, or $null when it may. -Record comes from Read-PluriBotEngineRecord. The record at
    # the tag never changes, so only the one on main shows an engine that was given up later. Only a published release gets a passing
    # readback, and the workflow leaves that field out until then.
    if ($null -eq $Record) { return "The release record of $Tag on main of $script:EngineReleaseRepository could not be read, so whether the engine has been given up is unknown." }
    if ($null -ne $Record['superseded']) { return "Engine release $Tag is superseded: $($Record['superseded'])" }
    if (($Record['outcomes'] ?? @{})['readback'] -cne 'pass') { return "Engine release $Tag has not finished, because its record on main of $script:EngineReleaseRepository shows no passing readback." }

    return $null
}
