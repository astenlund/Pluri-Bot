param([Parameter(Mandatory)][string]$Tag, [string]$BuildDirectory = (Join-Path $PSScriptRoot '..\build'), [switch]$AllowPublished)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Run by the release workflow after the release checks pass: creates the tag's release as a draft holding the engine file, the hello-world
# base and their SHA-256 files. Nothing here publishes. The script finds the tag's release in the repository's release listing, so a listing
# that cannot be read stops the run rather than counting as no release. A rerun on the same tag finds the draft it created, uploads any built
# file the draft lacks, as after an upload that failed, and keeps the draft when its assets are the built bytes. It stops when they are not,
# when the release is no longer a draft, or when more than one release carries the tag. With -AllowPublished, a rerun that finds the
# release published leaves it as it is and succeeds, because the publication step then reads it back.
. (Join-Path $PSScriptRoot 'Release-Draft.ps1')
$BuildDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BuildDirectory)
$repository = $script:EngineReleaseRepository
$names = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
$engine = (([IO.File]::ReadAllText((Join-Path $BuildDirectory 'engine.cmd.sha256'))).Trim() -split '\s+')[0]
$draft = Save-ReleaseDraft -Repository $repository -Tag $Tag -Directory $BuildDirectory -Names $names -Title ('Pluri-Bot ' + $Tag) -Notes ('Pluri-Bot engine version ' + $Tag.Substring(1) + '. Engine SHA-256 ' + $engine + '.') -AllowPublished:$AllowPublished
if ($draft.State -ceq 'created') { "created the draft $Tag, engine sha256 $engine"; exit 0 }
if ($draft.State -ceq 'published') { "the release $Tag is already published"; exit 0 }
foreach ($name in $draft.Uploaded) { "uploaded $name to the draft $Tag" }
Assert-ReleaseFiles -Repository $repository -Tag $Tag -Directory $BuildDirectory -Names $names
"the draft $Tag holds this build, engine sha256 $engine"
