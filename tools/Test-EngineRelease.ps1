param([Parameter(Mandatory)][string]$Tag, [string]$BuildDirectory = (Join-Path $PSScriptRoot '..\build'), [switch]$Offline, [switch]$Assets, [switch]$AllowPublished, [string]$RecordPath = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The checks of a Pluri-Bot engine release, run by the release workflow after it builds the tag's files and, with -Assets, by
# Publish-EngineRelease.ps1 on a draft's downloaded files before it publishes them: the release record is well formed and names the tag's
# engine version, the build is the release kind from a clean tree at the tagged commit (not checked with -Assets, which has no build), the
# engine file and the hello-world base are present with the SHA-256 the record names, with -Assets each .sha256 file names its file's SHA-256,
# and, unless -Offline, the engine version is higher than every published engine release's, read through gh; a listing that cannot be read
# refuses. With -Assets, the listing must also show that the draft holds these four files and no other. Unless -Offline, the checks also
# refuse a version that the author has given up, which the record on main shows with a filled-in superseded, and a record there that cannot
# be read. With -AllowPublished, a rerun of the workflow passes the check for a higher version and the check of the record on main when the
# tag's own release is already published: it publishes nothing any more, so neither must keep it from its readback. -RecordPath
# reads a release record other than records/releases/<tag>.json, as the suite passes a fixture. Prints each refusal and exits 1 when there is any.
$repository = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$BuildDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BuildDirectory)
$refusals = [Collections.Generic.List[string]]::new()
$match = [regex]::Match($Tag, '\Av([1-9][0-9]{0,8})\z')
if (-not $match.Success) { throw "Not an engine release tag: $Tag" }
$version = [int]$match.Groups[1].Value
$path = if ($RecordPath.Length -gt 0) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RecordPath) } else { Join-Path $repository ('records\releases\' + $Tag + '.json') }
if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "No release record for $Tag at $path." }
$record = [IO.File]::ReadAllText($path, [Text.UTF8Encoding]::new($false, $true)) | ConvertFrom-Json -DateKind String
$field = { param($Name, $Source = $record) $property = $Source.PSObject.Properties[$Name]; if ($null -eq $property) { $null } else { $property.Value } }
if ((& $field 'schema') -ne 1 -or (& $field 'tag') -cne $Tag -or (& $field 'engine_version') -ne $version) { $refusals.Add("The release record does not name schema 1, the tag $Tag and engine version $version.") }
foreach ($name in @('engine_sha256', 'base_sha256')) { if ([string](& $field $name) -cnotmatch '\A[0-9a-f]{64}\z') { $refusals.Add("The release record's $name is not a SHA-256.") } }
if (-not $Assets) {
    $build = Get-Content -LiteralPath (Join-Path $BuildDirectory 'build-record.json') -Raw | ConvertFrom-Json -DateKind String
    $head = (& git -C $repository rev-parse HEAD | Out-String).Trim()
    if ($build.base_kind -cne 'release' -or $build.release_candidate -cne $head -or -not $build.source_clean) { $refusals.Add('The build is not the release kind from a clean tree at the tagged commit.') }
    if ($build.engine_version -ne $version) { $refusals.Add("The engine file declares version $($build.engine_version), not the version its tag $Tag names.") }
}
foreach ($pair in @(@('engine.cmd', 'engine_sha256'), @('Pluri-Bot.cmd', 'base_sha256'))) {
    $file = Join-Path $BuildDirectory $pair[0]
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { $refusals.Add("The $($pair[0]) file is missing."); continue }
    $actual = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($file)))
    if ($actual -cne [string](& $field $pair[1])) { $refusals.Add("The built $($pair[0]) $actual is not the reviewed $([string](& $field $pair[1])) the release record names.") }
    if ($Assets) {
        # A failed upload leaves a draft without its last asset, so each checksum file must be present and name its file.
        $listed = $file + '.sha256'
        if (-not (Test-Path -LiteralPath $listed -PathType Leaf)) { $refusals.Add("The draft holds no $($pair[0]).sha256.") }
        else {
            $named = (([IO.File]::ReadAllText($listed)).Trim() -split '\s+')[0]
            if ($named -cne $actual) { $refusals.Add("The draft's $($pair[0]).sha256 names $named, not $actual.") }
        }
    }
}
if (-not $Offline) {
    . (Join-Path $PSScriptRoot 'Release-Listing.ps1')
    $listing = Read-PluriBotReleaseListing
    if ($null -eq $listing) { $refusals.Add("Pluri-Bot's release listing could not be read.") }
    else {
        if ($Assets) {
            $held = @($listing | Where-Object { $_.tag -ceq $Tag } | ForEach-Object { $_.assets } | Sort-Object)
            if (($held -join '|') -cne ((@('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256') | Sort-Object) -join '|')) { $refusals.Add("The draft does not hold exactly the four release files; it holds '$($held -join ', ')'.") }
        }
        $versions = @($listing | Where-Object { -not $_.draft } | ForEach-Object { $m = [regex]::Match($_.tag, '\Av([1-9][0-9]{0,8})\z'); if ($m.Success) { [int]$m.Groups[1].Value } })
        $published = $AllowPublished -and $versions -contains $version
        if (-not $published -and @($versions | Where-Object { $_ -ge $version }).Count -gt 0) { $refusals.Add("Engine version $version is not higher than every published engine release.") }
        if (-not $published) {
            # The tag's own record never changes, so only the record on main can show that the author has given the version up.
            $mainText = & gh api ('repos/' + $script:EngineReleaseRepository + '/contents/records/releases/' + $Tag + '.json?ref=refs%2Fheads%2Fmain') -H 'Accept: application/vnd.github.raw+json' | Out-String
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($mainText)) { $refusals.Add("The release record of $Tag on main could not be read, so whether the version has been given up is unknown.") }
            else {
                # A record without the field counts as not given up.
                $superseded = & $field 'superseded' ($mainText | ConvertFrom-Json -DateKind String)
                if ($null -ne $superseded) { $refusals.Add("Engine version $version has been given up: superseded in its release record on main says '$superseded'.") }
            }
        }
    }
}
foreach ($refusal in $refusals) { "REFUSED $refusal" }
if ($refusals.Count -gt 0) { exit 1 }
"ENGINE RELEASE CHECKS PASSED for $Tag, engine sha256 $($record.engine_sha256)"
