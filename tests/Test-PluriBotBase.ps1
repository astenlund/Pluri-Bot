param(
    [string]$UpdaterPath = (Join-Path $PSScriptRoot '..\build\Pluri-Bot.cmd'),
    # The engine file the base was assembled from; by default the one built beside it.
    [string]$EnginePath = '',
    [string]$MissionPath = (Join-Path $PSScriptRoot '..\missions\hello-world'),
    # The share of the cases that this process runs, which the harness describes.
    [string]$Part = '1/1'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The cases that read the hello-world base: the base carries the engine it was assembled from and runs as a plain mission, the
# single-instance guard holds its folder, and its store view lists the engine file and the removable records but no record of its own;
# the base beside DLSS packages built from the fixture mission in fixtures/dlss5-mission, in one store; and the cases of this repository's
# build and release tools. The shared helpers come from PluriBotHarness.ps1, which this repository owns. The helpers below serve only this
# file: they approve a fixture engine, build DLSS packages from the fixture mission, and create a candidate of the engine release. The
# launches use isolated stores and a stub host; run this file only through tools/Invoke-SuiteOffscreen.ps1.
$UpdaterPath = [IO.Path]::GetFullPath($UpdaterPath)
if ($EnginePath.Length -eq 0) { $EnginePath = Join-Path (Split-Path -Parent $UpdaterPath) 'engine.cmd' }
$EnginePath = [IO.Path]::GetFullPath($EnginePath)
$MissionPath = [IO.Path]::GetFullPath($MissionPath)
# Read before the harness creates its scratch folder, so a missing engine file leaves nothing behind.
$script:EngineSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($EnginePath))).ToLowerInvariant()
. (Join-Path $PSScriptRoot 'PluriBotHarness.ps1') -UpdaterPath $UpdaterPath -Part $Part
. (Join-Path $PSScriptRoot 'PluriBotReleaseTools.ps1')

function Approve-PluriBotFixtureEngine {
    param([Parameter(Mandatory=$true)]$Fixture)

    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($Fixture.Updater)) -Strict
    $saved = @{ Console = $script:PluriBotConsole; Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Version = $script:PluriBotEngineVersion }
    try {
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Enter')
        $script:PluriBotExecutingIdentity = $identity
        $script:PluriBotExecutingEngineSha256 = $identity.EngineSha256
        $script:PluriBotEngineVersion = $identity.Version
        Invoke-PluriBotWithLocalAppData -Path $Fixture.LocalAppData -Action {
            if ($identity.MissionId -ceq 'dlss5') {
                $startup = Invoke-PluriBotStartupReconciliation -Path $Fixture.Updater -Executing $identity -CanAsk
            }
            else {
                $startup = Invoke-PluriBotPlainStartup -Path $Fixture.Updater -Executing $identity
            }
            Assert-PluriBotTrue (-not $startup.Reexecute) 'First-use trust requested a re-execution.'
        }
    }
    finally {
        $script:PluriBotConsole = $saved.Console
        $script:PluriBotExecutingIdentity = $saved.Identity
        $script:PluriBotExecutingEngineSha256 = $saved.Engine
        $script:PluriBotEngineVersion = $saved.Version
    }
}

function New-PluriBotDlssPackageBytes {
    param([int]$MissionVersion = 1, [switch]$Unmarked, [string]$MissionNote, [int]$EngineVersion = $script:CandidateVersion)

    # The base's engine, declared as the given version, carrying the fixture mission that declares dlss5, at the given mission version. A mission note appends a line to
    # MISSION.md, which gives a package other published bytes at the same pair whether or not the base carries a build mark.
    $mission = [IO.File]::ReadAllBytes((Join-Path $script:DlssFixturePath 'MISSION.md'))
    if ($MissionNote) { $mission = [byte[]]($mission + [Text.Encoding]::ASCII.GetBytes($MissionNote + [char]13 + [char]10)) }
    $files = [ordered]@{ 'MISSION.md' = $mission }
    $project = [IO.File]::ReadAllText((Join-Path $script:DlssFixturePath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
    $project['mission_version'] = $MissionVersion
    $files['PROJECT.json'] = [Text.Encoding]::ASCII.GetBytes(($project | ConvertTo-Json -Compress -Depth 8) + [char]13 + [char]10)
    $bytes = Set-PluriBotPackageSections -Bytes (New-PluriBotVersionBytes -Version $EngineVersion) -Bodies ([ordered]@{ MISSION = (ConvertTo-PluriBotMissionBody $files) })
    if ($Unmarked) { $bytes = ConvertTo-PluriBotUnmarkedBytes $bytes }

    return ,$bytes
}

function New-PluriBotReleaseRecordText {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][string]$Tag, [hashtable]$Change = @{})

    # The release record of $Tag, as records/releases/README.md describes it, naming the hashes of the fixture's engine file and base, with
    # each field of $Change put in place of its value.
    $hash = { param($Name) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes((Join-Path $Fixture.Build $Name)))).ToLowerInvariant() }
    $record = [ordered]@{ schema = 1; tag = $Tag; engine_version = [int]$Tag.Substring(1); engine_sha256 = (& $hash 'engine.cmd'); base_sha256 = (& $hash 'Pluri-Bot.cmd'); commit = $null; outcomes = [ordered]@{}; superseded = $null }
    foreach ($key in $Change.Keys) { $record[$key] = $Change[$key] }

    return ConvertTo-Json -InputObject $record -Depth 3
}

function Write-PluriBotReleaseBuildRecord {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][string]$Tag, [hashtable]$Change = @{})

    # Writes a build\build-record.json holding the fields of the one tools/Build-Release.ps1 leaves for a release-candidate build of $Tag
    # at the fixture's HEAD that Test-EngineRelease.ps1 reads, with each field of $Change put in place of its value. On its first call it makes the fixture a repository with one commit, of an
    # empty tree and written without running hooks, because Test-EngineRelease.ps1 compares the build's commit with HEAD of the folder
    # above its tools.
    if (-not (Test-Path -LiteralPath (Join-Path $Fixture.Root '.git'))) {
        $null = & git -C $Fixture.Root init -q
        $tree = (& git -C $Fixture.Root write-tree | Out-String).Trim()
        $commit = (& git -C $Fixture.Root -c user.name=fixture -c user.email=fixture@example.invalid commit-tree $tree -m fixture | Out-String).Trim()
        $null = & git -C $Fixture.Root update-ref HEAD $commit
    }
    $head = (& git -C $Fixture.Root rev-parse HEAD | Out-String).Trim()
    $build = [ordered]@{ engine_version = [int]$Tag.Substring(1); base_kind = 'release'; release_candidate = $head; commit = $head; source_clean = $true }
    foreach ($key in $Change.Keys) { $build[$key] = $Change[$key] }
    [IO.File]::WriteAllText((Join-Path $Fixture.Build 'build-record.json'), (ConvertTo-Json -InputObject $build) + "`r`n", [Text.UTF8Encoding]::new($false))
}

function New-PluriBotCandidateFixture {
    param([Parameter(Mandatory=$true)][string]$Name)

    # The release tools fixture as a clone of a bare origin: main at a base commit, and the branch r/v7 one commit ahead of it, checked out
    # and built as the release kind. The origin is a real repository, so the pushes, their atomicity and their leases are Git's own.
    $fixture = New-PluriBotReleaseToolsFixture -Name $Name
    $root = $fixture.Root
    $origin = Join-Path $script:ScratchRoot ($Name + '-origin.git')
    $null = & git init -q --bare $origin
    # A hooks folder that the machine's global Git configuration names would otherwise replace the origin's own.
    $null = & git -C $origin config core.hooksPath (Join-Path $origin 'hooks')
    $null = & git -C $root init -q
    $hooks = Join-Path $root 'no-hooks'
    $null = New-Item -ItemType Directory -Force $hooks, (Join-Path $root 'engine'), (Join-Path $root 'records\releases')
    foreach ($setting in @(@('core.hooksPath', $hooks), @('core.autocrlf', 'false'), @('commit.gpgsign', 'false'), @('user.name', 'fixture'), @('user.email', 'fixture@example.invalid'), @('remote.origin.url', $origin))) { $null = & git -C $root config $setting[0] $setting[1] }
    $git = { param([string[]]$Arguments) $text = (& git -C $root @Arguments 2>&1 | Out-String).Trim(); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text }.GetNewClosure()
    # A commit on top of a parent that adds one file, written without touching the checkout.
    $commit = {
        param([string]$Parent, [string]$File)

        $blob = & $git @('hash-object', '-w', (Join-Path $root 'engine\wrapper.cmd'))
        $env:GIT_INDEX_FILE = Join-Path $root 'plan-index'
        try {
            $null = & $git @('read-tree', $Parent)
            $null = & $git @('update-index', '--add', '--cacheinfo', "100644,$blob,$File")
            $tree = & $git @('write-tree')
        }
        finally { Remove-Item -LiteralPath Env:GIT_INDEX_FILE }

        return & $git @('commit-tree', $tree, '-p', $Parent, '-m', $File)
    }.GetNewClosure()
    $remote = { param([string]$Ref) @((& $git @('ls-remote', 'origin', $Ref)) -split '\s+')[0] }.GetNewClosure()
    $record = { param([string]$Commit) & $git @('show', ($Commit + ':records/releases/v7.json')) | ConvertFrom-Json -DateKind String }.GetNewClosure()
    [IO.File]::WriteAllText((Join-Path $root '.gitignore'), "/build/`n/stub/`n/no-hooks/`n/release-records/`n/plan-*`n")
    [IO.File]::WriteAllText((Join-Path $root 'records\releases\v6.json'), "{}`r`n")
    $commits = foreach ($version in @(6, 7)) {
        [IO.File]::WriteAllText((Join-Path $root 'engine\wrapper.cmd'), "rem PLURI_BOT_ENGINE_VERSION=$version`r`n")
        [IO.File]::WriteAllText((Join-Path $root 'engine\payload.ps1'), "`$script:PluriBotEngineVersion = $version`r`n")
        $null = & $git @('add', '-A')
        $null = & $git @('commit', '--quiet', '-m', "engine $version")
        & $git @('rev-parse', 'HEAD')
    }
    $null = & $git @('checkout', '--quiet', '--detach', $commits[1])
    $null = & $git @('push', '--quiet', 'origin', ($commits[0] + ':refs/heads/main'), ($commits[1] + ':refs/heads/r/v7'))
    $hash = { param([string]$File) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes((Join-Path $fixture.Build $File)))).ToLowerInvariant() }
    $hashes = @{ engine_sha256 = (& $hash 'engine.cmd'); base_sha256 = (& $hash 'Pluri-Bot.cmd') }
    Write-PluriBotReleaseBuildRecord -Fixture $fixture -Tag 'v7' -Change $hashes

    return [pscustomobject]@{
        Root = $root; Stub = $fixture.Stub; Build = $fixture.Build; Origin = $origin; Base = $commits[0]; Candidate = $commits[1]
        EngineSha256 = $hashes.engine_sha256; BaseSha256 = $hashes.base_sha256; Git = $git; Commit = $commit; Remote = $remote; Record = $record
    }
}

$script:DlssFixturePath = Join-Path $PSScriptRoot 'fixtures\dlss5-mission'

try {
    Invoke-PluriBotCase 'package hello-world base shares the engine and runs as a plain mission' {
        $baseBytes = $script:CandidateBytes
        $base = $script:CandidateIdentity
        Assert-PluriBotTrue ($base.MissionId -ceq 'hello-world' -and $base.EngineSha256 -ceq $script:EngineSha256 -and $base.PublishedSha256 -ceq $base.Sha256 -and $base.State.Empty -and -not $base.Project.Rerun) 'The base is not a published hello-world package on the engine file''s engine.'
        $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-base' -StubBody @('exit /b 0')
        [IO.File]::WriteAllBytes($fixture.Updater, $baseBytes)
        Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = $base.EngineSha256 }
        $status = Get-PluriBotLaunchStatus $fixture
        Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)).ExitCode 0 'The base''s new-package box could not be accepted.'
        $run = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', $status.expect)
        Assert-PluriBotEqual $run.ExitCode 0 "The base did not run: $($run.StandardOutput) $($run.StandardError)"
        Assert-PluriBotTrue (-not (Get-PluriBotLaunchStatus $fixture).armed) 'The base stayed armed after a run.'
        $folder = Join-Path $fixture.Root 'edits'
        New-Item -ItemType Directory -Force $folder | Out-Null
        $mission = [IO.File]::ReadAllText((Join-Path $MissionPath 'MISSION.md')).Replace('{{package_dir}}', '{{package_dir}} (edited)')
        [IO.File]::WriteAllText((Join-Path $folder 'MISSION.md'), $mission)
        $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', (Get-PluriBotLaunchStatus $fixture).expect, $folder)
        Assert-PluriBotEqual $absorb.ExitCode 0 "The base did not absorb a mission edit: $($absorb.StandardOutput) $($absorb.StandardError)"
        Assert-PluriBotTrue (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -Strict).State.MissionEdited 'The base''s absorb did not mark the mission as edited.'
    }

    Invoke-PluriBotCase 'guard holds the hello-world base folder too' {
        $baseBytes = $script:CandidateBytes
        $fixture = New-PluriBotIsolatedLaunchFixture -Name 'guard-base' -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
        $started = Join-Path $fixture.StubRoot 'started.txt'
        [IO.File]::WriteAllBytes($fixture.Updater, $baseBytes)
        Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = (Get-PluriBotBootstrapIdentity -Bytes $baseBytes).EngineSha256 }
        $status = Get-PluriBotLaunchStatus $fixture
        Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)).ExitCode 0 'The base''s new-package box could not be accepted.'
        $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
        try {
            $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', $status.expect) -Environment @{ PLURI_BOT_TEST_STARTED_PATH = $started }
            Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains('Execute refused: ' + (Get-PluriBotHolderText $holder))) "The base ran while another process held its folder (exit $($process.ExitCode)): $($process.StandardOutput)"
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'The base started its agent while another process held its folder.'
        }
        finally { Stop-PluriBotGuardHolder $holder }
    }

    Invoke-PluriBotCase 'store menu of the hello-world base lists the engine file and the removable records, but no record of its own' {
        $opened = [Collections.Generic.List[string]]::new()
        $savedOpen = $script:PluriBotOpenFile
        $script:PluriBotOpenFile = { param($FilePath) $opened.Add($FilePath) }
        try {
            Invoke-PluriBotPackageInteraction -Name 'store-menu-base' -Bytes $script:CandidateBytes -Action {
                param($PackagePath, $Game)
                $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Slot Game' -Fields @{ folder_token = ('e' * 48); game_fingerprint = ('c' * 64); transaction_status = 'stage 1' }
                $unreadable = Join-Path (Get-PluriBotLocationsDirectory) (Get-PluriBotTestLocationFolderName 'C:\Gone\Slot Broken')
                New-Item -ItemType Directory -Force $unreadable | Out-Null
                $view = Get-PluriBotStoreView -Path $PackagePath
                Assert-PluriBotTrue ($null -eq $view.OwnStatus -and $view.Removable.Count -eq 2) "The base view did not list the records without one of its own: $($view.OwnStatus) $($view.Removable.Count)"
                foreach ($target in @($orphan, $unreadable)) {
                    $index = [array]::IndexOf(@((Get-PluriBotStoreView -Path $PackagePath).Removable | ForEach-Object { $_.Folder.Path }), $target) + 1
                    $script:PluriBotConsole = New-PluriBotSubstitutedConsole @([string]$index, 'Enter', 'y', 'Enter', 'Escape')
                    Invoke-PluriBotStoreMenu -Path $PackagePath
                    $output = $script:PluriBotConsole.Output -join "`n"
                    Assert-PluriBotEqual (Test-Path -LiteralPath $target) $false "The base view did not remove $target"
                    Assert-PluriBotTrue (-not $output.Contains('This location''s record')) 'The base view showed a record of its own.'
                }
            }
        }
        finally { $script:PluriBotOpenFile = $savedOpen }
    }

    Invoke-PluriBotCase 'package a hello-world base and a DLSS package sharing a pair launch in either order on a fresh store' {
        $dlss = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion $script:CandidateIdentity.MissionVersion -Unmarked) -Strict
        Assert-PluriBotTrue ($dlss.Version -eq $script:CandidateIdentity.Version -and $dlss.MissionVersion -eq $script:CandidateIdentity.MissionVersion) 'The DLSS package does not share the base''s pair.'
        $pair = Get-PluriBotPairKey $dlss
        foreach ($order in @('hello-first', 'dlss-first')) {
            $hello = New-PluriBotIsolatedLaunchFixture -Name ('shared-pair-' + $order + '-hello')
            $game = New-PluriBotIsolatedLaunchFixture -Name ('shared-pair-' + $order + '-dlss')
            $game.Updater = Join-Path $game.Game 'DLSS5-Bot.cmd'
            [IO.File]::WriteAllBytes($game.Updater, $dlss.Bytes)
            $game.LocalAppData = $hello.LocalAppData
            $game.MachineDirectory = $hello.MachineDirectory
            # The copies launched before any release is recorded, in order, each with the mission it must keep.
            $early = @([pscustomobject]@{ Copy = $game; Mission = 'dlss5' })
            if ($order -ceq 'hello-first') { $early = @([pscustomobject]@{ Copy = $hello; Mission = 'hello-world' }) + $early }

            $unanswered = Invoke-PluriBotIsolatedLaunch -Fixture $early[0].Copy -Arguments @('--internal-status')
            Assert-PluriBotTrue ($unanswered.ExitCode -eq 4 -and $unanswered.StandardError.Contains('Trusting this package''s engine was declined')) "The first launch did not reach the engine trust question ($order): $($unanswered.StandardError)"
            Approve-PluriBotFixtureEngine $early[0].Copy
            foreach ($launch in $early) {
                Assert-PluriBotEqual (Get-PluriBotLaunchStatus $launch.Copy).mission_id $launch.Mission "The launch did not keep its mission ($order)."
                Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
                    $trust = (Read-PluriBotTrustState).Trust
                    Assert-PluriBotTrue ($trust.Releases.Count -eq 0 -and $trust.EngineEntries[[int]$script:CandidateVersion] -ceq $script:CandidateIdentity.EngineSha256) "The launch recorded a release or lost the shared engine record ($order)."
                }
            }
            # The DLSS copy's worker fetches the latest release and records it, since the copy holds that release's bytes.
            $responses = Join-Path $hello.Root 'responses'
            Write-PluriBotRecordedRelease -Folder $responses -Package $dlss.Bytes
            Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
                Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action {
                    $staging = Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate) -Current ([pscustomobject]@{ Engine = $dlss.Version; Release = 'none'; PublishedSha256 = $dlss.PublishedSha256; Unedited = $true })
                    Assert-PluriBotEqual $staging.State 'no-update' "The worker's fetch did not find the DLSS copy current ($order)."
                }
                Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.Releases[$pair] $dlss.PublishedSha256 "The worker's fetch did not record the release of the shared pair ($order)."
            }
            # The base launches and runs beside the DLSS release record of its own pair, as itself, and leaves the record alone.
            $base = [IO.File]::ReadAllBytes($hello.Updater)
            $status = Get-PluriBotLaunchStatus $hello
            Assert-PluriBotTrue ($status.mission_id -ceq 'hello-world' -and $status.version -eq $script:CandidateIdentity.Version) "The base did not launch as itself beside the DLSS release of its pair ($order)."
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($hello.Updater)) -Right $base) "The base's launch beside the DLSS release of its pair changed its file ($order)."
            Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $hello -Arguments @('--internal-accept', $status.expect)).ExitCode 0 "The base's new-package box could not be accepted ($order)."
            $run = Invoke-PluriBotIsolatedLaunch -Fixture $hello -Arguments @('--internal-execute', (Get-PluriBotLaunchStatus $hello).expect)
            Assert-PluriBotEqual $run.ExitCode 0 "The base did not run beside the DLSS release of its pair ($order): $($run.StandardOutput) $($run.StandardError)"
            $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($hello.Updater)) -Strict
            Assert-PluriBotTrue ($after.MissionSha256 -ceq $script:CandidateIdentity.MissionSha256 -and $after.EngineSha256 -ceq $script:CandidateIdentity.EngineSha256 -and -not $after.State.MissionEdited) "The base's run beside the DLSS release of its pair changed its engine or mission ($order)."
            Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
                $trust = (Read-PluriBotTrustState).Trust
                Assert-PluriBotTrue ($trust.Releases.Count -eq 1 -and $trust.Releases[$pair] -ceq $dlss.PublishedSha256) "The base's launches changed the DLSS release record ($order)."
                Assert-PluriBotTrue $trust.MissionEngines['hello-world'].Contains([int]$script:CandidateVersion) "The base's engine history lost its version ($order)."
            }
        }
    }

    Invoke-PluriBotCase 'package a hello-world launch beside a newer DLSS release leaves its engine, its mission and the shared AppData copy unchanged' {
        $nextEngine = [int]$script:CandidateVersion + 1
        $releases = [ordered]@{
            mission = New-PluriBotDlssPackageBytes -MissionVersion ([int]$script:CandidateIdentity.MissionVersion + 1) -Unmarked
            engine = New-PluriBotDlssPackageBytes -MissionVersion ([int]$script:CandidateIdentity.MissionVersion) -EngineVersion $nextEngine -Unmarked
        }
        foreach ($half in $releases.Keys) {
            $fixture = New-PluriBotIsolatedLaunchFixture -Name "base-beside-newer-$half" -StubBody @('exit /b 0')
            $newer = Get-PluriBotBootstrapIdentity -Bytes $releases[$half] -Strict
            Assert-PluriBotTrue (($newer.Version -eq $nextEngine) -eq ($half -ceq 'engine') -and ($newer.EngineSha256 -cne $script:CandidateIdentity.EngineSha256) -eq ($half -ceq 'engine')) "The DLSS release does not have the engine this round needs ($half)."
            $slot = Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'
            [IO.File]::WriteAllBytes($slot, $newer.Bytes)
            $engines = @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
            $engines[[int]$newer.Version] = $newer.EngineSha256
            Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Whole @{ (Get-PluriBotPairKey $newer) = $newer.Sha256 } -Engine $engines -History @{ 'hello-world' = @([int]$script:CandidateVersion); 'dlss5' = @([int]$newer.Version) }
            $assertKept = {
                param([string]$Launch)
                $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
                Assert-PluriBotTrue ($after.Version -eq $script:CandidateVersion -and $after.EngineSha256 -ceq $script:CandidateIdentity.EngineSha256) "$Launch beside a DLSS release with a newer $half changed the base's engine."
                Assert-PluriBotTrue ($after.MissionId -ceq 'hello-world' -and $after.MissionSha256 -ceq $script:CandidateIdentity.MissionSha256) "$Launch beside a DLSS release with a newer $half changed the base's mission."
                Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($slot)) -Right ([byte[]]$newer.Bytes)) "$Launch beside a DLSS release with a newer $half changed the shared AppData copy."
            }
            $status = Get-PluriBotLaunchStatus $fixture
            & $assertKept 'A status launch'
            Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)).ExitCode 0 "The base's new-package box could not be accepted ($half)."
            $run = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', (Get-PluriBotLaunchStatus $fixture).expect)
            Assert-PluriBotEqual $run.ExitCode 0 "The base did not run beside a DLSS release with a newer ${half}: $($run.StandardOutput) $($run.StandardError)"
            & $assertKept 'A run'
        }
    }
    Invoke-PluriBotCase 'package an older unrecorded DLSS engine is admitted after a newer hello-world engine' {
        $hello = New-PluriBotIsolatedLaunchFixture -Name 'newer-hello-first'
        $game = New-PluriBotIsolatedLaunchFixture -Name 'older-dlss-second'
        $game.Updater = Join-Path $game.Game 'DLSS5-Bot.cmd'
        $game.LocalAppData = $hello.LocalAppData
        $game.MachineDirectory = $hello.MachineDirectory
        $older = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -Unmarked) -Strict
        $newerVersion = [int]$older.Version + 1
        $newer = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotVersionBytes -Version $newerVersion) -Strict
        [IO.File]::WriteAllBytes($hello.Updater, $newer.Bytes)
        [IO.File]::WriteAllBytes($game.Updater, $older.Bytes)

        Approve-PluriBotFixtureEngine $hello
        $status = Get-PluriBotLaunchStatus $hello
        Assert-PluriBotTrue ($status.mission_id -ceq 'hello-world' -and $status.version -eq $newerVersion) 'The newer hello-world package did not start.'
        Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.EngineEntries.Count -eq 1 -and $trust.EngineEntries[$newerVersion] -ceq $newer.EngineSha256 -and $trust.MissionEngines['hello-world'].Contains($newerVersion)) 'The first launch did not record the newer hello-world engine alone.'
            Assert-PluriBotTrue ($trust.Releases.Count -eq 0 -and -not $trust.MissionEngines.ContainsKey('dlss5')) 'The hello-world launch wrote DLSS trust.'
        }

        $unanswered = Invoke-PluriBotIsolatedLaunch -Fixture $game -Arguments @('--internal-status')
        Assert-PluriBotTrue ($unanswered.ExitCode -eq 4 -and $unanswered.StandardError.Contains('Trusting this package''s engine was declined')) "The older DLSS engine did not reach the first-use question: $($unanswered.StandardError)"
        Approve-PluriBotFixtureEngine $game
        $status = Get-PluriBotLaunchStatus $game
        Assert-PluriBotTrue ($status.mission_id -ceq 'dlss5' -and $status.version -eq $older.Version) 'The older DLSS package did not start.'
        Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotEqual $trust.EngineEntries[[int]$older.Version] $older.EngineSha256 'First use did not record the older DLSS engine.'
            Assert-PluriBotEqual $trust.EngineEntries[$newerVersion] $newer.EngineSha256 'Admitting the older DLSS engine changed the newer hello-world engine record.'
            Assert-PluriBotTrue ($trust.Releases.Count -eq 0 -and -not $trust.MissionEngines.ContainsKey('dlss5')) 'The unverified DLSS copy wrote a release record or a DLSS mission history entry.'
        }
    }

    Invoke-PluriBotCase 'package a newer hello-world engine converted to DLSS still lets the older DLSS copy take its successor' {
        $fixture = New-PluriBotIsolatedLaunchFixture -Name 'base-turned-dlss'
        $game = New-PluriBotIsolatedLaunchFixture -Name 'base-turned-dlss-older-game'
        $game.Updater = Join-Path $game.Game 'DLSS5-Bot.cmd'
        $game.LocalAppData = $fixture.LocalAppData
        $game.MachineDirectory = $fixture.MachineDirectory
        $older = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -Unmarked) -Strict
        [IO.File]::WriteAllBytes($game.Updater, $older.Bytes)
        Write-PluriBotMachineTrustFixture -MachineDirectory $game.MachineDirectory -Whole @{ (Get-PluriBotPairKey $older) = $older.Sha256 }
        $null = Get-PluriBotLaunchStatus $game

        $newerVersion = [int]$older.Version + 1
        [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotVersionBytes -Version $newerVersion))
        Approve-PluriBotFixtureEngine $fixture
        $status = Get-PluriBotLaunchStatus $fixture
        Assert-PluriBotEqual ([int]$status.version) $newerVersion 'The fixture did not launch on the newer engine.'

        $edits = Join-Path $fixture.Root 'edits'
        New-Item -ItemType Directory -Force $edits | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:DlssFixturePath 'MISSION.md') -Destination $edits
        $project = [IO.File]::ReadAllText((Join-Path $script:DlssFixturePath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
        $project['tests'] = ([IO.File]::ReadAllText((Join-Path $MissionPath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable)['tests']
        [IO.File]::WriteAllText((Join-Path $edits 'PROJECT.json'), ($project | ConvertTo-Json -Compress -Depth 8) + "`r`n", [Text.ASCIIEncoding]::new())
        $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', $status.expect, $edits)
        Assert-PluriBotEqual $absorb.ExitCode 0 "The newer base did not absorb the DLSS mission: $($absorb.StandardOutput) $($absorb.StandardError)"
        $renamed = Join-Path $fixture.Game 'DLSS5-Bot.cmd'
        Move-Item -LiteralPath $fixture.Updater -Destination $renamed
        $backup = $fixture.Updater + '.bkp'
        if (Test-Path -LiteralPath $backup -PathType Leaf) { Move-Item -LiteralPath $backup -Destination ($renamed + '.bkp') }
        $fixture.Updater = $renamed
        $status = Get-PluriBotLaunchStatus $fixture
        Assert-PluriBotTrue ($status.mission_id -ceq 'dlss5' -and $status.version -eq $newerVersion) 'The converted copy did not launch as DLSS on the newer engine.'
        $converted = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($renamed)) -Strict
        Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $converted.State) 'none' 'The converted copy recorded an own DLSS release.'
        Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.EngineEntries[$newerVersion] -ceq $converted.EngineSha256 -and $trust.MissionEngines['dlss5'].Contains([int]$older.Version) -and -not $trust.MissionEngines['dlss5'].Contains($newerVersion)) 'The converted copy changed the DLSS engine maximum.'
        }

        # Another game has advanced the canonical slot to a verified mission-only successor on the older engine.
        $successor = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion ($older.MissionVersion + 1) -Unmarked) -Strict
        Write-PluriBotMachineTrustFixture -MachineDirectory $game.MachineDirectory -Whole @{ (Get-PluriBotPairKey $successor) = $successor.Sha256 }
        [IO.File]::WriteAllBytes((Join-Path $game.MachineDirectory 'DLSS5-Bot.cmd'), $successor.Bytes)
        $status = Get-PluriBotLaunchStatus $game
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($game.Updater)) -Strict
        Assert-PluriBotTrue ($status.update_pending -and $after.PublishedSha256 -ceq $successor.Sha256 -and $after.EngineSha256 -ceq $older.EngineSha256) 'The older DLSS copy did not take the verified successor on its engine.'
    }

    Invoke-PluriBotCase 'package a DLSS mission absorbed into the hello-world base records no DLSS release, runs only once renamed, and its worker stages a DLSS release' {
        $edits = Join-Path $script:ScratchRoot 'dlss-absorb-edits'
        New-Item -ItemType Directory -Force $edits | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:DlssFixturePath 'MISSION.md') -Destination $edits
        # The base's test file stays in the package, so the dropped PROJECT.json keeps declaring it.
        $project = [IO.File]::ReadAllText((Join-Path $script:DlssFixturePath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
        $project['tests'] = ([IO.File]::ReadAllText((Join-Path $MissionPath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable)['tests']
        [IO.File]::WriteAllText((Join-Path $edits 'PROJECT.json'), ($project | ConvertTo-Json -Compress -Depth 8) + "`r`n", [Text.ASCIIEncoding]::new())
        $helloEdit = Join-Path $script:ScratchRoot 'dlss-absorb-hello-edit'
        New-Item -ItemType Directory -Force $helloEdit | Out-Null
        [IO.File]::WriteAllText((Join-Path $helloEdit 'MISSION.md'), [IO.File]::ReadAllText((Join-Path $MissionPath 'MISSION.md')).Replace('{{package_dir}}', '{{package_dir}} (edited)'))
        foreach ($history in @('first-edit', 'after-hello-edit')) {
            $fixture = New-PluriBotIsolatedLaunchFixture -Name ('dlss-absorb-' + $history) -StubBody @('exit /b 0')
            Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
            if ($history -ceq 'after-hello-edit') {
                $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', (Get-PluriBotLaunchStatus $fixture).expect, $helloEdit)
                Assert-PluriBotEqual $absorb.ExitCode 0 "The base did not absorb a hello-world edit: $($absorb.StandardOutput) $($absorb.StandardError)"
            }
            $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', (Get-PluriBotLaunchStatus $fixture).expect, $edits)
            Assert-PluriBotEqual $absorb.ExitCode 0 "The base did not absorb the DLSS mission ($history): $($absorb.StandardOutput) $($absorb.StandardError)"
            $copy = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -Strict
            Assert-PluriBotTrue ($copy.MissionId -ceq 'dlss5' -and $copy.State.MissionEdited -and (Get-PluriBotStateOwnRelease $copy.State) -ceq 'none') "The absorbed DLSS mission did not record the no-DLSS-release value ($history)."
            # Execute under the base's file name refuses with the rename instruction.
            $refused = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', (Get-PluriBotExpectationToken $copy))
            Assert-PluriBotTrue ($refused.ExitCode -eq 4 -and $refused.StandardError.Contains('declares the file name DLSS5-Bot.cmd, so it runs only under that name')) "Execute was not refused for the file name ($history): $($refused.StandardError)"
            $renamed = Join-Path $fixture.Game 'DLSS5-Bot.cmd'
            Move-Item -LiteralPath $fixture.Updater -Destination $renamed
            $backup = $fixture.Updater + '.bkp'
            if (Test-Path -LiteralPath $backup -PathType Leaf) { Move-Item -LiteralPath $backup -Destination ($renamed + '.bkp') }
            $fixture.Updater = $renamed
            $status = Get-PluriBotLaunchStatus $fixture
            Assert-PluriBotTrue ($status.mission_id -ceq 'dlss5' -and $status.mission_edited) "The renamed copy did not start as an edited DLSS copy ($history)."
            $arm = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $status.expect)
            Assert-PluriBotEqual $arm.ExitCode 0 "The renamed copy did not arm ($history): $($arm.StandardOutput) $($arm.StandardError)"
            $run = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', $status.expect) -Environment @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $null }
            Assert-PluriBotEqual $run.ExitCode 0 "The renamed copy did not run offline ($history): $($run.StandardOutput) $($run.StandardError)"

            $copy = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($renamed)) -Strict
            $release = New-PluriBotDlssPackageBytes -MissionVersion $copy.MissionVersion -Unmarked
            $releaseIdentity = Get-PluriBotBootstrapIdentity -Bytes $release -Strict
            $pair = Get-PluriBotPairKey $releaseIdentity
            Assert-PluriBotEqual $pair (Get-PluriBotPairKey $copy) 'The release does not carry the pair the copy embeds.'
            $responses = Join-Path $fixture.Root 'responses'
            Write-PluriBotRecordedRelease -Folder $responses -Package $release
            $saved = @{
                Self = $script:PluriBotSelfPath
                FileName = $script:PluriBotSelfFileName
                Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                Startup = $script:PluriBotStartup
                Agent = $script:PluriBotSelectedAgent
                Channel = $script:PluriBotChannel
                Worker = (Get-Variable -Name PluriBotWorker -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
                Responses = [Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_RECORDED_RESPONSES', 'Process')
            }
            try {
                $script:PluriBotSelfPath = $renamed
                $script:PluriBotSelfFileName = 'DLSS5-Bot.cmd'
                $script:PluriBotExecutingIdentity = $copy
                $script:PluriBotExecutingEngineSha256 = $copy.EngineSha256
                $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'claude' }
                $script:PluriBotChannel = $null
                $env:PLURI_BOT_TEST_RECORDED_RESPONSES = $responses
                Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
                    $script:PluriBotStartup = Invoke-PluriBotStartupReconciliation -Path $renamed -Executing $copy
                    $script:PluriBotExecutingIdentity = $script:PluriBotStartup.Executing
                    & {
                        # Production setup creates the channel. Run its worker synchronously and suppress the Windows toast.
                        function Invoke-PluriBotWindowsToast { param($Message) return $true }
                        function Start-PluriBotUpdateWorker {
                            param($Channel, $BootstrapPath)
                            Assert-PluriBotEqual $BootstrapPath $renamed 'Setup dispatched the worker for another copy.'
                            Assert-PluriBotEqual (Invoke-PluriBotBackgroundFetch -LaunchId $Channel.LaunchId -CompletionToken $Channel.CompletionToken) 0 'The worker did not complete its channel.'

                            return [pscustomobject]@{ State = 'started'; Process = $null }
                        }
                        try {
                            $notification = Prepare-PluriBotAgentNotification -BootstrapPath $renamed
                            Assert-PluriBotTrue ($null -ne $script:PluriBotChannel) "The renamed copy did not create a channel ($history): $notification"
                            $result = Read-PluriBotChannelStatus $script:PluriBotChannel
                            Assert-PluriBotTrue ($result['state'] -ceq 'staged' -and $result['staged_release'] -ceq $pair -and -not $result.Contains('current_release')) "The renamed copy did not stage its embedded pair without naming a current release ($history): $($result | ConvertTo-Json -Compress)"
                        }
                        finally {
                            if ($null -ne $script:PluriBotChannel) { Complete-PluriBotLaunchChannel -Channel $script:PluriBotChannel }
                        }
                    }
                }
            }
            finally {
                $script:PluriBotSelfPath = $saved.Self
                $script:PluriBotSelfFileName = $saved.FileName
                $script:PluriBotExecutingIdentity = $saved.Identity
                $script:PluriBotExecutingEngineSha256 = $saved.Engine
                $script:PluriBotStartup = $saved.Startup
                $script:PluriBotSelectedAgent = $saved.Agent
                $script:PluriBotChannel = $saved.Channel
                $script:PluriBotWorker = $saved.Worker
                $env:PLURI_BOT_TEST_RECORDED_RESPONSES = $saved.Responses
            }
        }
    }

    Invoke-PluriBotCase 'update a DLSS copy without a verified own release whose mission is the release''s takes the release whole, and an edited one keeps its mission' {
        # A stock copy first opened offline has no release record on this machine, so only its mission's equality to the release's tells it
        # apart from an edited copy; the local-engine variant has no published mission recorded by an adoption either.
        $release = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 1 -Unmarked) -Strict
        $stockBytes = New-PluriBotDlssPackageBytes -MissionVersion 1
        # The local mark goes directly after the version declaration, whatever mark, if any, the base's build kind gave the package.
        $declaration = 'rem PLURI_BOT_' + 'ENGINE_VERSION=' + $script:CandidateVersion + [char]13 + [char]10
        $localText = [Text.Encoding]::UTF8.GetString((ConvertTo-PluriBotUnmarkedBytes $stockBytes)).Replace($declaration, $declaration + 'rem PLURI_BOT_' + 'BUILD=local' + [char]13 + [char]10)
        $copies = [ordered]@{
            stock = Get-PluriBotBootstrapIdentity -Bytes $stockBytes -Strict
            local = Get-PluriBotBootstrapIdentity -Bytes ([Text.UTF8Encoding]::new($false).GetBytes($localText)) -Strict
        }
        Assert-PluriBotTrue ((Test-PluriBotLocalEngine $copies.local) -and $null -eq (Get-PluriBotStateField $copies.local.State 'ReleaseMissionHash')) 'The local-engine copy does not carry the local mark without a recorded published mission.'
        $trust = (New-PluriBotTrustFixture -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }).Trust
        $gate = [pscustomobject]@{ Tracked = $false; Backup = $false; BackupTracked = $false; State = 'no-git' }
        foreach ($name in $copies.Keys) {
            $copy = $copies[$name]
            Assert-PluriBotTrue ($copy.MissionSha256 -ceq $release.MissionSha256 -and -not (Test-PluriBotLocalMissionPublished $copy $trust)) "The $name copy is not an unrecorded copy carrying the release's mission."
            Assert-PluriBotTrue (-not (Test-PluriBotEngineOnlyUpdate $copy $release $trust)) "The $name copy carrying the release's mission was given an engine-only update."
            $plan = Get-PluriBotCopyUpdatePlan -Local $copy -Gate $gate -Trust $trust -Chosen $release
            Assert-PluriBotTrue (-not $plan.Skip -and -not $plan.EngineOnly -and -not $plan.Backup) "The $name copy's update plan is not a whole-file update without a .bkp: $($plan | ConvertTo-Json -Compress -Depth 2)"
            $updated = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $copy -Chosen $release -Trust $trust) -Strict
            Assert-PluriBotTrue ($updated.PublishedSha256 -ceq $release.PublishedSha256 -and -not $updated.State.MissionEdited -and $updated.State.Update.FromMissionHash -ceq $release.MissionSha256) "The $name copy did not take the release whole as an unedited copy."
        }

        # A copy whose mission differs from the release's still keeps it, takes only the engine and is offered the release's mission.
        $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 2) -Strict
        Assert-PluriBotTrue (Test-PluriBotEngineOnlyUpdate $edited $release $trust) 'A copy with another mission was not given an engine-only update.'
        $saved = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        try {
            # The release's engine is this engine, so the release check reads the assembled copy in this process.
            $script:PluriBotExecutingEngineSha256 = $release.EngineSha256
            $plan = Get-PluriBotCopyUpdatePlan -Local $edited -Gate $gate -Trust $trust -Chosen $release
        }
        finally { $script:PluriBotExecutingEngineSha256 = $saved }
        Assert-PluriBotTrue (-not $plan.Skip -and $plan.EngineOnly) "The edited copy's update plan is not an engine-only update: $($plan.Reason)"
        $kept = Get-PluriBotBootstrapIdentity -Bytes ([byte[]]$plan.Bytes) -Strict
        Assert-PluriBotTrue ($kept.MissionSha256 -ceq $edited.MissionSha256 -and $kept.State.MissionEdited -and $kept.State.Update.OfferedMissionHash -ceq $release.MissionSha256) 'The edited copy did not keep its mission with the release''s mission offered.'
    }

    Invoke-PluriBotCase 'stage a release over an unverified shared copy at its pair records the release, so the shared copy is adopted when it holds the release and named for recovery when it does not' {
        # The game copy has no verified own release and is not the release's published form, so the release is ahead of it and staging
        # reaches the shared copy, which sits at the release's pair without a release record on this machine.
        $copy = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 1) -Strict
        $release = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 2 -Unmarked) -Strict
        $pair = Get-PluriBotPairKey $release
        $engine = @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $current = [pscustomobject]@{ Engine = $copy.Version; Release = 'none'; PublishedSha256 = $copy.PublishedSha256; Unedited = $null -ne $copy.State -and -not $copy.State.MissionEdited }
        $slots = [ordered]@{
            release = $release
            other = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 2 -Unmarked -MissionNote 'Another edition.') -Strict
        }
        Assert-PluriBotTrue ($slots.other.PublishedSha256 -cne $release.PublishedSha256) 'The shared copy with other bytes has the release''s published form.'
        foreach ($name in $slots.Keys) {
            $slot = $slots[$name]
            $trust = (New-PluriBotTrustFixture -Engine $engine).Trust
            Assert-PluriBotTrue ((Get-PluriBotPairKey $slot) -ceq $pair -and -not (Test-PluriBotIdentityTrusted $slot $trust) -and (Get-PluriBotOwnRelease $copy $trust) -ceq 'none') "The $name shared copy is not an unverified copy at the release's pair beside a copy without an own release."
            $state = [pscustomobject]@{ Machine = [pscustomobject]@{ Trust = $trust }; Stage = [pscustomobject]@{ Kind = 'absent' }; Canonical = $slot }
            $decision = Get-PluriBotStageDecision -Remote $release -State $state -Current $current
            Assert-PluriBotTrue ($decision.Action -ceq 'no-update' -and $decision.RecordTrust) "Staging over the $name shared copy did not record the release: $($decision | ConvertTo-Json -Compress)"

            # The worker records the release's published form under its pair.
            $trust = (New-PluriBotTrustFixture -Whole @{ $pair = $release.PublishedSha256 } -Engine $engine).Trust
            $recovery = Test-PluriBotCanonicalRecoveryDue -Canonical $slot -Local $copy -Trust $trust
            if ($name -ceq 'release') {
                Assert-PluriBotTrue ((Test-PluriBotIdentityTrusted $slot $trust) -and -not $recovery) 'The shared copy holding the release was not verified by the release record, or was named for recovery.'
                $reconciled = Get-PluriBotReconciliationDecision -Executing $copy -Local $copy -Canonical $slot -Stage $null -Trust $trust
                Assert-PluriBotTrue ($reconciled.Action -ceq 'adopt' -and $reconciled.Chosen.PublishedSha256 -ceq $release.PublishedSha256) "The next launch does not adopt the verified shared copy: $($reconciled.Action)"
            }
            else {
                Assert-PluriBotTrue $recovery 'The shared copy with other bytes at a recorded pair was not named for recovery.'
                $state.Machine.Trust = $trust
                $again = Get-PluriBotStageDecision -Remote $release -State $state -Current $current
                Assert-PluriBotTrue ($again.Action -ceq 'no-update' -and -not $again.RecordTrust) "Staging again over the shared copy with other bytes was not a no-update without a record: $($again | ConvertTo-Json -Compress)"
                # Once the user moves the shared copy aside, the worker stages the release.
                $state.Canonical = $null
                $moved = Get-PluriBotStageDecision -Remote $release -State $state -Current $current
                Assert-PluriBotEqual $moved.Action 'staged' 'The release was not staged once the shared copy was moved aside.'
            }
        }

        # A copy with a verified own release below the release keeps its earlier decision: startup already names the untrusted shared copy
        # for recovery, so staging records nothing.
        $owned = [pscustomobject]@{ Engine = $copy.Version; Release = [string]$copy.Version + '-1'; PublishedSha256 = $copy.PublishedSha256; Unedited = $false }
        $state = [pscustomobject]@{ Machine = [pscustomobject]@{ Trust = (New-PluriBotTrustFixture -Engine $engine).Trust }; Stage = [pscustomobject]@{ Kind = 'absent' }; Canonical = $release }
        $decision = Get-PluriBotStageDecision -Remote $release -State $state -Current $owned
        Assert-PluriBotTrue ($decision.Action -ceq 'no-update' -and -not $decision.RecordTrust) "Staging for a copy with a verified own release recorded the release over the shared copy: $($decision | ConvertTo-Json -Compress)"
    }

    Invoke-PluriBotCase 'update leaves a .bkp that Git tracks beside an untracked copy, and skips an update that would replace an edit there' {
        # A game folder in a repository that tracks the copy's .bkp but not the copy itself, as when a user commits the .bkp an earlier
        # update wrote and leaves the copy out. The .bkp was written under an earlier spelling of the copy's name, which the engine accepts
        # in any case, so Git indexes it in lowercase.
        $folder = Join-Path $script:ScratchRoot 'tracked-backup'
        $null = New-Item -ItemType Directory -Force $folder
        $git = { param([string[]]$Arguments) $text = (& git -C $folder -c user.name=suite -c user.email=suite@example.invalid -c commit.gpgsign=false @Arguments 2>&1 | Out-String); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text.Trim() }
        $null = & $git @('init', '--quiet')
        $copyPath = Join-Path $folder 'DLSS5-Bot.cmd'
        $stockBytes = New-PluriBotDlssPackageBytes -MissionVersion 1
        [IO.File]::WriteAllBytes((Join-Path $folder 'dlss5-bot.cmd.bkp'), $stockBytes)
        $null = & $git @('add', 'dlss5-bot.cmd.bkp')
        $null = & $git @('commit', '--quiet', '-m', 'backup')
        [IO.File]::WriteAllBytes($copyPath, $stockBytes)
        $placed = {
            param([byte[]]$Bytes)
            $identity = Get-PluriBotBootstrapIdentity -Bytes $Bytes -Strict
            $identity | Add-Member -NotePropertyName Path -NotePropertyValue $copyPath -Force

            return $identity
        }
        $trust = (New-PluriBotTrustFixture -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }).Trust
        $stock = & $placed $stockBytes
        $gate = Get-PluriBotUpdaterGitGate -Local $stock -Trust $trust
        Assert-PluriBotTrue (-not $gate.Tracked -and $gate.BackupTracked -and -not $gate.Backup) "The gate did not report the tracked .bkp beside the untracked copy, or still asked for a .bkp: $($gate | ConvertTo-Json -Compress)"

        # An unedited copy's previous form is a published release, so its update goes ahead without the .bkp.
        $release = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 1 -Unmarked) -Strict
        $plan = Get-PluriBotCopyUpdatePlan -Local $stock -Gate $gate -Trust $trust -Chosen $release
        Assert-PluriBotTrue (-not $plan.Skip -and -not $plan.EngineOnly -and -not $plan.Backup) "The unedited copy's update is not a whole-file update without a .bkp: $($plan | ConvertTo-Json -Compress -Depth 2)"

        # An engine-only update keeps the edit in the copy, so it goes ahead without the .bkp too.
        $edited = & $placed (New-PluriBotDlssPackageBytes -MissionVersion 2)
        $saved = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        try {
            $script:PluriBotExecutingEngineSha256 = $release.EngineSha256
            $plan = Get-PluriBotCopyUpdatePlan -Local $edited -Gate $gate -Trust $trust -Chosen $release
        }
        finally { $script:PluriBotExecutingEngineSha256 = $saved }
        Assert-PluriBotTrue (-not $plan.Skip -and $plan.EngineOnly -and -not $plan.Backup) "The edited copy's engine-only update is not one without a .bkp: $($plan.Reason)"

        # A whole-file update replaces an edited mission, whose only copy would be the .bkp, so it is skipped with the remedy. No supported
        # launch reaches that branch with an edited copy: an edited DLSS copy takes the engine-only update above, and a hello-world copy
        # runs no update plan. The branch is a defensive one, so the case calls the plan directly with an edited hello-world copy to show it.
        $helloRelease = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes) -Strict
        $files = [ordered]@{}
        foreach ($name in $script:CandidateIdentity.MissionFiles.Keys) { $files[$name] = $script:CandidateIdentity.MissionFiles[$name] }
        $files['MISSION.md'] = [byte[]]($files['MISSION.md'] + [Text.Encoding]::ASCII.GetBytes('An edited line.' + [char]13 + [char]10))
        $helloEdited = & $placed (Set-PluriBotPackageSections -Bytes $script:CandidateBytes -Bodies ([ordered]@{ MISSION = (ConvertTo-PluriBotMissionBody $files) }))
        Assert-PluriBotTrue ($helloEdited.MissionSha256 -cne $helloRelease.MissionSha256 -and -not (Test-PluriBotEngineOnlyUpdate $helloEdited $helloRelease $trust)) 'The edited hello-world copy is not one that a whole-file update replaces.'
        $plan = Get-PluriBotCopyUpdatePlan -Local $helloEdited -Gate $gate -Trust $trust -Chosen $helloRelease
        Assert-PluriBotTrue ($plan.Skip -and $plan.Reason.Contains('git rm --cached')) "The update that would replace the edit beside the tracked .bkp was not skipped with the remedy: $($plan | ConvertTo-Json -Compress -Depth 2)"

        # Once Git stops tracking the .bkp, the untracked copy gets its .bkp again.
        $null = & $git @('rm', '--cached', '--quiet', 'dlss5-bot.cmd.bkp')
        $null = & $git @('commit', '--quiet', '-m', 'untrack')
        $gate = Get-PluriBotUpdaterGitGate -Local $stock -Trust $trust
        Assert-PluriBotTrue (-not $gate.BackupTracked -and $gate.Backup) "The gate did not ask for a .bkp beside the untracked copy once Git stopped tracking it: $($gate | ConvertTo-Json -Compress)"
    }

    Invoke-PluriBotCase 'Git checks find the copy, its engine backup, the game notes and the game folder that Git indexes under another letter case' {
        # A repository that tracks the game folder, the copy, its engine backup and the game notes in lowercase, after the user renamed the
        # folder and the files on disk to another letter case outside Git. Git on Windows does not notice such a rename, so its index and its
        # status output keep the lowercase spelling, while a launch names each path as the disk spells it.
        $root = Join-Path $script:ScratchRoot 'case-renamed'
        $null = New-Item -ItemType Directory -Force (Join-Path $root 'game')
        $git = { param([string[]]$Arguments) $text = (& git -C $root -c user.name=suite -c user.email=suite@example.invalid -c commit.gpgsign=false @Arguments 2>&1 | Out-String); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text.Trim() }
        $null = & $git @('init', '--quiet')
        $stockBytes = New-PluriBotDlssPackageBytes -MissionVersion 1
        $lower = @{ 'dlss5-bot.cmd' = $stockBytes; 'dlss5-bot.cmd.engine.bkp' = $stockBytes; 'dlss5-bot.md' = [Text.Encoding]::ASCII.GetBytes("notes`r`n"); 'other.txt' = [Text.Encoding]::ASCII.GetBytes("other`r`n") }
        foreach ($name in $lower.Keys) { [IO.File]::WriteAllBytes((Join-Path $root ('game\' + $name)), $lower[$name]) }
        $null = & $git @('add', '--', 'game')
        $null = & $git @('commit', '--quiet', '-m', 'game')
        $caseRename = { param([string]$From, [string]$To, [switch]$Directory) $step = $From + '.case-rename'; if ($Directory) { [IO.Directory]::Move($From, $step); [IO.Directory]::Move($step, $To) } else { [IO.File]::Move($From, $step); [IO.File]::Move($step, $To) } }
        & $caseRename (Join-Path $root 'game') (Join-Path $root 'Game') -Directory
        $folder = Join-Path $root 'Game'
        & $caseRename (Join-Path $folder 'dlss5-bot.cmd') (Join-Path $folder 'DLSS5-Bot.cmd')
        & $caseRename (Join-Path $folder 'dlss5-bot.cmd.engine.bkp') (Join-Path $folder 'DLSS5-Bot.cmd.engine.bkp')
        & $caseRename (Join-Path $folder 'dlss5-bot.md') (Join-Path $folder 'DLSS5-Bot.md')
        $indexed = @((& $git @('ls-files')) -split '\r?\n') -join '|'
        Assert-PluriBotEqual $indexed 'game/dlss5-bot.cmd|game/dlss5-bot.cmd.engine.bkp|game/dlss5-bot.md|game/other.txt' 'Git does not index the fixture under the lowercase spelling.'
        $copyPath = Join-Path $folder 'DLSS5-Bot.cmd'
        $notesPath = Join-Path $folder 'DLSS5-Bot.md'
        # The copy is modified, as arming or absorbing modifies a tracked copy, which the preflight lets through only for a trusted, tracked copy.
        $editedBytes = New-PluriBotDlssPackageBytes -MissionVersion 2
        [IO.File]::WriteAllBytes($copyPath, $editedBytes)
        $edited = Get-PluriBotBootstrapIdentity -Bytes $editedBytes -Strict
        $edited | Add-Member -NotePropertyName Path -NotePropertyValue $copyPath -Force
        $store = Join-Path $root 'localappdata'
        $null = New-PluriBotTestStore $store
        Write-PluriBotMachineTrustFixture -MachineDirectory (Join-Path $store 'Pluri-Bot') -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $trust = (New-PluriBotTrustFixture -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }).Trust

        # The gate reads the copy as tracked, so a tracked copy's guards apply: no .bkp, and only a trusted copy's lone modification passes.
        $gate = Get-PluriBotUpdaterGitGate -Local $edited -Trust $trust
        Assert-PluriBotTrue ($gate.Tracked -and -not $gate.Backup) "The gate did not read the copy that Git indexes in lowercase as tracked: $($gate | ConvertTo-Json -Compress)"
        $untrusted = (New-PluriBotTrustFixture).Trust
        $message = $null
        try { $null = Get-PluriBotUpdaterGitGate -Local $edited -Trust $untrusted }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue ($null -ne $message -and $message.StartsWith('Updater Git state blocks replacement: ', [StringComparison]::Ordinal)) "The gate let an untrusted, modified, tracked copy through: $message"

        # The .engine.bkp check finds the engine backup that Git tracks under another spelling, so a Take over a local engine leaves it alone.
        Assert-PluriBotTrue (Test-PluriBotGitTracksPath (Get-PluriBotEngineBackupPath $copyPath)) 'The .engine.bkp check missed the engine backup that Git indexes in lowercase.'

        Invoke-PluriBotWithLocalAppData -Path $store -Action {
            # The preflight lets the trusted, modified, tracked copy through, and still inspects the game folder that Git indexes in lowercase.
            $protection = Get-PluriBotGitProtection -GameDirectory $folder -UpdaterPath $copyPath -GameNotesPath $notesPath -BackupPath ($copyPath + '.bkp')
            Assert-PluriBotTrue ($protection.IsUpdaterTracked -and -not $protection.ShouldAbort) "The preflight refused the trusted, modified copy that Git tracks in lowercase: $($protection | ConvertTo-Json -Compress)"
            [IO.File]::WriteAllBytes((Join-Path $folder 'other.txt'), [Text.Encoding]::ASCII.GetBytes("changed`r`n"))
            $protection = Get-PluriBotGitProtection -GameDirectory $folder -UpdaterPath $copyPath -GameNotesPath $notesPath -BackupPath ($copyPath + '.bkp')
            Assert-PluriBotTrue ($protection.ShouldAbort -and (@($protection.BlockingEntries) -join '|') -ceq ' M game/other.txt') "The preflight did not block on the changed file in the game folder that Git indexes in lowercase: $($protection | ConvertTo-Json -Compress)"

            # The session-change list leaves out the copy and the game notes, the session's expected output, which Git names in lowercase,
            # and keeps the other change.
            [IO.File]::WriteAllBytes($notesPath, [Text.Encoding]::ASCII.GetBytes("notes written by the session`r`n"))
            $changes = Get-PluriBotSessionChanges -UpdaterPath $copyPath
            Assert-PluriBotTrue ($changes.state -ceq 'ok' -and (@($changes.entries) -join '|') -ceq ' M game/other.txt') "The session-change list kept the game notes or the copy that Git names in lowercase, or lost the other change: $($changes | ConvertTo-Json -Compress)"
        }
    }

    Invoke-PluriBotCase 'update an edited copy whose mission is the release''s reports the mission unchanged, and a pending update keeps its starting point' {
        # The copy's edit replaced another published mission, and the release brings the mission the copy already holds.
        $release = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 1 -Unmarked) -Strict
        $replaced = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion 2) -Strict).MissionSha256
        $stockBytes = New-PluriBotDlssPackageBytes -MissionVersion 1
        $stockSha256 = (Get-PluriBotBootstrapIdentity -Bytes $stockBytes -Strict).Sha256
        $trust = (New-PluriBotTrustFixture -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }).Trust
        $pendingRecord = New-PluriBotUpdateRecord -FromVersion $release.Version -FromMissionHash $replaced -FromSha256 $stockSha256
        $starts = [ordered]@{ 'no pending update' = @($null, $release.MissionSha256); 'a pending update' = @($pendingRecord, $replaced) }
        foreach ($name in $starts.Keys) {
            $state = [pscustomobject]@{ Empty = $false; Armed = $false; MissionEdited = $true; ReplacedMissionHash = $replaced; Update = $starts[$name][0]; Records = @() }
            $edited = Get-PluriBotBootstrapIdentity -Bytes (Set-PluriBotPackageSections -Bytes $stockBytes -Bodies ([ordered]@{ STATE = (ConvertTo-PluriBotStateBody $state) })) -Strict
            Assert-PluriBotTrue ($edited.State.MissionEdited -and $edited.MissionSha256 -ceq $release.MissionSha256 -and -not (Test-PluriBotEngineOnlyUpdate $edited $release $trust)) "The copy with $name is not an edited copy holding the release's mission."
            $updated = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $edited -Chosen $release -Trust $trust) -Strict
            Assert-PluriBotEqual $updated.State.Update.FromMissionHash $starts[$name][1] "The update of the copy with $name did not record the expected starting mission."
        }
    }

    Invoke-PluriBotCase 'what''s-changed box shows the engine notes of every version since the copy''s previous engine, oldest first, and only this version''s notes otherwise' {
        $saved = @{ Console = $script:PluriBotConsole; Notes = (Get-Variable -Name PluriBotReleaseNotesByVersion -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
        $current = [int]$script:CandidateVersion
        $path = Join-Path $script:ScratchRoot 'changes-box\Pluri-Bot.cmd'
        # The box reads only the engine headings and their notes here, so each version gets one known note, entered newest first so that
        # the order the box shows comes from the box.
        $headings = {
            param($Record)

            $state = [pscustomobject]@{ Empty = $false; Armed = $false; MissionEdited = $false; ReplacedMissionHash = $null; Update = $Record; Records = @() }
            $identity = Get-PluriBotBootstrapIdentity -Bytes (Set-PluriBotPackageSections -Bytes $script:CandidateBytes -Bodies ([ordered]@{ STATE = (ConvertTo-PluriBotStateBody $state) })) -Strict
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Write-PluriBotChangesBox -Identity $identity -Path $path
            $lines = @($script:PluriBotConsole.Output)
            $versions = [Collections.Generic.List[string]]::new()
            for ($index = 0; $index -lt $lines.Count; $index++) {
                if ($lines[$index] -cmatch '\A  Release notes for engine version ([0-9]+):\z') {
                    $version = $Matches[1]
                    Assert-PluriBotEqual $lines[$index + 1] ('    - note of engine version ' + $version) "The heading of engine version $version is not followed by its note."
                    $versions.Add($version)
                }
            }

            return [string]::Join(',', $versions)
        }
        try {
            $table = [ordered]@{}
            # An ordered dictionary reads an integer index as a position, so the entries are added by key.
            foreach ($version in ($current + 1)..1) { $table.Add($version, @('note of engine version ' + $version)) }
            $script:PluriBotReleaseNotesByVersion = $table
            $mission = $script:CandidateIdentity.MissionSha256
            $fromFirst = New-PluriBotUpdateRecord -FromVersion 1 -FromMissionHash $mission -FromSha256 ('d' * 64)
            Assert-PluriBotEqual (& $headings $fromFirst) ([string]::Join(',', 2..$current)) 'An update from engine version 1 did not show the notes of each later version through this one, oldest first.'
            # A copy whose previous engine was a local one changes its engine at the same version, which the record of the engine backup shows.
            $sameVersion = New-PluriBotUpdateRecord -FromVersion $current -FromMissionHash $mission -FromSha256 ('d' * 64)
            $sameVersion.EngineBackupSha256 = 'e' * 64
            Assert-PluriBotEqual (& $headings $sameVersion) ([string]$current) 'An engine change at the same version did not show only this version''s notes.'
            $fromLater = New-PluriBotUpdateRecord -FromVersion ($current + 1) -FromMissionHash $mission -FromSha256 ('d' * 64)
            Assert-PluriBotEqual (& $headings $fromLater) ([string]$current) 'An update from a later engine version did not show only this version''s notes.'
            Assert-PluriBotEqual (& $headings $null) ([string]$current) 'A new package did not show only this version''s notes.'
        }
        finally { $script:PluriBotConsole = $saved.Console; $script:PluriBotReleaseNotesByVersion = $saved.Notes }
    }

    Invoke-PluriBotCase 'engine release notes hold this version and every published engine version from 2, and no version above this one' {
        # An update can start from engine version 1 at the earliest, so the notes of version 1 are never shown.
        $current = [int]$script:CandidateVersion
        $table = Get-Variable -Name PluriBotReleaseNotesByVersion -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        Assert-PluriBotTrue ($table -is [Collections.Specialized.OrderedDictionary]) 'The engine holds no release notes by engine version.'
        $versions = @($table.Keys | ForEach-Object { [int]$_ })
        Assert-PluriBotTrue ($versions -contains $current) "The engine release notes hold no entry for engine version $current."
        Assert-PluriBotTrue (@($versions | Where-Object { $_ -gt $current }).Count -eq 0) "The engine release notes hold an entry above engine version ${current}: $($versions -join ', ')."
        $records = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..\records\releases') -Filter 'v*.json' -File)
        Assert-PluriBotTrue ($records.Count -gt 0) 'No release record was found.'
        foreach ($file in $records) {
            $record = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
            $outcomes = $record.PSObject.Properties['outcomes']
            $published = $null -ne $outcomes -and $null -ne $outcomes.Value -and $null -ne $outcomes.Value.PSObject.Properties['publication'] -and $outcomes.Value.publication -ceq 'pass'
            if ($published -and [int]$record.engine_version -ge 2) { Assert-PluriBotTrue ($versions -contains [int]$record.engine_version) "The engine release notes hold no entry for published engine version $($record.engine_version)." }
        }
    }

    Invoke-PluriBotCase 'a launch whose copy no longer carries the running engine refuses and says to launch again' {
        $saved = @{ Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue); FileName = $script:PluriBotSelfFileName }
        try {
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $script:PluriBotSelfFileName = 'Pluri-Bot.cmd'
            Assert-PluriBotExecutingCopyCurrent -Identity $script:CandidateIdentity
            # Another launch's update replaced the copy with one on a newer engine after the wrapper extracted this launch's payload.
            $replaced = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotVersionBytes -Version ($script:CandidateVersion + 1))
            $message = $null
            try { Assert-PluriBotExecutingCopyCurrent -Identity $replaced }
            catch { $message = $_.Exception.Message }
            Assert-PluriBotTrue ($null -ne $message -and $message.Contains('Pluri-Bot.cmd changed while this launch was starting') -and $message.Contains('Launch it again.')) "The refusal does not name the remedy: $message"
        }
        finally {
            $script:PluriBotExecutingEngineSha256 = $saved.Engine
            $script:PluriBotSelfFileName = $saved.FileName
        }
    }

    Invoke-PluriBotCase 'suite wrapper exits nonzero when its output file cannot be opened, and otherwise passes on the suite''s exit code' {
        # The off-screen runner reports only the wrapper's exit code, so a suite that never ran must not exit 0.
        $folder = Join-Path $script:ScratchRoot 'suite-wrapper'
        $null = New-Item -ItemType Directory -Force $folder
        $stub = Join-Path $folder 'Stub-Suite.ps1'
        $started = Join-Path $folder 'started.txt'
        [IO.File]::WriteAllText($stub, "param([string]`$UpdaterPath)`r`n[IO.File]::WriteAllText((Join-Path `$PSScriptRoot 'started.txt'), '')`r`n""stub ran with `$UpdaterPath""`r`nexit 3`r`n")
        $wrapper = Join-Path $PSScriptRoot '..\tools\Invoke-SuiteToFile.ps1'
        $missing = Join-Path $folder 'missing\output.txt'
        $null = & pwsh -NoProfile -File $wrapper -UpdaterPath 'base.cmd' -OutputPath $missing -Suite $stub 2>&1
        Assert-PluriBotEqual $LASTEXITCODE 1 "The wrapper did not exit with its own code although it could not open $missing."
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'The wrapper started the suite although it could not open the output file.'
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $missing)) 'The wrapper wrote an output file into a folder that does not exist.'
        $output = Join-Path $folder 'output.txt'
        $null = & pwsh -NoProfile -File $wrapper -UpdaterPath 'base.cmd' -OutputPath $output -Suite $stub 2>&1
        Assert-PluriBotEqual $LASTEXITCODE 3 'The wrapper did not pass on the suite''s exit code.'
        Assert-PluriBotTrue (Test-Path -LiteralPath $started) 'The stub suite left no sign that it started.'
        Assert-PluriBotTrue ((Get-Content -LiteralPath $output -Raw).Contains('stub ran with base.cmd')) 'The wrapper did not write the suite''s output to its output file.'
        # A stub that takes no limits ran above, so the wrapper adds them only when its caller names them.
        [IO.File]::WriteAllText($stub, "param([string]`$UpdaterPath, [int]`$Workers, [int]`$Minutes)`r`n""workers `$Workers minutes `$Minutes""`r`n")
        $null = & pwsh -NoProfile -File $wrapper -UpdaterPath 'base.cmd' -OutputPath $output -Suite $stub -Workers 4 -Minutes 120 2>&1
        Assert-PluriBotTrue ((Get-Content -LiteralPath $output -Raw).Contains('workers 4 minutes 120')) 'The wrapper did not pass the number of workers and the time limit on.'
    }

    Invoke-PluriBotCase 'suite runner adds up its parts, keeps every failure, fails a part that ends without a verdict or runs too long, and names a filtered run partial and a skipped case' {
        # Stub suites stand in for the two real ones beside a copy of the runner and the harness, and end as each round tells them to.
        $folder = Join-Path $script:ScratchRoot 'suite-runner'
        New-Item -ItemType Directory -Force $folder | Out-Null
        foreach ($file in @('Test-PluriBotSuite.ps1', 'PluriBotHarness.ps1')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $folder }
        # A suite of one case on the real harness. Eight workers give the base two parts, so the second part has no case to run.
        $oneCase = '. (Join-Path $PSScriptRoot "PluriBotHarness.ps1") -UpdaterPath $UpdaterPath -Part $Part; try { Invoke-PluriBotCase "one" { } } finally { Remove-PluriBotSuiteScratch }; exit (Complete-PluriBotSuite)'
        # Two cases on the real harness, of which the filter of the last round selects one.
        $twoCases = $oneCase.Replace('Invoke-PluriBotCase "one" { }', 'Invoke-PluriBotCase "engine" { }; Invoke-PluriBotCase "other" { }')
        $skippedCase = $oneCase.Replace('Invoke-PluriBotCase "one" { }', 'Invoke-PluriBotCase "one" { Skip-PluriBotCase "no display" }')
        $skippedAndFailing = $skippedCase.Replace('"no display" }', '"no display" }; Invoke-PluriBotCase "two" { throw "broken" }')
        $rounds = @(
            [pscustomobject]@{ Name = 'passing'; Base = 'Write-Host "ALL TESTS PASSED (2)"; exit 0'; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 0; Expected = @('ALL TESTS PASSED (5)') }
            [pscustomobject]@{ Name = 'failing'; Base = 'Write-Host "FAIL one: first line"; Write-Host "second line"; Write-Host "1 FAILED, 2 PASSED"; exit 1'; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL one: first line', 'second line', '1 FAILED, 5 PASSED') }
            [pscustomobject]@{ Name = 'silent'; Base = 'exit 0'; Engine = 'Write-Host "FAIL two: reason"; Write-Host "1 FAILED, 0 PASSED"; exit 1'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL Test-PluriBotBase.ps1 1/1: it ended without a verdict (exit 0). Its last line: ', 'FAIL two: reason', '2 FAILED, 0 PASSED') }
            [pscustomobject]@{ Name = 'overdue'; Base = 'Start-Sleep -Seconds 120'; Engine = 'Start-Sleep -Seconds 120'; Workers = 2; Minutes = 0; Filter = ''; ExitCode = 1; Expected = @('FAIL Test-PluriBotBase.ps1 1/1: it still ran after 0 minutes and was stopped. Its last line: ', 'FAIL Test-PluriBotEngine.ps1 1/1: it still ran after 0 minutes and was stopped. Its last line: ', '2 FAILED, 0 PASSED') }
            [pscustomobject]@{ Name = 'empty part'; Base = $oneCase; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 8; Minutes = 5; Filter = ''; ExitCode = 0; Expected = @('ALL TESTS PASSED (19)') }
            [pscustomobject]@{ Name = 'unselected'; Base = 'Write-Host "NO CASES RAN: the run selected nothing."; exit 1'; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL Test-PluriBotBase.ps1 1/1: it ended without a verdict (exit 1). Its last line: NO CASES RAN: the run selected nothing.', '1 FAILED, 3 PASSED') }
            [pscustomobject]@{ Name = 'skipping'; Base = $skippedCase; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 0; Expected = @('PASSED WITH SKIPPED CASES (3 passed, 1 skipped): one: no display') }
            [pscustomobject]@{ Name = 'skipping beside a failure'; Base = $skippedCase; Engine = 'Write-Host "FAIL two: reason"; Write-Host "1 FAILED, 0 PASSED"; exit 1'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL two: reason', '1 FAILED, 0 PASSED, 1 SKIPPED: one: no display') }
            [pscustomobject]@{ Name = 'skipping and failing in one part'; Base = $skippedAndFailing; Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL two: broken', '1 FAILED, 3 PASSED, 1 SKIPPED: one: no display') }
            [pscustomobject]@{ Name = 'skipping without a verdict'; Base = $skippedCase.Replace('exit (Complete-PluriBotSuite)', 'Write-Host "stopped"; exit 3'); Engine = 'Write-Host "ALL TESTS PASSED (3)"; exit 0'; Workers = 2; Minutes = 5; Filter = ''; ExitCode = 1; Expected = @('FAIL Test-PluriBotBase.ps1 1/1: it ended without a verdict (exit 3). Its last line: stopped', '1 FAILED, 3 PASSED, 1 SKIPPED: one: no display') }
            [pscustomobject]@{ Name = 'filtered to a skipped case'; Base = $skippedCase; Engine = 'Write-Host "NO CASES RAN: the run selected nothing."; exit 1'; Workers = 2; Minutes = 5; Filter = 'one'; ExitCode = 0; Expected = @('PARTIAL RUN PASSED WITH SKIPPED CASES (0 passed, 1 skipped): one: no display') }
            [pscustomobject]@{ Name = 'filtered'; Base = 'Write-Host "NO CASES RAN: the run selected nothing."; exit 1'; Engine = $twoCases; Workers = 2; Minutes = 5; Filter = 'engine'; ExitCode = 0; Expected = @('PARTIAL RUN PASSED (1): a filter selected the cases, so this run does not show that the whole suite passes.') }
        )
        # A suite reads the filters from its environment, where a filtered run of this suite has set them too.
        $run = {
            param([string]$File, [string]$Filter, [object[]]$Arguments)
            $saved = @($env:PLURI_BOT_TEST_FILE_FILTER, $env:PLURI_BOT_TEST_CASE_FILTER)
            try {
                $env:PLURI_BOT_TEST_FILE_FILTER = $null
                $env:PLURI_BOT_TEST_CASE_FILTER = $Filter
                $lines = @(& pwsh -NoProfile -File (Join-Path $folder $File) -UpdaterPath $UpdaterPath @Arguments 2>&1 | ForEach-Object { "$_" })

                return $lines, $LASTEXITCODE
            }
            finally { $env:PLURI_BOT_TEST_FILE_FILTER, $env:PLURI_BOT_TEST_CASE_FILTER = $saved }
        }
        foreach ($round in $rounds) {
            foreach ($suite in @('Base', 'Engine')) { [IO.File]::WriteAllText((Join-Path $folder "Test-PluriBot$suite.ps1"), "param([string]`$UpdaterPath, [string]`$Part)`r`n$($round.$suite)`r`n") }
            $lines, $code = & $run 'Test-PluriBotSuite.ps1' $round.Filter @('-Workers', $round.Workers, '-Minutes', $round.Minutes)
            Assert-PluriBotTrue ($code -eq $round.ExitCode) "The $($round.Name) round ended with exit code ${code}: $($lines -join ' | ')"
            Assert-PluriBotEqual (($lines | Select-Object -Last $round.Expected.Count) -join '|') ($round.Expected -join '|') "The $($round.Name) round did not end with its failures and its verdict."
        }
        # A project that uses only the harness has no runner to name a filtered run partial, so the harness names it. The last round's suite is still in place.
        $lines, $code = & $run 'Test-PluriBotEngine.ps1' $round.Filter @('-Part', '1/1')
        Assert-PluriBotEqual $code 0 "The filtered suite without the runner failed: $($lines -join ' | ')"
        Assert-PluriBotEqual @($lines)[-1] $round.Expected[-1] 'The harness did not name a filtered run partial.'
    }

    Invoke-PluriBotCase 'privacy sweep called by another script reads every item, finds the terms in them and ends with its own exit code' {
        $root = Join-Path $script:ScratchRoot 'sweep-from-script'
        $null = New-Item -ItemType Directory -Force $root
        $terms = Join-Path $script:ScratchRoot 'sweep-from-script-terms.txt'
        [IO.File]::WriteAllText($terms, "zzfixturetermzz`r`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText((Join-Path $root 'notes.txt'), "zzfixturetermzz`r`n", [Text.UTF8Encoding]::new($false))
        $null = & git -C $root init -q
        $null = & git -C $root add -A
        # Committed without running hooks, as the release tool fixtures are.
        $tree = (& git -C $root write-tree | Out-String).Trim()
        $commit = (& git -C $root -c user.name=fixture -c user.email=fixture@example.invalid commit-tree $tree -m 'zzfixturetermzz' | Out-String).Trim()
        $null = & git -C $root update-ref HEAD $commit
        $clean = (& git -C $root -c user.name=fixture -c user.email=fixture@example.invalid commit-tree $tree -p $commit -m 'fixture' | Out-String).Trim()
        $caller = Join-Path $script:ScratchRoot 'sweep-caller.ps1'
        [IO.File]::WriteAllText($caller, "param([string]`$Sweep, [string]`$Terms, [string]`$Root, [string]`$Revision = '', [string]`$Range = '')`r`n& `$Sweep -TermsPath `$Terms -Root `$Root -Revision `$Revision -Range `$Range`r`nexit `$LASTEXITCODE`r`n", [Text.UTF8Encoding]::new($false))
        $short = $commit.Substring(0, 12)
        $rows = @(
            [pscustomobject]@{ Name = 'a range'; Arguments = @('-Range', $commit); Hits = @("HIT $short message (term 1, 1)", "HIT $short notes.txt (term 1, 1)"); ExitCode = 1 }
            [pscustomobject]@{ Name = 'a revision'; Arguments = @('-Revision', $commit); Hits = @('HIT notes.txt (term 1, 1)'); ExitCode = 1 }
            [pscustomobject]@{ Name = 'the working tree'; Arguments = @(); Hits = @('HIT notes.txt (term 1, 1)'); ExitCode = 1 }
            # Git cannot read this range as the one commit that the publication notice asks for, and that failure must not become the exit code.
            [pscustomobject]@{ Name = 'a range without hits whose notice fails'; Arguments = @('-Range', ($clean + '^!')); Hits = @(); ExitCode = 0 }
        )
        foreach ($row in $rows) {
            $arguments = $row.Arguments
            $output = @(& pwsh -NoProfile -File $caller -Sweep (Join-Path $PSScriptRoot '..\tools\Invoke-PrivacySweep.ps1') -Terms $terms -Root $root @arguments 2>&1 | ForEach-Object { [string]$_ })
            $code = $LASTEXITCODE
            Assert-PluriBotTrue ($code -eq $row.ExitCode -and ($output -join "`n").Contains(": $($row.Hits.Count) hits, 0 exempt") -and (@($output | Where-Object { $_.StartsWith('HIT ', [StringComparison]::Ordinal) }) -join '|') -ceq ($row.Hits -join '|')) "The sweep of $($row.Name), called by another script, did not end with its hits and its exit code (exit ${code}): $($output -join ' | ')"
        }
    }

    Invoke-PluriBotCase 'privacy sweep reports an engine version that the swept commit declares without a recorded publication, and passes on its exit code' {
        $root = Join-Path $script:ScratchRoot 'sweep-engine-notice'
        $null = New-Item -ItemType Directory -Force (Join-Path $root 'engine'), (Join-Path $root 'records\releases')
        $terms = Join-Path $script:ScratchRoot 'sweep-engine-notice-terms.txt'
        [IO.File]::WriteAllText($terms, "zzfixturetermzz`r`n", [Text.UTF8Encoding]::new($false))
        $null = & git -C $root init -q
        # Each state is committed without running hooks, as the release tool fixtures are, and the commit is returned.
        $commit = {
            # The wrapper stays untyped, because a [string] parameter would turn the null that removes it into an empty file.
            param($Wrapper, [hashtable]$Records)

            $wrapperPath = Join-Path $root 'engine\wrapper.cmd'
            if ($null -eq $Wrapper) { Remove-Item -LiteralPath $wrapperPath -Force -ErrorAction SilentlyContinue }
            else { [IO.File]::WriteAllText($wrapperPath, $Wrapper, [Text.UTF8Encoding]::new($false)) }
            Get-ChildItem -LiteralPath (Join-Path $root 'records\releases') -File | Remove-Item -Force
            foreach ($name in $Records.Keys) { [IO.File]::WriteAllText((Join-Path $root ('records\releases\' + $name)), $Records[$name], [Text.UTF8Encoding]::new($false)) }
            $null = & git -C $root add -A
            $tree = (& git -C $root write-tree | Out-String).Trim()
            $parent = @(& git -C $root rev-parse -q --verify HEAD 2>$null)
            $arguments = @('commit-tree', $tree, '-m', 'fixture') + $(if ($parent.Count -gt 0) { @('-p', $parent[0]) } else { @() })
            $sha = (& git -C $root -c user.name=fixture -c user.email=fixture@example.invalid @arguments | Out-String).Trim()
            $null = & git -C $root update-ref HEAD $sha

            return $sha
        }
        $sweep = {
            param([string[]]$Arguments)

            $output = @(& pwsh -NoProfile -File (Join-Path $PSScriptRoot '..\tools\Invoke-PrivacySweep.ps1') -TermsPath $terms -Root $root @Arguments 2>&1 | ForEach-Object { [string]$_ })

            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = ($output -join "`n") }
        }
        $wrapper = { param([int]$Version) "@echo off`r`nrem PLURI_BOT_ENGINE_VERSION=$Version`r`n" }
        $record = { param([int]$Version, [string]$Outcomes) "{`"schema`":1,`"tag`":`"v$Version`",`"engine_version`":$Version,`"outcomes`":$Outcomes}`r`n" }
        $notice = 'publication of engine version'
        $published = & $commit (& $wrapper 2) @{ 'v1.json' = (& $record 1 '{"publication":"pass","readback":"pass"}'); 'v2.json' = (& $record 2 '{"publication":"pass","readback":"pass"}') }
        $unpublished = & $commit (& $wrapper 3) @{ 'v1.json' = (& $record 1 '{"publication":"pass"}'); 'v2.json' = (& $record 2 '{"publication":"pass"}') }
        $withoutKey = & $commit (& $wrapper 3) @{ 'v2.json' = (& $record 2 '{"publication":"pass"}'); 'v3.json' = (& $record 3 '{"review":"pass"}') }
        # Each state the notice cannot read gets the could-not-check notice with its own reason.
        $unreadable = [ordered]@{
            'a wrapper without a declaration' = @((& $commit "@echo off`r`n" @{ 'v2.json' = (& $record 2 '{"publication":"pass"}') }), 'declares no engine version')
            'a record that is not JSON' = @((& $commit (& $wrapper 3) @{ 'v2.json' = "{`"schema`":1,`r`n" }), 'Conversion from JSON failed')
            'a published record without an engine version' = @((& $commit (& $wrapper 3) @{ 'v2.json' = "{`"schema`":1,`"tag`":`"v2`",`"outcomes`":{`"publication`":`"pass`"}}`r`n" }), 'names no engine version')
        }
        $noDeclaration = & $commit $null @{ 'v2.json' = (& $record 2 '{"publication":"pass"}') }
        $result = & $sweep @('-Revision', $published)
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and -not $result.Text.Contains($notice) -and -not $result.Text.Contains('could not check')) "A published engine version was reported: $($result.Text)"
        $result = & $sweep @('-Revision', $unpublished)
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains($notice + ' 3')) "An engine version above every published one was not reported, or changed the exit code: $($result.Text)"
        $result = & $sweep @('-Revision', $withoutKey)
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains($notice + ' 3')) "An engine version whose record holds no publication outcome was not reported: $($result.Text)"
        # A range reads its end, and so does a push of no new commits, whose range is empty.
        $result = & $sweep @('-Range', ($published + '..' + $withoutKey))
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains($notice + ' 3')) "A range did not read the commit at its end: $($result.Text)"
        # The range is empty, because its end is an ancestor of its start, and its start and HEAD declare no engine version, so only a
        # read of its end prints the notice.
        $result = & $sweep @('-Range', ($noDeclaration + '..' + $unpublished))
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains('swept 0 items') -and $result.Text.Contains($notice + ' 3, which ' + $unpublished + ' declares') -and -not $result.Text.Contains('could not check')) "An empty range did not read the commit its end names: $($result.Text)"
        foreach ($state in $unreadable.Keys) {
            $result = & $sweep @('-Revision', $unreadable[$state][0])
            Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains('could not check') -and $result.Text.Contains($unreadable[$state][1]) -and -not $result.Text.Contains($notice)) "A commit with $state was not reported as unchecked for its own reason, or changed the exit code: $($result.Text)"
        }
        # Without -Revision or -Range, the sweep reads HEAD, which declares no engine version.
        $result = & $sweep @()
        Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains('could not check') -and -not $result.Text.Contains($notice)) "A commit without an engine declaration was not reported as unchecked: $($result.Text)"
        Assert-PluriBotEqual (& git -C $root rev-parse HEAD | Out-String).Trim() $noDeclaration 'The fixture HEAD is not the commit without an engine declaration.'
    }

    Invoke-PluriBotCase 'build release refuses a release candidate its tree does not hold, before writing anything' {
        # A throwaway repository holding the build script, an engine folder, a case file and a release record; every refusal comes before the
        # engine is joined.
        $tree = Join-Path $script:ScratchRoot 'release-candidate-tree'
        $null = New-Item -ItemType Directory -Force (Join-Path $tree 'tools'), (Join-Path $tree 'engine'), (Join-Path $tree 'tests'), (Join-Path $tree 'records\releases')
        [IO.File]::WriteAllText((Join-Path $tree 'tests\cases.txt'), "one`r`n")
        [IO.File]::WriteAllText((Join-Path $tree 'records\releases\v1.json'), "{}`r`n")
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\tools\Build-Release.ps1') -Destination (Join-Path $tree 'tools')
        [IO.File]::WriteAllText((Join-Path $tree '.gitignore'), "*.ignored`r`n")
        [IO.File]::WriteAllText((Join-Path $tree 'engine\source.txt'), "one`r`n")
        $git = { param([string[]]$Arguments) $text = (& git -C $tree -c user.name=suite -c user.email=suite@example.invalid -c commit.gpgsign=false @Arguments 2>&1 | Out-String); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text.Trim() }
        $null = & $git @('init', '--quiet')
        $null = & $git @('add', '-A')
        $null = & $git @('commit', '--quiet', '-m', 'first')
        $first = & $git @('rev-parse', 'HEAD')
        [IO.File]::WriteAllText((Join-Path $tree 'engine\source.txt'), "two`r`n")
        $null = & $git @('commit', '--quiet', '-am', 'second')
        $output = Join-Path $script:ScratchRoot 'release-candidate-output'
        $build = {
            param([string]$Candidate)
            $text = (& pwsh -NoProfile -File (Join-Path $tree 'tools\Build-Release.ps1') -OutputDirectory $output -ReleaseCandidate $Candidate 2>&1 | Out-String)
            $exitCode = $LASTEXITCODE
            # The error view wraps a message at the console width, at a point that moves with the scratch path's length, so the lines are
            # joined back, without the view's gutter, before the reason is looked for.
            $flat = (($text -split "`n" | ForEach-Object { $_.Trim().TrimStart('|').Trim() }) -join ' ')

            return [pscustomobject]@{ ExitCode = $exitCode; Text = $flat }
        }
        $cases = [ordered]@{
            'a candidate that names no commit' = @({ }, 'no-such-commit', 'does not name a commit')
            'a candidate other than HEAD' = @({ }, $first, 'the sources are clean.')
            'a changed engine file' = @({ [IO.File]::WriteAllText((Join-Path $tree 'engine\source.txt'), "changed`r`n") }, 'HEAD', 'the sources are dirty')
            'a missing case file' = @({ & $git @('checkout', '--quiet', '--', 'engine'); Remove-Item -LiteralPath (Join-Path $tree 'tests\cases.txt') }, 'HEAD', 'the sources are dirty')
            'a missing release record' = @({ & $git @('checkout', '--quiet', '--', 'tests'); Remove-Item -LiteralPath (Join-Path $tree 'records\releases\v1.json') }, 'HEAD', 'the sources are dirty')
            'an ignored file in the engine folder' = @({ & $git @('checkout', '--quiet', '--', 'records'); [IO.File]::WriteAllText((Join-Path $tree 'engine\scratch.ignored'), "x`r`n") }, 'HEAD', 'the sources are dirty')
        }
        foreach ($name in $cases.Keys) {
            $null = & $cases[$name][0]
            $result = & $build $cases[$name][1]
            Assert-PluriBotTrue ($result.ExitCode -ne 0 -and $result.Text.Contains($cases[$name][2])) "The build did not refuse $name for its reason: $($result.Text)"
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath $output)) "The build refused $name but wrote its output folder."
        }
    }

    Invoke-PluriBotCase 'tools resolve a relative path against the folder of the PowerShell session' {
        # Each tool runs inside this process, whose own folder stays where it was while the session's folder moves.
        $folder = Join-Path $script:ScratchRoot 'relative-paths'
        $tools = Join-Path $PSScriptRoot '..\tools'
        $null = New-Item -ItemType Directory -Force (Join-Path $folder 'mission')
        Copy-Item -Path (Join-Path $PSScriptRoot 'fixtures\dlss5-mission\*') -Destination (Join-Path $folder 'mission')
        foreach ($part in @('wrapper.cmd', 'payload.ps1')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot "..\engine\$part") -Destination $folder }
        Push-Location -LiteralPath $folder
        try {
            Assert-PluriBotTrue ([Environment]::CurrentDirectory -cne $folder) 'The case does not tell the two folders apart.'
            $null = & (Join-Path $tools 'Join-Engine.ps1') -Wrapper 'wrapper.cmd' -Payload 'payload.ps1' -Output 'engine.cmd'
            $null = & (Join-Path $tools 'Invoke-EngineAssembly.ps1') -Engine 'engine.cmd' -Mission 'mission' -Kind local -Output 'package.cmd'
            $definitions = & (Join-Path $tools 'Get-PayloadDefinitions.ps1') -Path 'package.cmd'
            $null = & (Join-Path $tools 'Compare-EngineAssembly.ps1') -Engine 'engine.cmd' -Mission 'mission' -WorkDirectory 'compared'
        }
        finally { Pop-Location }
        foreach ($name in @('engine.cmd', 'package.cmd', 'compared')) { Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $folder $name)) "A tool did not write $name into the session's folder." }
        Assert-PluriBotTrue ("$definitions".Contains('function Get-PluriBotBootstrapIdentity')) 'The payload definitions were not read from the session''s folder.'
    }

    Invoke-PluriBotCase 'release draft step creates a draft only when the listing shows none, completes an incomplete draft and stops over an unknown or conflicting release' {
        # Each run is the release workflow's draft step, first or rerun, with the stub answering the release listing in the state the row names.
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-draft-step'
        $tag = 'v7'
        $other = Join-Path $fixture.Root 'other.cmd'
        [IO.File]::WriteAllBytes($other, [Text.Encoding]::ASCII.GetBytes("another build`r`n"))
        $names = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
        $listing = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'
        $listed = { param([object[]]$Releases) @{ match = $listing; stdout = (New-PluriBotReleaseListingAnswer -Releases $Releases) } }
        $built = @{}
        foreach ($name in $names) { $built[$name] = Join-Path $fixture.Build $name }
        $succeed = @(@{ match = '^release (create|upload) ' }, @{ match = '^release download '; files = $built })
        $run = { param([object[]]$Rules) Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'New-EngineDraft.ps1' -Arguments @('-Tag', $tag, '-BuildDirectory', $fixture.Build) -Rules $Rules }
        $writes = { param($Result) @($Result.Calls | Where-Object { $_ -match '^release (create|upload) ' }) }
        # A listing that cannot be read is no evidence that the tag has no release, so the step creates nothing.
        $unknown = & $run (@(@{ match = $listing; exit = 1 }) + $succeed)
        Assert-PluriBotTrue ($unknown.ExitCode -ne 0 -and $unknown.Text.Contains("so whether $tag already has a draft is unknown; nothing was created")) "The draft step did not stop over an unreadable listing: $($unknown.Text)"
        Assert-PluriBotEqual ((& $writes $unknown) -join ' | ') '' 'The draft step wrote to GitHub after an unreadable listing.'
        # No release with the tag: the first run creates the draft with the four files.
        $first = & $run (@(& $listed @([pscustomobject]@{ tag = 'v6'; draft = $false; assets = $names })) + $succeed)
        $created = @(& $writes $first)
        Assert-PluriBotTrue ($first.ExitCode -eq 0 -and $first.Text.Contains("created the draft $tag")) "The draft step did not create the draft: $($first.Text)"
        Assert-PluriBotTrue ($created.Count -eq 1 -and $created[0].StartsWith("release create $tag ", [StringComparison]::Ordinal) -and $created[0].Contains(' --draft --verify-tag ')) "The draft step did not create one draft: $($created -join ' | ')"
        foreach ($name in $names) { Assert-PluriBotTrue ($created[0].Contains('\' + $name + ' ')) "The created draft does not hold $($name): $($created[0])" }
        # A draft that holds the four built files is kept as it is.
        $kept = & $run (@(& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names })) + $succeed)
        Assert-PluriBotTrue ($kept.ExitCode -eq 0 -and $kept.Text.Contains("the draft $tag holds this build")) "The rerun did not keep the complete draft: $($kept.Text)"
        Assert-PluriBotEqual ((& $writes $kept) -join ' | ') '' 'The rerun wrote to a complete draft.'
        # A draft whose last upload failed gets that file, and only that file, before the comparison.
        $completed = & $run (@(& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names[0..2] })) + $succeed)
        $uploads = @(& $writes $completed)
        Assert-PluriBotTrue ($completed.ExitCode -eq 0 -and $completed.Text.Contains("uploaded Pluri-Bot.cmd.sha256 to the draft $tag") -and $completed.Text.Contains("the draft $tag holds this build")) "The rerun did not complete the draft: $($completed.Text)"
        Assert-PluriBotTrue ($uploads.Count -eq 1 -and $uploads[0].StartsWith("release upload $tag ", [StringComparison]::Ordinal) -and $uploads[0].Contains('Pluri-Bot.cmd.sha256 --repo ') -and -not $uploads[0].Contains('--clobber')) "The rerun did not upload the missing checksum alone: $($uploads -join ' | ')"
        # GitHub lists an upload that it cut off in the state starter, and the rerun replaces that file alone.
        $starter = & $run (@((& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = @($names[0..2]) + [ordered]@{ id = 77; name = $names[3]; state = 'starter' } })), @{ match = '^api --method DELETE ' }) + $succeed)
        $repaired = @($starter.Calls | Where-Object { $_ -cmatch '^(api --method DELETE|release upload) ' })
        Assert-PluriBotTrue ($starter.ExitCode -eq 0 -and $repaired.Count -eq 2 -and $repaired[0] -ceq 'api --method DELETE repos/astenlund/Pluri-Bot/releases/assets/77' -and $repaired[1].Contains('Pluri-Bot.cmd.sha256 --repo ')) "The rerun did not replace the unfinished upload alone: $($starter.Calls -join ' | ') $($starter.Text)"
        # A draft holding another base stops with the advice to remove it.
        $foreignFiles = @{}
        foreach ($name in $names) { $foreignFiles[$name] = $built[$name] }
        $foreignFiles['Pluri-Bot.cmd'] = $other
        $foreign = & $run @((& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names })), @{ match = '^release download '; files = $foreignFiles })
        Assert-PluriBotTrue ($foreign.ExitCode -ne 0 -and $foreign.Text.Contains("The draft $tag holds another Pluri-Bot.cmd than this build; remove the draft")) "The rerun did not stop over another base: $($foreign.Text)"
        # The listing names every file as complete, but the files cannot be downloaded.
        $cut = & $run @((& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names })), @{ match = '^release download '; exit = 1 })
        Assert-PluriBotTrue ($cut.ExitCode -ne 0 -and $cut.Text.Contains('an upload may have been cut off: remove the draft') -and @(& $writes $cut).Count -eq 0) "The rerun did not say how to go on from a draft whose files cannot be read: $($cut.Text)"
        # Two releases with the tag, or a published one, stop before anything is read or written.
        $twice = & $run (@(& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names }, [pscustomobject]@{ tag = $tag; draft = $true; assets = @() })) + $succeed)
        Assert-PluriBotTrue ($twice.ExitCode -ne 0 -and $twice.Text.Contains("2 releases carry the tag $tag")) "The rerun did not stop over two drafts: $($twice.Text)"
        $published = & $run (@(& $listed @([pscustomobject]@{ tag = $tag; draft = $false; assets = $names })) + $succeed)
        Assert-PluriBotTrue ($published.ExitCode -ne 0 -and $published.Text.Contains("Release $tag is already published.")) "The rerun did not stop over a published release: $($published.Text)"
        foreach ($result in @($twice, $published)) { Assert-PluriBotEqual (@($result.Calls | Where-Object { $_.StartsWith('release ', [StringComparison]::Ordinal) }) -join ' | ') '' 'The draft step touched a release it stopped over.' }
    }

    Invoke-PluriBotCase 'release checks pass the recorded build and refuse each mismatch with the record, the build, the files or the published versions for its own reason' {
        # Each run is the release workflow's check step, or with -Assets Publish-EngineRelease.ps1's check of a draft's files, over the record,
        # build and listing the row names.
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-checks'
        $tag = 'v7'
        $other = 'a' * 64
        $recordPath = Join-Path $fixture.Root 'record.json'
        $listing = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'
        $listed = { param([object[]]$Releases) @{ match = $listing; stdout = (New-PluriBotReleaseListingAnswer -Releases $Releases) } }
        $published = { param([string]$Tag, [bool]$Draft) [pscustomobject]@{ tag = $Tag; draft = $Draft; assets = @('engine.cmd', 'Pluri-Bot.cmd') } }
        $check = {
            param([hashtable]$Record = @{}, [hashtable]$Build = @{}, [string]$BuildDirectory = $fixture.Build, [string[]]$Extra = @('-Offline'), [object[]]$Rules = @())
            [IO.File]::WriteAllText($recordPath, (New-PluriBotReleaseRecordText -Fixture $fixture -Tag $tag -Change $Record), [Text.UTF8Encoding]::new($false))
            Write-PluriBotReleaseBuildRecord -Fixture $fixture -Tag $tag -Change $Build
            Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Test-EngineRelease.ps1' -Arguments (@('-Tag', $tag, '-BuildDirectory', $BuildDirectory, '-RecordPath', $recordPath) + $Extra) -Rules $Rules
        }
        $passes = { param($Result, [string]$Row) Assert-PluriBotTrue ($Result.ExitCode -eq 0 -and $Result.Text.Contains("ENGINE RELEASE CHECKS PASSED for $tag") -and -not $Result.Text.Contains('REFUSED')) "The release checks did not pass $($Row): $($Result.Text)" }
        $refuses = { param($Result, [string]$Reason, [string]$Row) Assert-PluriBotTrue ($Result.ExitCode -eq 1 -and $Result.Text.Contains('REFUSED ' + $Reason) -and -not $Result.Text.Contains('PASSED')) "The release checks did not refuse $Row for its reason: $($Result.Text)" }
        # A copy of the build's files without the build record and the named files, as Publish-EngineRelease.ps1 downloads a draft's files.
        $draft = {
            param([string]$Name, [string[]]$Omit = @())
            $folder = Join-Path $fixture.Root $Name
            $null = New-Item -ItemType Directory -Force $folder
            foreach ($file in @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')) { if ($file -cnotin $Omit) { Copy-Item -LiteralPath (Join-Path $fixture.Build $file) -Destination $folder } }
            $folder
        }

        & $passes (& $check) 'the recorded build'
        # The record names another engine file or base than the build, or does not name the tag's release.
        & $refuses (& $check -Record @{ engine_sha256 = $other }) 'The built engine.cmd ' 'a record naming another engine file'
        & $refuses (& $check -Record @{ base_sha256 = $other }) 'The built Pluri-Bot.cmd ' 'a record naming another base'
        & $refuses (& $check -Record @{ engine_sha256 = 'HEAD' }) "The release record's engine_sha256 is not a SHA-256." 'a record without an engine hash'
        foreach ($change in @(@{ tag = 'v8' }, @{ engine_version = 8 }, @{ schema = 2 })) {
            & $refuses (& $check -Record $change) "The release record does not name schema 1, the tag $tag and engine version 7." "a record with $(@($change.Keys)[0]) $(@($change.Values)[0])"
        }
        # The build is not the release kind from a clean tree at the tagged commit, or its engine declares another version.
        foreach ($change in @(@{ base_kind = 'dev'; release_candidate = $null }, @{ release_candidate = ('b' * 40) }, @{ source_clean = $false })) {
            & $refuses (& $check -Build $change) 'The build is not the release kind from a clean tree at the tagged commit.' "a build with $(@($change.Keys) -join ', ') changed"
        }
        & $refuses (& $check -Build @{ engine_version = 8 }) "The engine file declares version 8, not the version its tag $tag names." 'a build of engine version 8'
        # A draft's files: complete, missing a file, missing a checksum file, or with a checksum file that names another hash.
        & $passes (& $check -BuildDirectory (& $draft 'draft-complete') -Extra @('-Offline', '-Assets')) 'a complete draft'
        & $refuses (& $check -BuildDirectory (& $draft 'draft-no-base' -Omit 'Pluri-Bot.cmd') -Extra @('-Offline', '-Assets')) 'The Pluri-Bot.cmd file is missing.' 'a draft without its base'
        & $refuses (& $check -BuildDirectory (& $draft 'draft-no-checksum' -Omit 'engine.cmd.sha256') -Extra @('-Offline', '-Assets')) 'The draft holds no engine.cmd.sha256.' 'a draft without a checksum file'
        $wrongChecksum = & $draft 'draft-wrong-checksum'
        [IO.File]::WriteAllText((Join-Path $wrongChecksum 'engine.cmd.sha256'), $other + "  engine.cmd`r`n", [Text.ASCIIEncoding]::new())
        & $refuses (& $check -BuildDirectory $wrongChecksum -Extra @('-Offline', '-Assets')) "The draft's engine.cmd.sha256 names $other" 'a draft whose checksum file names another hash'
        # The published versions: drafts do not count, a published release at or above the tag's version refuses, and so does a listing that cannot be read.
        $mainRecord = "^api repos/astenlund/Pluri-Bot/contents/records/releases/$tag[.]json[?]ref=refs%2Fheads%2Fmain "
        $onMain = { param([hashtable]$Change = @{}) @{ match = $mainRecord; stdout = (New-PluriBotReleaseRecordText -Fixture $fixture -Tag $tag -Change $Change) } }
        $drafted = & $listed @((& $published 'v6' $false), (& $published $tag $true), (& $published 'v9' $true))
        & $passes (& $check -Extra @() -Rules @($drafted, (& $onMain))) 'a version above every published release'
        foreach ($version in @('v7', 'v8')) {
            & $refuses (& $check -Extra @() -Rules @((& $listed @((& $published 'v6' $false), (& $published $version $false))), (& $onMain))) "Engine version 7 is not higher than every published engine release." "a published $version"
        }
        & $refuses (& $check -Extra @() -Rules @(@{ match = $listing; exit = 1 })) "Pluri-Bot's release listing could not be read." 'an unreadable listing'
        # A version that the author has given up is refused by the record on main, although the record at the tag never shows it. So is a
        # version whose record there cannot be read. A rerun of a published release still passes, because only its readback is left.
        $givenUp = & $onMain @{ superseded = 'v8 fixes a defect' }
        & $refuses (& $check -Extra @() -Rules @($drafted, $givenUp)) "Engine version 7 has been given up: superseded in its release record on main says 'v8 fixes a defect'." 'a version that was given up'
        & $refuses (& $check -Extra @('-AllowPublished') -Rules @($drafted, $givenUp)) 'Engine version 7 has been given up' 'a rerun of a draft that was given up'
        & $refuses (& $check -Extra @() -Rules @($drafted, @{ match = $mainRecord; exit = 1 })) "The release record of $tag on main could not be read" 'an unreadable record on main'
        & $passes (& $check -Extra @('-AllowPublished') -Rules @((& $listed @(& $published $tag $false)), $givenUp)) 'a rerun of a published release that was given up'
        # A record on main without the field counts as not given up.
        $withoutField = & $onMain
        $withoutField.stdout = $withoutField.stdout | ConvertFrom-Json -DateKind String | Select-Object -ExcludeProperty superseded | ConvertTo-Json -Depth 3
        Assert-PluriBotTrue ($withoutField.stdout.Contains('"base_sha256"') -and -not $withoutField.stdout.Contains('superseded')) "The fixture record still holds the superseded field, or lost another one: $($withoutField.stdout)"
        & $passes (& $check -Extra @() -Rules @($drafted, $withoutField)) 'a record on main without the superseded field'
    }

    Invoke-PluriBotCase 'publication publishes only a draft that passes the release checks and reads back through a scratch folder, keeping a passing or failing readback over a failed retry' {
        # Each run is the workflow's publication step, first or retry, with the stub answering the record at the tag, whether the release is a
        # draft, the listing the release checks read and the release's files.
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-publication'
        $tag = 'v7'
        $names = @('engine.cmd', 'engine.cmd.sha256', 'Pluri-Bot.cmd', 'Pluri-Bot.cmd.sha256')
        $built = @{}
        foreach ($name in $names) { $built[$name] = Join-Path $fixture.Build $name }
        $other = Join-Path $fixture.Root 'other.cmd'
        [IO.File]::WriteAllBytes($other, [Text.Encoding]::ASCII.GetBytes("another build`r`n"))
        $foreign = $built.Clone()
        $foreign['Pluri-Bot.cmd'] = $other
        $record = @{ match = "^api repos/astenlund/Pluri-Bot/contents/records/releases/$tag[.]json"; stdout = (New-PluriBotReleaseRecordText -Fixture $fixture -Tag $tag) }
        $view = { param([bool]$Draft) @{ match = "^release view $tag "; stdout = (ConvertTo-Json -InputObject @{ isDraft = $Draft } -Compress) } }
        $listing = @{ match = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'; stdout = (New-PluriBotReleaseListingAnswer -Releases @([pscustomobject]@{ tag = 'v6'; draft = $false; assets = $names }, [pscustomobject]@{ tag = $tag; draft = $true; assets = $names })) }
        $draftFiles = { param([hashtable]$Files) @{ match = "^release download $tag .*pluri-bot-publish-"; files = $Files } }
        $readbackFiles = { param([hashtable]$Files) @{ match = "^release download $tag "; files = $Files } }
        $readbackFails = @{ match = "^release download $tag "; exit = 1 }
        $edit = @{ match = "^release edit $tag " }
        $run = { param([string]$Records, [object[]]$Rules) Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Publish-EngineRelease.ps1' -Arguments @('-Tag', $tag, '-RecordsRoot', $Records) -Rules $Rules }
        $folderOf = { param([string]$Records) Join-Path $Records "pluri-bot-$tag" }
        $outcomeOf = { param([string]$Records) $path = Join-Path (& $folderOf $Records) 'publication.json'; if (Test-Path -LiteralPath $path) { ([IO.File]::ReadAllText($path) | ConvertFrom-Json).readback } else { 'none' } }
        $readbackOf = { param([string]$Records) $path = Join-Path (& $folderOf $Records) 'readback'; if (Test-Path -LiteralPath $path) { @(Get-ChildItem -LiteralPath $path -Force -Name | Sort-Object) -join ' ' } else { '' } }
        $scratchOf = { param([string]$Records) @(Get-ChildItem -LiteralPath (& $folderOf $Records) -Force -Filter '.readback-*' -ErrorAction SilentlyContinue).Count }
        $edits = { param($Result) @($Result.Calls | Where-Object { $_.StartsWith("release edit $tag ", [StringComparison]::Ordinal) }) }
        $all = ($names | Sort-Object) -join ' '

        # A draft whose files pass the release checks is published once and read back through a scratch folder beside the readback.
        $records = Join-Path $fixture.Root 'records-draft'
        $first = & $run $records @($record, (& $view $true), $listing, (& $draftFiles $built), $edit, (& $readbackFiles $built))
        $published = @(& $edits $first)
        $readbackCall = @($first.Calls | Where-Object { $_ -match "^release download $tag " })[-1]
        Assert-PluriBotTrue ($first.ExitCode -eq 0 -and $first.Text.Contains('readback pass')) "The publication did not publish and read back a passing draft: $($first.Text)"
        Assert-PluriBotTrue ($published.Count -eq 1 -and $published[0].Contains(' --draft=false --latest')) "The publication did not publish the draft once: $($published -join ' | ')"
        Assert-PluriBotTrue ($readbackCall.Contains("\pluri-bot-$tag\.readback-")) "The readback did not download into a scratch folder: $readbackCall"
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'The publication did not record a passing readback.'
        Assert-PluriBotEqual (& $readbackOf $records) $all 'The readback folder does not hold the four verified files.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'The publication left its scratch folder behind.'
        # Windows refuses the scratch folder of the readback after the publication, so the outcome holds the publication without a readback.
        $records = Join-Path $fixture.Root 'records-no-scratch'
        $folder = & $folderOf $records
        $null = New-Item -ItemType Directory -Force $folder
        $account = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $null = & icacls $folder /deny ('*' + $account + ':(AD)')
        Assert-PluriBotEqual $LASTEXITCODE 0 'The records folder could not be set to refuse new folders.'
        try { $noScratch = & $run $records @($record, (& $view $true), $listing, (& $draftFiles $built), $edit, (& $readbackFiles $built)) }
        finally { $null = & icacls $folder /remove:d ('*' + $account) }
        Assert-PluriBotTrue ($noScratch.ExitCode -ne 0 -and $noScratch.Text.Contains('.readback-') -and @(& $edits $noScratch).Count -eq 1) "The publication did not stop over the refused scratch folder after publishing: $($noScratch.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'unanswered' 'A readback that could not start left the publication unrecorded.'
        # A draft whose files the release checks refuse is never published.
        $records = Join-Path $fixture.Root 'records-refused'
        $refused = & $run $records @($record, (& $view $true), $listing, (& $draftFiles $foreign), $edit, (& $readbackFiles $built))
        Assert-PluriBotTrue ($refused.ExitCode -ne 0 -and $refused.Text.Contains("The release checks refused the draft $tag.")) "The publication did not stop over a draft the checks refuse: $($refused.Text)"
        Assert-PluriBotEqual ((& $edits $refused) -join ' | ') '' 'The publication published a draft the checks refused.'
        Assert-PluriBotEqual (& $outcomeOf $records) 'none' 'The publication recorded a readback of a draft it did not publish.'
        # A version that was given up after its draft was created is never published.
        $givenUp = @{ match = ($record.match + '[?]ref=refs%2Fheads%2Fmain '); stdout = (New-PluriBotReleaseRecordText -Fixture $fixture -Tag $tag -Change @{ superseded = 'v8 fixes a defect' }) }
        $abandoned = & $run $records @($givenUp, $record, (& $view $true), $listing, (& $draftFiles $built), $edit, (& $readbackFiles $built))
        Assert-PluriBotTrue ($abandoned.ExitCode -ne 0 -and $abandoned.Text.Contains('Engine version 7 has been given up') -and @(& $edits $abandoned).Count -eq 0) "The publication did not stop over a version that was given up: $($abandoned.Text)"
        # Publishing a draft publishes every file it holds, so a file beside the four checked ones stops it.
        $extra = @{ match = $listing.match; stdout = (New-PluriBotReleaseListingAnswer -Releases @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names + 'notes.txt' })) }
        $attached = & $run $records @($record, (& $view $true), $extra, (& $draftFiles $built), $edit, (& $readbackFiles $built))
        Assert-PluriBotTrue ($attached.ExitCode -ne 0 -and $attached.Text.Contains('The draft does not hold exactly the four release files') -and @(& $edits $attached).Count -eq 0) "The publication did not stop over a draft with another file: $($attached.Text)"
        # A published release whose readback download fails records that GitHub did not answer, and a retry reads it back without publishing again.
        $records = Join-Path $fixture.Root 'records-retry'
        $unanswered = & $run $records @($record, (& $view $false), $readbackFails)
        Assert-PluriBotTrue ($unanswered.ExitCode -ne 0 -and $unanswered.Text.Contains("The assets of $tag could not be downloaded")) "The publication did not stop over a failed download: $($unanswered.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'unanswered' 'A failed download was not recorded apart from a failed readback.'
        Assert-PluriBotEqual (& $readbackOf $records) '' 'A failed download left files in the readback folder.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'A failed download left its scratch folder behind.'
        $retry = & $run $records @($record, (& $view $false), (& $readbackFiles $built))
        Assert-PluriBotTrue ($retry.ExitCode -eq 0 -and $retry.Text.Contains('readback pass')) "The retry did not read back the published release: $($retry.Text)"
        Assert-PluriBotEqual ((& $edits $retry) -join ' | ') '' 'The retry published the release again.'
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'The retry did not record its passing readback.'
        Assert-PluriBotEqual (& $readbackOf $records) $all 'The retry did not keep the four verified files.'
        # A later failed download keeps the passing readback, and a readback folder holding other bytes is refused without a new outcome.
        $failedAgain = & $run $records @($record, (& $view $false), $readbackFails)
        Assert-PluriBotTrue ($failedAgain.ExitCode -ne 0 -and $failedAgain.Text.Contains('kept the passing readback')) "A failed download after a passing readback did not say it kept it: $($failedAgain.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'A failed download replaced the passing readback.'
        Assert-PluriBotEqual (& $readbackOf $records) $all 'A failed download changed the verified files.'
        # A download that ends with a terminating error, as gh's does in a session that sets $PSNativeCommandUseErrorActionPreference or when
        # the author stops it, keeps the passing readback too.
        $stopped = & $run $records @($record, (& $view $false), @{ match = "^release download $tag "; throw = 'The download was stopped.' })
        Assert-PluriBotTrue ($stopped.ExitCode -ne 0 -and $stopped.Text.Contains('The download was stopped.') -and $stopped.Text.Contains('kept the passing readback')) "A download that ended with an error did not name the error and the kept readback: $($stopped.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'A download that ended with an error replaced the passing readback.'
        Assert-PluriBotEqual (& $readbackOf $records) $all 'A download that ended with an error changed the verified files.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'A download that ended with an error left its scratch folder behind.'
        [IO.File]::WriteAllBytes((Join-Path (& $folderOf $records) 'readback\engine.cmd'), [Text.Encoding]::ASCII.GetBytes("edited`r`n"))
        $conflict = & $run $records @($record, (& $view $false), (& $readbackFiles $built))
        Assert-PluriBotTrue ($conflict.ExitCode -ne 0 -and $conflict.Text.Contains('holds other bytes')) "The readback did not refuse a local file with other bytes: $($conflict.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'A refused local readback changed the recorded outcome.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'A refused local readback left its scratch folder behind.'
        # A published file that differs from the record is a failed readback, and nothing reaches the readback folder.
        $records = Join-Path $fixture.Root 'records-mismatch'
        $mismatch = & $run $records @($record, (& $view $false), (& $readbackFiles $foreign))
        Assert-PluriBotTrue ($mismatch.ExitCode -ne 0 -and $mismatch.Text.Contains("The readback of $tag failed")) "The readback did not fail over a published file that differs: $($mismatch.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'fail' 'A published file that differs was not recorded as a failed readback.'
        Assert-PluriBotEqual (& $readbackOf $records) '' 'A failed readback moved files into the readback folder.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'A failed readback left its scratch folder behind.'
        # So does a published release that lacks a file.
        $partial = $built.Clone()
        $partial.Remove('Pluri-Bot.cmd')
        $lacking = Join-Path $fixture.Root 'records-lacking'
        $null = & $run $lacking @($record, (& $view $false), (& $readbackFiles $partial))
        Assert-PluriBotEqual (& $outcomeOf $lacking) 'fail' 'A missing published file was not recorded as a failed readback.'
        # Only the comparison decides, so a matching file that this machine cannot save leaves the pass.
        $local = Join-Path $fixture.Root 'records-local'
        $null = New-Item -ItemType Directory -Path (& $folderOf $local)
        [IO.File]::WriteAllText((Join-Path (& $folderOf $local) 'readback'), 'not a folder')
        $unsaved = & $run $local @($record, (& $view $false), (& $readbackFiles $built))
        Assert-PluriBotTrue ($unsaved.ExitCode -ne 0 -and -not $unsaved.Text.Contains('The readback of')) "The readback did not stop over a file that it could not save: $($unsaved.Text)"
        Assert-PluriBotEqual (& $outcomeOf $local) 'pass' 'A file that could not be saved was recorded as a finding about the release.'
        Assert-PluriBotEqual (& $scratchOf $local) 0 'A file that could not be saved left the scratch folder behind.'
        # A later failed download keeps the failing readback with the hashes it found, so the evidence that the release is bad survives.
        $failingRecord = [IO.File]::ReadAllText((Join-Path (& $folderOf $records) 'publication.json'))
        $failedDownload = & $run $records @($record, (& $view $false), $readbackFails)
        Assert-PluriBotTrue ($failedDownload.ExitCode -ne 0 -and $failedDownload.Text.Contains('kept the failing readback')) "A failed download after a failing readback did not say it kept it: $($failedDownload.Text)"
        Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path (& $folderOf $records) 'publication.json'))) $failingRecord 'A failed download replaced the failing readback.'
        Assert-PluriBotEqual (& $scratchOf $records) 0 'A failed download after a failing readback left its scratch folder behind.'
        # A later download that matches the record replaces the kept failing readback.
        $passedLater = & $run $records @($record, (& $view $false), (& $readbackFiles $built))
        Assert-PluriBotTrue ($passedLater.ExitCode -eq 0 -and $passedLater.Text.Contains('readback pass')) "A matching download after a failing readback did not pass: $($passedLater.Text)"
        Assert-PluriBotEqual (& $outcomeOf $records) 'pass' 'A matching download did not replace the failing readback.'
        Assert-PluriBotEqual (& $readbackOf $records) $all 'A matching download after a failing readback did not keep the four verified files.'
    }

    Invoke-PluriBotCase 'release candidate check passes a branch that can become its release and refuses each other branch for its own reason' {
        $fixture = New-PluriBotCandidateFixture -Name 'candidate-check'
        $listing = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'
        $published = { param([string]$Tag) @{ match = $listing; stdout = (New-PluriBotReleaseListingAnswer -Releases @([pscustomobject]@{ tag = $Tag; draft = $false; assets = @() })) } }
        $check = { param([string]$Branch, [string]$Commit, [object[]]$Rules) Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Test-ReleaseCandidate.ps1' -Arguments @('-Branch', $Branch, '-Commit', $Commit) -Rules $Rules }
        $passed = & $check 'r/v7' $fixture.Candidate @(& $published 'v6')
        Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains("r/v7 at $($fixture.Candidate) can become release v7.")) "A releasable candidate was refused: $($passed.Text)"
        $refused = {
            param([string]$What, [string]$Reason, $Result)

            Assert-PluriBotTrue ($Result.ExitCode -ne 0 -and $Result.Text.Contains($Reason)) "The check did not refuse $What for its reason: $($Result.Text)"
        }
        & $refused 'a branch without a version' 'Not a release candidate branch: r/next' (& $check 'r/next' $fixture.Candidate @(& $published 'v6'))
        & $refused 'another version than the engine declares' 'does not declare engine version 8, which the branch r/v8 names' (& $check 'r/v8' $fixture.Candidate @(& $published 'v6'))
        & $refused 'a checkout of another commit' "not the candidate $($fixture.Base)" (& $check 'r/v7' $fixture.Base @(& $published 'v6'))
        & $refused 'a published version' 'is not higher than every published engine release' (& $check 'r/v7' $fixture.Candidate @(& $published 'v7'))
        & $refused 'an unreadable listing' 'release listing could not be read' (& $check 'r/v7' $fixture.Candidate @(@{ match = $listing; exit = 1 }))
        # A declaration that only one of the two source files carries.
        $payload = Join-Path $fixture.Root 'engine\payload.ps1'
        $text = [IO.File]::ReadAllText($payload)
        [IO.File]::WriteAllText($payload, $text.Replace('= 7', '= 6'))
        & $refused 'declarations that differ' 'engine\payload.ps1 does not declare engine version 7' (& $check 'r/v7' $fixture.Candidate @(& $published 'v6'))
        [IO.File]::WriteAllText($payload, $text)
        # The remote moves on: a tag, a newer candidate, and a main the candidate lacks.
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($fixture.Base + ':refs/tags/v7'))
        & $refused 'an existing tag' 'The tag v7 already exists.' (& $check 'r/v7' $fixture.Candidate @(& $published 'v6'))
        $null = & $fixture.Git @('push', '--quiet', 'origin', ':refs/tags/v7')
        $newer = & $fixture.Commit $fixture.Candidate 'newer.txt'
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($newer + ':refs/heads/r/v7'))
        & $refused 'an older commit of the branch' "it names $newer" (& $check 'r/v7' $fixture.Candidate @(& $published 'v6'))
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Candidate + ':refs/heads/r/v7'), ((& $fixture.Commit $fixture.Base 'moved.txt') + ':refs/heads/main'))
        & $refused 'a candidate behind main' 'main holds commits that the candidate' (& $check 'r/v7' $fixture.Candidate @(& $published 'v6'))
    }

    Invoke-PluriBotCase 'release tag step pushes the record to main and the tag together, goes on after a rerun and pushes nothing over a refusal' {
        $fixture = New-PluriBotCandidateFixture -Name 'candidate-tag'
        $push = { param([string]$Engine = $fixture.EngineSha256, [string]$Base = $fixture.BaseSha256) Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Push-EngineTag.ps1' -Arguments @('-Branch', 'r/v7', '-Commit', $fixture.Candidate, '-Main', $fixture.Base, '-EngineSha256', $Engine, '-BaseSha256', $Base) -Rules @() }
        $refused = {
            param([string]$What, [string]$Reason, $Result, [string]$Main)

            Assert-PluriBotTrue ($Result.ExitCode -ne 0 -and $Result.Text.Contains($Reason)) "The tag step did not refuse $What for its reason: $($Result.Text)"
            Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/main') $Main "The tag step moved main although it refused $What."
            Assert-PluriBotEqual (& $fixture.Remote 'refs/tags/v7') '' "The tag step pushed the tag although it refused $What."
        }
        & $refused 'files that the suite did not test' 'This job built other files than the release suite tested' (& $push -Engine ('a' * 64)) $fixture.Base
        $newer = & $fixture.Commit $fixture.Candidate 'newer.txt'
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($newer + ':refs/heads/r/v7'))
        & $refused 'a candidate that a newer one replaced' "it names $newer" (& $push) $fixture.Base
        $moved = & $fixture.Commit $fixture.Base 'moved.txt'
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Candidate + ':refs/heads/r/v7'), ($moved + ':refs/heads/main'))
        & $refused 'a main that moved' 'main holds commits that the candidate' (& $push) $moved
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Candidate + ':refs/heads/main'))
        & $refused 'a main that moved within the candidate' "main moved from $($fixture.Base) to $($fixture.Candidate)" (& $push) $fixture.Candidate
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Base + ':refs/heads/main'))
        # A rejected tag, as the tag ruleset rejects one from an identity without the bypass, keeps main where it was.
        $hook = Join-Path $fixture.Origin 'hooks\update'
        [IO.File]::WriteAllText($hook, "#!/bin/sh`ncase `"`$1`" in refs/tags/*) exit 1;; esac`nexit 0`n", [Text.ASCIIEncoding]::new())
        & $refused 'a rejected tag' 'hook declined to update refs/tags/v7' (& $push) $fixture.Base
        Remove-Item -LiteralPath $hook -Force
        # A newer candidate that arrives after the tool's own check and after Git has read the remote's branches: only the remote can refuse it.
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($newer + ':refs/heads/spare'))
        $race = Join-Path $fixture.Root 'no-hooks\pre-push'
        [IO.File]::WriteAllText($race, "#!/bin/sh`nexec git --git-dir='$($fixture.Origin.Replace('\', '/'))' update-ref refs/heads/r/v7 $newer`n", [Text.ASCIIEncoding]::new())
        & $refused 'a candidate that a newer one replaced during the push' "'refs/heads/r/v7': is at $newer but expected" (& $push) $fixture.Base
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/r/v7') $newer 'The newer candidate did not arrive during the push, or the push replaced it.'
        Remove-Item -LiteralPath $race -Force
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Candidate + ':refs/heads/r/v7'), ':refs/heads/spare')
        # The same for a main that moves within the candidate during the push, which would otherwise still move forward.
        [IO.File]::WriteAllText($race, "#!/bin/sh`nexec git --git-dir='$($fixture.Origin.Replace('\', '/'))' update-ref refs/heads/main $($fixture.Candidate)`n", [Text.ASCIIEncoding]::new())
        & $refused 'a main that moved during the push' "'refs/heads/main': is at $($fixture.Candidate) but expected" (& $push) $fixture.Candidate
        Remove-Item -LiteralPath $race -Force
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($fixture.Base + ':refs/heads/main'))
        $first = & $push
        $tagged = & $fixture.Remote 'refs/tags/v7'
        Assert-PluriBotTrue ($first.ExitCode -eq 0 -and $tagged.Length -eq 40) "The tag step did not push the tag: $($first.Text)"
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/main') $tagged 'main does not name the tagged commit.'
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/r/v7') $tagged 'The candidate branch does not name the tagged commit.'
        Assert-PluriBotTrue (& $fixture.Git @('show', '-s', '--format=%s', $tagged)).EndsWith('[skip ci]', [StringComparison]::Ordinal) 'The push to the candidate branch would start another run.'
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', ($tagged + '^'))) $fixture.Candidate 'The release record is not on top of the tested candidate.'
        Assert-PluriBotEqual (& $fixture.Git @('diff', '--name-only', $fixture.Candidate, $tagged)) 'records/releases/v7.json' 'The tagged commit changes more than the release record.'
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', 'HEAD')) $tagged 'The checkout does not stand at the tagged commit.'
        $record = & $fixture.Record $tagged
        Assert-PluriBotTrue ($record.schema -eq 1 -and $record.tag -ceq 'v7' -and $record.engine_version -eq 7 -and $record.engine_sha256 -ceq $fixture.EngineSha256 -and $record.base_sha256 -ceq $fixture.BaseSha256 -and $null -eq $record.commit -and $null -eq $record.superseded -and ($record.outcomes | ConvertTo-Json -Compress) -ceq '{"review":"pass"}') "The release record is wrong: $($record | ConvertTo-Json -Compress)"
        # A rerun, from the candidate's checkout as the workflow starts it, finds the tag and pushes nothing more.
        $null = & $fixture.Git @('checkout', '--quiet', '--detach', $fixture.Candidate)
        $again = & $push
        Assert-PluriBotTrue ($again.ExitCode -eq 0 -and $again.Text.Contains("The tag v7 already marks this candidate's release record")) "The rerun did not go on from the existing tag: $($again.Text)"
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', 'HEAD')) $tagged 'The rerun does not stand at the tagged commit.'
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/main') $tagged 'The rerun moved main.'
        $other = & $push -Engine ('a' * 64)
        Assert-PluriBotTrue ($other.ExitCode -ne 0 -and $other.Text.Contains('Release the change under a new engine version.')) "The tag step went on with a tag of other files: $($other.Text)"
    }

    Invoke-PluriBotCase 'release outcome step records what the run reached on the newest main, and the branch step deletes only the released candidate' {
        $fixture = New-PluriBotCandidateFixture -Name 'candidate-outcome'
        $tag = Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Push-EngineTag.ps1' -Arguments @('-Branch', 'r/v7', '-Commit', $fixture.Candidate, '-Main', $fixture.Base, '-EngineSha256', $fixture.EngineSha256, '-BaseSha256', $fixture.BaseSha256) -Rules @()
        Assert-PluriBotEqual $tag.ExitCode 0 "The tag step failed: $($tag.Text)"
        $tagged = & $fixture.Remote 'refs/tags/v7'
        $records = Join-Path $fixture.Root 'release-records'
        $publication = Join-Path $records 'pluri-bot-v7\publication.json'
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent $publication)
        $save = { param([string]$Workflow, [string]$Readback) if ($Readback) { [IO.File]::WriteAllText($publication, (@{ tag = 'v7'; readback = $Readback } | ConvertTo-Json)) }; Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Save-ReleaseOutcome.ps1' -Arguments @(@('-Tag', 'v7', '-RecordsRoot', $records) + $(if ($Workflow) { @('-Workflow', $Workflow) } else { @() })) -Rules @() }
        $recorded = { $record = & $fixture.Record (& $fixture.Remote 'refs/heads/main'); Assert-PluriBotEqual $record.commit $tagged 'The record does not name the tagged commit.'; $record.outcomes | ConvertTo-Json -Compress }
        # Another commit reached main after the tag, so the outcomes go on top of it.
        $moved = & $fixture.Commit $tagged 'moved.txt'
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($moved + ':refs/heads/main'))
        $null = & $fixture.Git @('checkout', '--quiet', '--detach', $tagged)
        $result = & $save 'fail' ''
        Assert-PluriBotEqual $result.ExitCode 0 "The outcome step failed: $($result.Text)"
        Assert-PluriBotEqual (& $recorded) '{"review":"pass","workflow":"fail"}' 'A run that failed its checks recorded other outcomes.'
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', ((& $fixture.Remote 'refs/heads/main') + '^'))) $moved 'The outcomes are not on top of the newest main.'
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', 'HEAD')) $tagged 'The outcome step left the checkout on the newest main, so the next step would run code that nobody approved.'
        $null = & $save 'pass' 'unanswered'
        Assert-PluriBotEqual (& $recorded) '{"review":"pass","workflow":"pass","publication":"pass"}' 'An unanswered readback was recorded as an outcome.'
        $null = & $save 'pass' 'pass'
        Assert-PluriBotEqual (& $recorded) '{"review":"pass","workflow":"pass","publication":"pass","readback":"pass"}' 'A passing readback was not recorded.'
        $main = & $fixture.Remote 'refs/heads/main'
        $null = & $save '' 'unanswered'
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/main') $main 'An unanswered readback replaced a recorded one, or unchanged outcomes made a commit.'
        Assert-PluriBotEqual (& $fixture.Git @('rev-parse', 'HEAD')) $tagged 'The outcome step with nothing to record left the checkout on the newest main.'

        $remove = { Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Remove-ReleaseCandidate.ps1' -Arguments @('-Branch', 'r/v7') -Rules @() }
        $newer = & $fixture.Commit $tagged 'newer.txt'
        $null = & $fixture.Git @('push', '--quiet', 'origin', ($newer + ':refs/heads/r/v7'))
        $kept = & $remove
        Assert-PluriBotTrue ($kept.ExitCode -eq 0 -and $kept.Text.Contains('Kept the branch r/v7')) "The branch step did not report the newer candidate: $($kept.Text)"
        Assert-PluriBotEqual (& $fixture.Remote 'refs/heads/r/v7') $newer 'The branch step deleted a newer candidate.'
        $null = & $fixture.Git @('push', '--quiet', '--force', 'origin', ($tagged + ':refs/heads/r/v7'))
        $deleted = & $remove
        Assert-PluriBotTrue ($deleted.ExitCode -eq 0 -and (& $fixture.Remote 'refs/heads/r/v7') -ceq '') "The branch step did not delete the released candidate: $($deleted.Text)"
        Assert-PluriBotTrue ((& $remove).Text.Contains('is already gone')) 'A rerun of the branch step did not accept the deleted branch.'
    }

    Invoke-PluriBotCase 'release rerun accepts its own published release in the checks and the draft step, and only that one' {
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-rerun'
        $recordPath = Join-Path $fixture.Root 'record.json'
        [IO.File]::WriteAllText($recordPath, (New-PluriBotReleaseRecordText -Fixture $fixture -Tag 'v7'))
        Write-PluriBotReleaseBuildRecord -Fixture $fixture -Tag 'v7'
        $listed = { param([string[]]$Tags) @{ match = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'; stdout = (New-PluriBotReleaseListingAnswer -Releases @($Tags | ForEach-Object { [pscustomobject]@{ tag = $_; draft = $false; assets = @('engine.cmd') } })) } }
        $check = { param([string[]]$Published) Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Test-EngineRelease.ps1' -Arguments @('-Tag', 'v7', '-BuildDirectory', $fixture.Build, '-RecordPath', $recordPath, '-AllowPublished') -Rules @(& $listed $Published) }
        $own = & $check 'v7'
        Assert-PluriBotEqual $own.ExitCode 0 "The rerun's checks refused its own published release: $($own.Text)"
        $overtaken = & $check @('v8', 'v7')
        Assert-PluriBotEqual $overtaken.ExitCode 0 "A higher release kept the rerun of a published one from its readback: $($overtaken.Text)"
        $higher = & $check 'v8'
        Assert-PluriBotTrue ($higher.ExitCode -ne 0 -and $higher.Text.Contains('is not higher than every published engine release')) "The rerun's checks accepted a draft below a higher published version: $($higher.Text)"
        $draft = Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'New-EngineDraft.ps1' -Arguments @('-Tag', 'v7', '-BuildDirectory', $fixture.Build, '-AllowPublished') -Rules @(& $listed 'v7')
        Assert-PluriBotTrue ($draft.ExitCode -eq 0 -and $draft.Text.Contains('the release v7 is already published')) "The draft step of a rerun did not go on: $($draft.Text)"
        Assert-PluriBotEqual (@($draft.Calls | Where-Object { $_.StartsWith('release ', [StringComparison]::Ordinal) }) -join ' | ') '' 'The draft step of a rerun touched the published release.'
    }

    Invoke-PluriBotCase 'release settings check passes only the approval and the tag rules that a release relies on' {
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-settings'
        $repository = 'repos/astenlund/Pluri-Bot'
        $settings = {
            # GitHub's answers for the settings that the release procedure needs, as the workflow's token sees them: without the exceptions.
            $tags = @{ ref_name = @{ include = @('refs/tags/v*'); exclude = @() } }

            return @{
                '' = @{ name = 'Pluri-Bot'; owner = @{ id = 1 } }
                '/environments/release' = @{ name = 'release'; can_admins_bypass = $false; protection_rules = @(@{ type = 'required_reviewers'; prevent_self_review = $false; reviewers = @(@{ type = 'User'; reviewer = @{ id = 1 } }) }, @{ type = 'branch_policy' }) }
                '/environments/release/deployment-branch-policies' = @{ total_count = 1; branch_policies = @(@{ name = 'r/v*'; type = 'branch' }) }
                '/rulesets' = @(@{ id = 11; name = 'release tags: creation' }, @{ id = 12; name = 'release tags: protection' })
                '/rulesets/11' = @{ name = 'release tags: creation'; target = 'tag'; enforcement = 'active'; conditions = $tags; rules = @(@{ type = 'creation' }) }
                '/rulesets/12' = @{ name = 'release tags: protection'; target = 'tag'; enforcement = 'active'; conditions = $tags; rules = @(@{ type = 'update' }, @{ type = 'deletion' }) }
            }
        }
        $check = {
            param([scriptblock]$Change = {})

            $answers = & $settings
            $null = . $Change
            $rules = @($answers.Keys | ForEach-Object { @{ match = '^api ' + $repository + $_ + '$'; stdout = (ConvertTo-Json -InputObject $answers[$_] -Depth 8 -Compress) } }) + @(@{ match = '^api '; exit = 1; stdout = '{"message":"Not Found"}' })

            return Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Test-ReleaseSettings.ps1' -Arguments @() -Rules $rules
        }
        $passed = & $check
        Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains('are in force') -and $passed.Text.Contains('did not check them')) "The settings that a release needs were refused, or the check did not say what it could not see: $($passed.Text)"
        $seen = & $check { $answers['/rulesets/11'].bypass_actors = @(@{ actor_type = 'DeployKey' }); $answers['/rulesets/12'].bypass_actors = @() }
        Assert-PluriBotTrue ($seen.ExitCode -eq 0 -and -not $seen.Text.Contains('did not check them')) "The needed exceptions were refused or not checked: $($seen.Text)"
        $rows = @(
            @('no environment', 'does not exist or could not be read', { $answers.Remove('/environments/release') }),
            @('the environment that GitHub creates by itself', 'has no required reviewer', { $answers['/environments/release'].protection_rules = @() }),
            @('a reviewer rule without a reviewer', 'has no required reviewer', { $answers['/environments/release'].protection_rules = @(@{ type = 'required_reviewers'; reviewers = @() }) }),
            @('a second reviewer', 'Someone other than the owner', { $answers['/environments/release'].protection_rules[0].reviewers += @{ type = 'User'; reviewer = @{ id = 2 } } }),
            @('another reviewer', 'Someone other than the owner', { $answers['/environments/release'].protection_rules[0].reviewers[0].reviewer.id = 2 }),
            @('an owner who may not approve an own run', 'does not let the owner approve', { $answers['/environments/release'].protection_rules[0].prevent_self_review = $true }),
            @('an unreadable owner', 'The owner of the repository could not be read', { $answers.Remove('') }),
            @('a bypass for administrators', 'lets administrators bypass', { $answers['/environments/release'].can_admins_bypass = $true }),
            @('an unknown bypass', 'lets administrators bypass', { $answers['/environments/release'].Remove('can_admins_bypass') }),
            @('another branch', 'does not accept exactly the branches r/v*', { $answers['/environments/release/deployment-branch-policies'].branch_policies = @(@{ name = 'r/v*'; type = 'branch' }, @{ name = 'main'; type = 'branch' }) }),
            @('a policy for tags', 'does not accept exactly the branches r/v*', { $answers['/environments/release/deployment-branch-policies'].branch_policies = @(@{ name = 'r/v*'; type = 'tag' }) }),
            @('no creation rule', "The ruleset 'release tags: creation' does not exist", { $answers['/rulesets'] = @(@{ id = 12; name = 'release tags: protection' }) }),
            @('a ruleset that is off', "'release tags: creation' does not enforce", { $answers['/rulesets/11'].enforcement = 'disabled' }),
            @('a ruleset for other tags', "'release tags: protection' does not enforce", { $answers['/rulesets/12'].conditions = @{ ref_name = @{ include = @('refs/tags/w*'); exclude = @() } } }),
            @('tags that can be deleted', "'release tags: protection' does not enforce", { $answers['/rulesets/12'].rules = @(@{ type = 'update' }) }),
            @('an exception for administrators', "'release tags: protection' has other exceptions", { $answers['/rulesets/12'].bypass_actors = @(@{ actor_type = 'RepositoryRole' }) })
        )
        foreach ($row in $rows) {
            $result = & $check $row[2]
            Assert-PluriBotTrue ($result.ExitCode -eq 1 -and $result.Text.Contains($row[1])) "The check did not refuse $($row[0]) for its reason: $($result.Text)"
        }

        # The tool that creates the settings, on a repository without any of them. The first answer to a listing is the state before the run.
        $answer = { param([string]$Path, $Value, [int]$Times = 0) $rule = @{ match = '^api ' + $repository + $Path + '$'; stdout = (ConvertTo-Json -InputObject $Value -Depth 8 -Compress) }; if ($Times -gt 0) { $rule.times = $Times }; $rule }
        $set = {
            param([switch]$Apply, [object[]]$Keys = @(), [object[]]$KeyPages = @(, $Keys), $Environments = @(), $Secrets = @(), [object[]]$First = @())

            $after = & $settings
            $rules = @($First) + @(@{ match = '^api --paginate --slurp ' + $repository + '/keys[?]per_page=100$'; stdout = (ConvertTo-Json -InputObject $KeyPages -Depth 8 -Compress) }, (& $answer '/environments' @{ environments = @($Environments) }), (& $answer '/environments/release/secrets' @{ secrets = @($Secrets) }), (& $answer '/rulesets' @() 1), @{ match = '^api user$'; stdout = '{"id":1}' }) + @($after.Keys | ForEach-Object { & $answer $_ $after[$_] }) + @(@{ match = '^api --method ' }, @{ match = '^secret set ' })

            return Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Set-ReleaseSettings.ps1' -Arguments @(if ($Apply) { '-Apply' }) -Rules $rules
        }
        $writes = { param($Result) @($Result.Calls | Where-Object { $_ -cmatch '^(api --method|secret set) ' } | ForEach-Object { $_ -replace ' --input .*$', '' }) -join ' | ' }
        $approval = "api --method PUT $repository/environments/release"
        $policy = "api --method POST $repository/environments/release/deployment-branch-policies"
        $secret = 'secret set RELEASE_DEPLOY_KEY --env release --repo astenlund/Pluri-Bot'
        $key = "api --method POST $repository/keys"
        $ruleset = "api --method POST $repository/rulesets"
        $preview = & $set
        Assert-PluriBotTrue ($preview.ExitCode -eq 0 -and $preview.Text.Contains('Nothing was changed.')) "The preview failed: $($preview.Text)"
        Assert-PluriBotEqual (& $writes $preview) '' 'The preview changed a setting.'
        # GitHub answers "Not Found" for the branch policies of an environment that has none of its own, as when a workflow created it.
        $missing = @{ match = '^api ' + $repository + '/environments/release/deployment-branch-policies$'; exit = 1; stdout = '{"message":"Not Found"}' }
        foreach ($row in @(@($null, @($missing), $true), @(@{ protected_branches = $true; custom_branch_policies = $false }, @($missing), $true), @(@{ protected_branches = $false; custom_branch_policies = $true }, @(), $false))) {
            $existing = & $set -Environments @(@{ name = 'release'; deployment_branch_policy = $row[0] }) -First $row[1]
            Assert-PluriBotTrue ($existing.ExitCode -eq 0 -and $existing.Text.Contains('Nothing was changed.') -and $existing.Text.Contains('WOULD CREATE the branch policy r/v*') -eq $row[2]) "The preview did not describe an environment that exists: $($existing.Text)"
        }
        $applied = & $set -Apply
        Assert-PluriBotTrue ($applied.ExitCode -eq 0 -and $applied.Text.Contains('are in force')) "The settings tool did not end with a passing check: $($applied.Text)"
        Assert-PluriBotEqual (& $writes $applied) (@($approval, $policy, $secret, $key, $ruleset, $ruleset) -join ' | ') 'The settings tool made other changes than the settings that a release needs.'
        # A run that stopped after the key goes on with the rulesets, and it writes the approval rule again.
        $ownKey = @{ title = 'release workflow'; read_only = $false }
        $resumed = & $set -Apply -Keys @($ownKey, @{ title = 'reader'; read_only = $true }) -Environments @(@{ name = 'release' }) -Secrets @(@{ name = 'RELEASE_DEPLOY_KEY' })
        Assert-PluriBotEqual $resumed.ExitCode 0 "The settings tool did not go on after a partial run: $($resumed.Text)"
        Assert-PluriBotEqual (& $writes $resumed) (@($approval, $ruleset, $ruleset) -join ' | ') 'The settings tool repeated or left out a step after a partial run.'
        # A policy for tags of the same name is not the policy that the candidate branches need.
        $tagPolicy = & $answer '/environments/release/deployment-branch-policies' @{ branch_policies = @(@{ name = 'r/v*'; type = 'tag' }) } 1
        $typed = & $set -Apply -Keys @($ownKey) -Environments @(@{ name = 'release' }) -Secrets @(@{ name = 'RELEASE_DEPLOY_KEY' }) -First @($tagPolicy)
        Assert-PluriBotTrue (& $writes $typed).Contains($policy) "The settings tool took a policy for tags for the branch policy: $($typed.Text)"
        $service = @{ title = 'deploy service'; read_only = $false }
        foreach ($pages in @(@(, @(, $service)), @(@(, @{ title = 'reader'; read_only = $true }), @(, $service)), @(, @($ownKey, $ownKey)))) {
            $foreign = & $set -Apply -KeyPages $pages
            Assert-PluriBotTrue ($foreign.ExitCode -ne 0 -and $foreign.Text.Contains('Only one deploy key named') -and (& $writes $foreign) -ceq '') "The settings tool went on although another deploy key may push: $($foreign.Text)"
        }
        $half = & $set -Apply -Keys @($ownKey)
        Assert-PluriBotTrue ($half.ExitCode -ne 0 -and $half.Text.Contains('Only one of the deploy key') -and -not (& $writes $half).Contains($ruleset)) "The settings tool went on with a key whose private half is gone: $($half.Text)"
        # GitHub's documentation leaves out the field that turns the bypass off, so an answer that still allows it must not pass.
        $open = & $settings
        $open['/environments/release'].can_admins_bypass = $true
        $ignored = & $set -Apply -First @((& $answer '/environments/release' $open['/environments/release']))
        Assert-PluriBotTrue ($ignored.ExitCode -ne 0 -and $ignored.Text.Contains('lets administrators bypass') -and $ignored.Text.Contains('GitHub does not hold every setting yet')) "The settings tool passed although GitHub ignored a setting: $($ignored.Text)"
    }

    Invoke-PluriBotCase 'release approval step waits for the tests, goes on only when they passed and hands over the tested build' {
        $fixture = New-PluriBotReleaseToolsFixture -Name 'release-wait'
        $commit = 'a' * 40
        $tested = Join-Path $fixture.Root 'tested.json'
        $output = Join-Path $fixture.Root 'step-output.txt'
        $jobs = { param([string]$Status, $Conclusion, [int]$Times = 0) $rule = @{ match = '^api repos/astenlund/Pluri-Bot/actions/runs/5/attempts/11/jobs[?]per_page=100$'; stdout = (ConvertTo-Json -Compress -Depth 4 @{ jobs = @(@{ name = 'release'; status = 'in_progress'; conclusion = $null }, @{ name = 'test'; status = $Status; conclusion = $Conclusion; started_at = '2026-12-29T10:00:00Z' }) }) }; if ($Times -gt 0) { $rule['times'] = $Times }; $rule }
        $artifacts = { param([string[]]$Names, [string]$Created = '2026-12-29T10:20:00Z') @{ match = '^api repos/astenlund/Pluri-Bot/actions/runs/5/artifacts[?]per_page=100$'; stdout = (ConvertTo-Json -Compress -Depth 4 @{ artifacts = @($Names | ForEach-Object { @{ name = $_; created_at = $Created } }) }) } }
        # Attempt 11 runs the tests again after the attempts 2 and 10.
        $listed = & $artifacts @('tested-candidate-11', 'suite-output-11', 'tested-candidate-10', 'tested-candidate-2')
        $fetch = { param([int]$From) @{ match = "^run download 5 --repo astenlund/Pluri-Bot --name tested-candidate-$From --dir "; files = @{ 'tested.json' = $tested } } }
        $download = & $fetch 11
        $wait = {
            param([object[]]$Rules, [string]$TestedCommit = $commit, [int]$Minutes = 5)

            Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
            [IO.File]::WriteAllText($tested, (ConvertTo-Json @{ commit = $TestedCommit; main = 'b' * 40; engine_sha256 = 'c' * 64; base_sha256 = 'd' * 64 }))

            return Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Wait-CandidateTests.ps1' -Arguments @('-Run', '5', '-Attempt', '11', '-Commit', $commit, '-OutputPath', $output, '-Minutes', $Minutes, '-PollSeconds', '0') -Rules $Rules
        }
        # GitHub leaves the first question of each kind unanswered. When it answers the second, the tests still run, and later their result is
        # not listed yet.
        $unanswered = @(@{ match = '/jobs[?]'; times = 1; exit = 1 }, @{ match = '/artifacts[?]'; times = 1; exit = 1 }, @{ match = '^run download '; times = 1; exit = 1 })
        $unlisted = & $artifacts @('suite-output-11')
        $unlisted['times'] = 1
        $passed = & $wait @($unanswered + @((& $jobs 'in_progress' $null 1), (& $jobs 'completed' 'success'), $unlisted, $listed, $download))
        Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains("The tests of $commit passed.")) "The step did not go on after the tests passed: $($passed.Text)"
        Assert-PluriBotEqual ([string[]]@("main=$('b' * 40)", "engine_sha256=$('c' * 64)", "base_sha256=$('d' * 64)") -join '|') ([IO.File]::ReadAllLines($output) -join '|') 'The step did not hand over the tested build.'
        Assert-PluriBotEqual 3 @($passed.Calls | Where-Object { $_.Contains('/jobs?') }).Count 'The step did not ask again while the tests ran.'
        # When attempt 11 runs only the release job again, GitHub lists the test job as passed at once, with its times in attempt 10, and the
        # newest result is attempt 10's.
        $again = & $wait @((& $jobs 'completed' 'success'), (& $artifacts @('tested-candidate-2', 'tested-candidate-10')), (& $fetch 10))
        Assert-PluriBotTrue ($again.ExitCode -eq 0 -and $again.Text.Contains("The tests of $commit passed.")) "A rerun of only the release job did not find the earlier tests: $($again.Text)"
        foreach ($conclusion in @('failure', 'cancelled', 'skipped', 'timed_out')) {
            $failed = & $wait @((& $jobs 'completed' $conclusion), $listed, $download)
            Assert-PluriBotTrue ($failed.ExitCode -ne 0 -and $failed.Text.Contains("The test job ended with '$conclusion'") -and -not (Test-Path -LiteralPath $output)) "A test job that ended with $conclusion did not stop the release: $($failed.Text)"
        }
        foreach ($row in @(
                @(@((& $jobs 'in_progress' $null)), 'The test job was not seen to end after 0 minutes'),
                @(@(@{ match = '/jobs[?]'; stdout = '{"jobs":[]}' }), 'The test job was not seen to end after 0 minutes'),
                @(@((& $jobs 'completed' 'success'), @{ match = '/artifacts[?]'; exit = 1 }), 'The result of the test job was not listed after 0 minutes'),
                @(@((& $jobs 'completed' 'success'), $listed, @{ match = '^run download '; exit = 1 }), 'The result of the test job could not be downloaded after 0 minutes'),
                @(@((& $jobs 'completed' 'success'), (& $artifacts @('suite-output-11'))), 'a rerun of only the failed jobs creates no new one'),
                # Only the result of an earlier attempt is left, from before the test job started.
                @(@((& $jobs 'completed' 'success'), (& $artifacts @('tested-candidate-10') '2026-12-29T09:50:00Z'), (& $fetch 10)), 'GitHub lists no result of the test job'))) {
            $stopped = & $wait $row[0] $commit 0
            Assert-PluriBotTrue ($stopped.ExitCode -ne 0 -and $stopped.Text.Contains($row[1]) -and -not (Test-Path -LiteralPath $output)) "The step did not stop with '$($row[1])': $($stopped.Text)"
        }
        # The result expires between the list and the download, so the next list lacks it.
        $once = & $artifacts @('tested-candidate-11')
        $once['times'] = 1
        $gone = & $wait @((& $jobs 'completed' 'success'), $once, (& $artifacts @('suite-output-11')), @{ match = '^run download '; exit = 1 }) $commit 1
        Assert-PluriBotTrue ($gone.ExitCode -ne 0 -and $gone.Text.Contains('GitHub lists no result of the test job') -and @($gone.Calls | Where-Object { $_.StartsWith('run download ', [StringComparison]::Ordinal) }).Count -eq 1) "The step went on waiting for a result that was gone: $($gone.Text)"
        $other = & $wait @((& $jobs 'completed' 'success'), $listed, $download) ('e' * 40)
        Assert-PluriBotTrue ($other.ExitCode -ne 0 -and $other.Text.Contains("The test job tested $('e' * 40), not the candidate") -and -not (Test-Path -LiteralPath $output)) "Tests of another commit did not stop the release: $($other.Text)"
    }

    Invoke-PluriBotCase 'release suite step passes only a whole run that ended with the full verdict on an unchanged checkout' {
        $fixture = New-PluriBotCandidateFixture -Name 'candidate-suite'
        $runner = Join-Path $fixture.Root 'stub\Stub-Runner.ps1'
        $output = Join-Path $fixture.Root 'release-records\suite.txt'
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent $output)
        $run = {
            param([string]$Verdict, [int]$Code, [string]$Extra = '')

            Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
            $write = if ($Verdict) { "[IO.File]::WriteAllLines(`$OutputPath, [string[]]@('PASS a case', '$Verdict'))" } else { '' }
            [IO.File]::WriteAllText($runner, (@('param([string]$UpdaterPath, [string]$OutputPath, [int]$Workers, [int]$Minutes)', $Extra, $write, "exit $Code") -join "`r`n"))

            return Invoke-PluriBotReleaseTool -Fixture $fixture -Tool 'Test-CandidateSuite.ps1' -Arguments @('-Commit', $fixture.Candidate, '-OutputPath', $output, '-Runner', $runner) -Rules @()
        }
        # The runner of this case's own suite may carry a filter, which the tool refuses, so the child starts without one.
        $filters = @('PLURI_BOT_TEST_FILE_FILTER', 'PLURI_BOT_TEST_CASE_FILTER')
        $saved = @($filters | ForEach-Object { [Environment]::GetEnvironmentVariable($_) })
        try {
            foreach ($name in $filters) { [Environment]::SetEnvironmentVariable($name, $null) }
            $passed = & $run 'ALL TESTS PASSED (3)' 0
            Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains("The release suite passed on $($fixture.Candidate)")) "A passing run was refused: $($passed.Text)"
            foreach ($row in @(@('PARTIAL RUN PASSED (3)', 0), @('PASSED WITH SKIPPED CASES (2 passed, 1 skipped): one: no display', 0), @('1 FAILED, 2 PASSED', 1), @('ALL TESTS PASSED (3)', 1), @('', 0))) {
                $result = & $run $row[0] $row[1]
                Assert-PluriBotTrue ($result.ExitCode -ne 0 -and $result.Text.Contains("The release suite did not pass: exit code $($row[1]), last line '$($row[0])'")) "A run that ended with '$($row[0])' and exit code $($row[1]) was not refused for it: $($result.Text)"
            }
            $changed = & $run 'ALL TESTS PASSED (3)' 0 "[IO.File]::WriteAllText('$(Join-Path $fixture.Root 'engine\stray.txt')', '')"
            Assert-PluriBotTrue ($changed.ExitCode -ne 0 -and $changed.Text.Contains('The checkout changed while the suite ran')) "A run whose checkout changed was not refused: $($changed.Text)"
            [Environment]::SetEnvironmentVariable($filters[1], 'one case')
            $filtered = & $run 'ALL TESTS PASSED (3)' 0
            Assert-PluriBotTrue ($filtered.ExitCode -ne 0 -and $filtered.Text.Contains('PLURI_BOT_TEST_CASE_FILTER is set')) "A filtered run was not refused: $($filtered.Text)"
        }
        finally { for ($index = 0; $index -lt $filters.Count; $index++) { [Environment]::SetEnvironmentVariable($filters[$index], $saved[$index]) } }
    }
}
finally { Remove-PluriBotSuiteScratch }

exit (Complete-PluriBotSuite)
