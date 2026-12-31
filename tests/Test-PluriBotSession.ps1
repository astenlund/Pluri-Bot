# Loaded by Test-PluriBotEngine.ps1: the cases of the notes files, the Git preflight and session snapshots, trust records, hardware and display facts, the agent launch and whole isolated sessions.

function Get-PluriBotPayloadText {
    param([string]$Path)

    $text = Get-Content -LiteralPath $Path -Raw
    $begin = '### === POWERSHELL_PAYLOAD_BEGIN ==='
    $end = '### === POWERSHELL_PAYLOAD_END ==='
    $start = $text.IndexOf($begin, [StringComparison]::Ordinal)
    $stop = $text.LastIndexOf($end, [StringComparison]::Ordinal)
    if ($start -lt 0 -or $stop -le $start) {
        throw 'Candidate payload anchors are missing or reversed.'
    }

    return $text.Substring($start + $begin.Length, $stop - ($start + $begin.Length)).Trim("`r", "`n")
}

function New-PluriBotCanonicalNotes {
    "$script:GameBeginMarker`r`n### schema_version: 1`r`n### status: ready`r`n### future-key: retained`r`n$script:GameEndMarker`r`n"
}

function New-PluriBotPersistedDisplayFixture {
    param(
        [string]$Name,
        [string]$Connection,
        [string]$Resolution
    )

    return [pscustomobject]@{
        ObservedName = $Name
        Manufacturer = 'unknown'
        ProductCode = 'unknown'
        Connection = $Connection
        Resolution = $Resolution
        RefreshHz = '120'
        Vrr = 'unknown'
        LastChecked = '2026-09-01T00:00:00Z'
    }
}

function Add-PluriBotTargetDisplayFixture {
    param(
        [System.Collections.IDictionary]$Notes,
        [string]$Key,
        [string]$Role
    )

    $prefix = "target_display.$Key"
    $Notes["$prefix.alias"] = $Key
    $Notes["$prefix.observed_name"] = $Key
    $Notes["$prefix.role"] = $Role
    $Notes["$prefix.availability"] = 'active'
    $Notes["$prefix.match_status"] = 'matched'
    $Notes["$prefix.runtime_status"] = 'verified'
    $Notes["$prefix.visual_status"] = 'passed'
    $Notes["$prefix.settings"] = ''
    $Notes["$prefix.last_checked"] = '2026-09-01T00:00:00Z'
}

function New-PluriBotTrackedUpdaterFixture {
    param([string]$Name)

    # Commits a structurally valid bootstrap and leaves the current updater as an unstaged modification of it.
    $fixture = New-PluriBotGitFixture $Name
    $current = [IO.File]::ReadAllText($UpdaterPath, [Text.UTF8Encoding]::new($false, $true))
    $committed = $current.Insert($current.IndexOf("`r`n", [StringComparison]::Ordinal) + 2, "rem DLSS5 test baseline`r`n")
    [IO.File]::WriteAllText($fixture.Updater, $committed, [Text.UTF8Encoding]::new($false))
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track updater')
    [IO.File]::WriteAllText($fixture.Updater, $current, [Text.UTF8Encoding]::new($false))

    return $fixture
}

function Get-PluriBotTestEngineTrustLines {
    param([Parameter(Mandatory=$true)]$Identity)

    # Engine-file lines trusting a package's engine for its mission, with the vendor lock that the mission's first run writes.
    return "### engine_trust.$($Identity.Version): $($Identity.EngineSha256)`r`n### mission_engines.$($Identity.MissionId): $($Identity.Version)`r`n### mission_vendor.$($Identity.MissionId): $($Identity.EngineVendor)`r`n"
}

function Get-PluriBotTestReleaseTrustLines {
    param([Parameter(Mandatory=$true)]$Identity)

    # Engine-file lines recording a DLSS package as a verified release.
    return "### release_trust.$($Identity.Version)-$($Identity.MissionVersion): $($Identity.PublishedSha256)`r`n"
}

# The mission's instruction files laid out for one launch, as the package writes them.
function Get-PluriBotTestPromptSections {
    param([Parameter(Mandatory=$true)][string]$PromptDirectory, [Parameter(Mandatory=$true)][string]$PromptId)

    return Get-PluriBotPromptSections -PromptDirectory $PromptDirectory -PromptId $PromptId -Files (Get-PluriBotTestMissionFiles)
}

function Get-PluriBotTestSectionPath {
    param([Parameter(Mandatory=$true)]$Sections, [Parameter(Mandatory=$true)][string]$Name)

    return @($Sections.Files | Where-Object { $_.Name -ceq $Name })[0].Path
}

# Every instruction file of the fixture mission, as an agent saw it under its own name. The expected bytes come from the fixture on disk, so
# that an engine which gives a file another file's text fails.
function Assert-PluriBotCapturedInstructionFiles {
    param([Parameter(Mandatory=$true)][string]$CapturePath)

    foreach ($source in @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'fixtures\keyed-mission') -Filter 'INSTRUCTIONS.*.md' -File)) {
        $name = $source.Name.Substring('INSTRUCTIONS.'.Length)
        $captured = Join-Path $CapturePath $name
        Assert-PluriBotTrue (Test-Path -LiteralPath $captured -PathType Leaf) "The agent did not see the instruction file $name."
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($captured)) -Right ([IO.File]::ReadAllBytes($source.FullName))) "The instruction file $name differs from its mission file."
    }
}

function New-PluriBotSnapshotFixture {
    param([string]$Name)

    # The scratch root is outside any Git work tree, so the fixture game directory takes the non-Git snapshot path.
    $root = Join-Path $script:ScratchRoot $Name
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game, (Join-Path $game 'sub'), (Join-Path $game 'gonedir') | Out-Null
    foreach ($relative in @('a.txt', 'gone.txt', 'sub/b.txt', 'gonedir/x.txt')) {
        [IO.File]::WriteAllText((Join-Path $game $relative), "base`r`n", [Text.UTF8Encoding]::new($false))
    }

    return [pscustomobject]@{
        Root = $root
        Game = $game
        Updater = Join-Path $game 'DLSS5-Bot.cmd'
        Notes = Join-Path $game 'DLSS5-Bot.md'
        Backup = Join-Path $game 'DLSS5-Bot.cmd.bkp'
        LocalAppData = Join-Path $root 'localappdata'
    }
}

Invoke-PluriBotCase 'user-facing text names the package by the file name its mission declares' {
    $text = [IO.File]::ReadAllText($UpdaterPath, [Text.UTF8Encoding]::new($false, $true))
    $retired = @([regex]::Matches($text, '\bDLSS ?5 ?(?i:adder|updater)\b'))
    Assert-PluriBotEqual $retired.Count 0 'Updater text still uses a retired product-name variant.'
    Assert-PluriBotTrue $text.Contains('Write-Host (Get-PluriBotDisplayName)') 'Updater banner does not use the display name.'
    Assert-PluriBotTrue $text.Contains("Replace('TITLE_PLACEHOLDER', [Security.SecurityElement]::Escape((Get-PluriBotDisplayName)))") 'Toast title does not use the display name.'
    # The display name is the stem of the declared file name, read from the running file itself before its identity is known.
    $saved = @($script:PluriBotExecutingIdentity, $script:PluriBotFallbackDisplayName)
    try {
        $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($UpdaterPath))
        Assert-PluriBotEqual (Get-PluriBotDisplayName) 'DLSS5-Bot' 'The DLSS package does not show its declared name.'
        $script:PluriBotExecutingIdentity = $null
        $script:PluriBotFallbackDisplayName = $null
        Assert-PluriBotEqual (Get-PluriBotDisplayName) 'DLSS5-Bot' 'The DLSS package does not show its declared name before its identity is read.'
    }
    finally { $script:PluriBotExecutingIdentity = $saved[0]; $script:PluriBotFallbackDisplayName = $saved[1] }
}

Invoke-PluriBotCase 'notes canonical round trip' {
    $source = New-PluriBotCanonicalNotes
    $notes = ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    $actual = ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $script:KnownOrder
    Assert-PluriBotEqual $actual $source 'Canonical notes changed.'
}

Invoke-PluriBotCase 'notes empty value' {
    $source = "$script:GameBeginMarker`r`n### schema_version: 1`r`n### status: `r`n$script:GameEndMarker`r`n"
    $notes = ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotEqual $notes['status'] '' 'Empty value did not round trip.'
}

Invoke-PluriBotCase 'notes colon in value' {
    $source = "$script:GameBeginMarker`r`n### status: source:detail`r`n$script:GameEndMarker`r`n"
    $notes = ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotEqual $notes['status'] 'source:detail' 'Colon was not retained.'
}

Invoke-PluriBotCase 'notes unknown key order' {
    $notes = [ordered]@{ 'future-z' = 'z'; schema_version = '1'; 'future-a' = 'a'; status = 'ready' }
    $actual = ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $script:KnownOrder
    $expected = "$script:GameBeginMarker`r`n### schema_version: 1`r`n### status: ready`r`n### future-z: z`r`n### future-a: a`r`n$script:GameEndMarker`r`n"
    Assert-PluriBotEqual $actual $expected 'Unknown keys changed relative order.'
}

Invoke-PluriBotCase 'game dynamic records use canonical order' {
    $notes = [ordered]@{
        'future-key' = 'future'
        recommended_game_settings = 'settings'
        'target_display.tv.role' = 'secondary'
        last_result = 'done'
        'target_display.desk.alias' = 'Desk'
        game_quirks = 'quirks'
    }
    $actual = ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder
    $expected = "$script:GameBeginMarker`r`n### game_quirks: quirks`r`n### target_display.tv.role: secondary`r`n### target_display.desk.alias: Desk`r`n### recommended_game_settings: settings`r`n### last_result: done`r`n### future-key: future`r`n$script:GameEndMarker`r`n"
    Assert-PluriBotEqual $actual $expected 'Game dynamic records were not serialized at their canonical position.'
}

Invoke-PluriBotCase 'machine dynamic records use canonical order' {
    $notes = [ordered]@{
        'future-key' = 'future'
        'migration.v17.state' = 'snapshot-ready'
        'bootstrap_checksum.17' = ('a' * 64)
        'display.tv.alias' = 'TV'
        bootstrap_highest_version_seen = '17'
        display_topology_evidence = 'verified'
        'display.desk.alias' = 'Desk'
        schema_version = '1'
    }
    # From v53 the machine notes order holds no hardware, display or migration.v17 keys; those still present keep their relative order.
    $actual = ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker -KnownOrder $MachineNotesOrder
    $expected = "$MachineNotesBeginMarker`r`n### schema_version: 1`r`n### bootstrap_highest_version_seen: 17`r`n### bootstrap_checksum.17: $('a' * 64)`r`n### future-key: future`r`n### migration.v17.state: snapshot-ready`r`n### display.tv.alias: TV`r`n### display_topology_evidence: verified`r`n### display.desk.alias: Desk`r`n$MachineNotesEndMarker`r`n"
    Assert-PluriBotEqual $actual $expected 'Machine dynamic records were not serialized at their canonical positions.'
    # The display records keep their canonical position in the engine file, after the trust records and the hardware facts; the v1 trust
    # records come first, and the legacy ones a store may still hold keep their place after them.
    $engine = [ordered]@{ 'display.tv.alias' = 'TV'; 'release_trust.17-1' = ('c' * 64); 'mission_engines.dlss5' = '17'; 'engine_trust.17' = ('d' * 64); 'bootstrap_engine_checksum.17' = ('b' * 64); display_topology_evidence = 'verified'; 'bootstrap_checksum.17' = ('a' * 64); schema_version = '1'; 'future-key' = 'future' }
    $actual = ConvertTo-PluriBotNotesDocument -Notes $engine -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker -KnownOrder $EngineFileOrder
    $expected = "$EngineBeginMarker`r`n### schema_version: 1`r`n### engine_trust.17: $('d' * 64)`r`n### release_trust.17-1: $('c' * 64)`r`n### mission_engines.dlss5: 17`r`n### bootstrap_checksum.17: $('a' * 64)`r`n### bootstrap_engine_checksum.17: $('b' * 64)`r`n### display_topology_evidence: verified`r`n### display.tv.alias: TV`r`n### future-key: future`r`n$EngineEndMarker`r`n"
    Assert-PluriBotEqual $actual $expected 'Engine file dynamic records were not serialized at their canonical positions.'
}

Invoke-PluriBotCase 'notes duplicate key rejected' {
    $source = "$script:GameBeginMarker`r`n### status: first`r`n### status: second`r`n$script:GameEndMarker`r`n"
    Assert-PluriBotThrows { ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker } ([IO.InvalidDataException]) 'Duplicate key accepted.' 'Duplicate notes key: status'
}

Invoke-PluriBotCase 'notes malformed marker rejected' {
    $source = "$script:GameBeginMarker`r`n### status: ready`r`n"
    Assert-PluriBotThrows { ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker } ([IO.InvalidDataException]) 'Missing end marker accepted.' 'Notes markers are missing, duplicated, or reversed.'
}

Invoke-PluriBotCase 'notes reversed markers rejected' {
    $source = "$script:GameEndMarker`r`n### status: ready`r`n$script:GameBeginMarker`r`n"
    Assert-PluriBotThrows { ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker } ([IO.InvalidDataException]) 'Reversed markers accepted.' 'Notes markers are missing, duplicated, or reversed.'
}

Invoke-PluriBotCase 'notes illegal body line rejected' {
    $source = "$script:GameBeginMarker`r`nnot a record`r`n$script:GameEndMarker`r`n"
    Assert-PluriBotThrows { ConvertFrom-PluriBotNotesDocument -Text $source -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker } ([IO.InvalidDataException]) 'Illegal body line accepted.' 'Illegal notes record: not a record'
}

Invoke-PluriBotCase 'notes multiline value rejected' {
    $notes = [ordered]@{ status = "first`r`nsecond" }
    Assert-PluriBotThrows { ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $script:KnownOrder } ([IO.InvalidDataException]) 'Multiline value accepted.' 'Illegal notes key or multiline value: status'
}

Invoke-PluriBotCase 'notes invalid utf8 rejected' {
    $path = Join-Path $script:ScratchRoot 'invalid-utf8.md'
    [IO.File]::WriteAllBytes($path, [byte[]](0xC3, 0x28))
    Assert-PluriBotThrows { Read-PluriBotNotesFile -Path $path -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker } ([IO.InvalidDataException]) 'Invalid UTF-8 accepted.' 'Notes file is not valid UTF-8: '
}

Invoke-PluriBotCase 'atomic notes readback' {
    $path = Join-Path $script:ScratchRoot 'atomic.md'
    $notes = [ordered]@{ schema_version = '1'; status = 'ready' }
    Write-PluriBotNotesFileAtomically -Path $path -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $script:KnownOrder
    $actual = Read-PluriBotNotesFile -Path $path -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotEqual $actual['status'] 'ready' 'Atomic readback changed value.'
}

Invoke-PluriBotCase 'atomic failure preserves original and candidate' {
    $path = Join-Path $script:ScratchRoot 'locked.md'
    $original = "$script:GameBeginMarker`r`n### status: original`r`n$script:GameEndMarker`r`n"
    [IO.File]::WriteAllText($path, $original, [Text.UTF8Encoding]::new($false))
    $lock = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
    $caught = $null
    try {
        $notes = [ordered]@{ status = 'replacement' }
        try {
            Write-PluriBotNotesFileAtomically -Path $path -Notes $notes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $script:KnownOrder
        }
        catch {
            $caught = $_.Exception
        }
    }
    finally {
        $lock.Dispose()
    }
    Assert-PluriBotTrue ($caught -is [IO.IOException]) 'Atomic replacement did not throw IOException.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText($path)) $original 'Original changed after failed replacement.'
    $candidatePath = [string]$caught.Data['CandidatePath']
    Assert-PluriBotTrue (-not [string]::IsNullOrWhiteSpace($candidatePath)) 'Candidate path was not reported.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $candidatePath) 'Failed candidate was not retained.'
}

Invoke-PluriBotCase 'atomic post replace failure restores original and candidate' {
    $destination = Join-Path $script:ScratchRoot 'post-replace.md'
    $original = [Text.UTF8Encoding]::new($false).GetBytes("original`r`n")
    $replacement = [Text.UTF8Encoding]::new($false).GetBytes("replacement`r`n")
    [IO.File]::WriteAllBytes($destination, $original)
    $realRead = ${function:Read-PluriBotGuardedBytes}
    $postReplaceTarget = $destination
    # Command lookup is dynamic, so this shadow is what Invoke-PluriBotAtomicReplacement calls; only its limited post-replace readback is corrupted.
    function Read-PluriBotGuardedBytes {
        param([string]$Path, [long]$Limit, [switch]$GamePath, [switch]$AllowAtomicReplacement)

        if ($PSBoundParameters.ContainsKey('Limit') -and [string]::Equals([IO.Path]::GetFullPath($Path), $postReplaceTarget, [StringComparison]::OrdinalIgnoreCase)) { return ,[byte[]](0x21) }

        return & $realRead @PSBoundParameters
    }
    $caught = $null
    try {
        Invoke-PluriBotAtomicReplacement -Path $destination -Bytes $replacement
    }
    catch {
        $caught = $_.Exception
    }
    Assert-PluriBotTrue ($caught -is [IO.IOException]) 'Post-replace verification did not throw IOException.'
    Assert-PluriBotEqual $caught.InnerException.Message 'Replacement readback mismatch.' 'Failure did not come from the post-replace readback.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($destination)) -Right $original) 'Original bytes were not restored.'
    $reportedCandidate = [string]$caught.Data['CandidatePath']
    Assert-PluriBotTrue (Test-Path -LiteralPath $reportedCandidate -PathType Leaf) 'Failed new bytes were not retained.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($reportedCandidate)) -Right $replacement) 'Retained failed candidate bytes changed.'
}

Invoke-PluriBotCase 'git no repository' {
    $root = Join-Path ([IO.Path]::GetTempPath()) ('dlss5-no-git-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force $root | Out-Null
    try {
        $result = Get-PluriBotGitProtection -GameDirectory $root -UpdaterPath (Join-Path $root 'DLSS5-Bot.cmd') -GameNotesPath (Join-Path $root 'DLSS5-Bot.md') -BackupPath (Join-Path $root 'DLSS5-Bot.cmd.bkp')
        Assert-PluriBotEqual $result.IsRepository $false 'No-repository state was misclassified.'
        Assert-PluriBotEqual $result.ShouldAbort $false 'No-repository state aborted.'
    }
    finally {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PluriBotCase 'git dirt outside game ignored' {
    $fixture = New-PluriBotGitFixture 'outside-dirty'
    [IO.File]::AppendAllText((Join-Path $fixture.Root 'outside.txt'), "dirty`r`n")
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $false 'Dirt outside game directory blocked startup.'
}

Invoke-PluriBotCase 'git untracked special files allowed' {
    $fixture = New-PluriBotGitFixture 'special-untracked'
    foreach ($path in @($fixture.Updater, $fixture.Notes, $fixture.Backup)) {
        [IO.File]::WriteAllText($path, "untracked`r`n")
    }
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $false 'Allowed untracked special files blocked startup.'
    Assert-PluriBotEqual $result.IsUpdaterTracked $false 'Untracked updater reported tracked.'
}

Invoke-PluriBotCase 'git untracked specials allowed below spaced parent path' {
    $fixture = New-PluriBotGitFixture -Name 'spaced-game' -GameName 'Game With Spaces'
    foreach ($path in @($fixture.Updater, $fixture.Notes, $fixture.Backup)) {
        [IO.File]::WriteAllText($path, "untracked`r`n")
    }
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $false 'Quoted allowed untracked paths blocked startup.'
}

Invoke-PluriBotCase 'git tracked updater modification blocked' {
    $fixture = New-PluriBotTrackedUpdaterFixture 'updater-modified'
    $result = Invoke-PluriBotWithLocalAppData -Path (Join-Path $fixture.Root 'LocalAppData') -Action {
        Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    }
    Assert-PluriBotEqual $result.ShouldAbort $true 'Untrusted tracked updater modification was allowed.'
}

Invoke-PluriBotCase 'git tracked updater trusted self-update allowed' {
    $fixture = New-PluriBotTrackedUpdaterFixture 'updater-trusted'
    $localAppData = Join-Path $fixture.Root 'LocalAppData'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    $machinePath = Join-Path $localAppData 'Pluri-Bot/engine/ENGINE.md'
    New-Item -ItemType Directory -Force (Split-Path -Parent $machinePath) | Out-Null
    $trusted = "$EngineBeginMarker`r`n### schema_version: 1`r`n$(Get-PluriBotTestReleaseTrustLines $identity)$(Get-PluriBotTestEngineTrustLines $identity)$EngineEndMarker`r`n"
    [IO.File]::WriteAllText($machinePath, $trusted, [Text.UTF8Encoding]::new($false))
    $result = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
        Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    }
    Assert-PluriBotEqual $result.ShouldAbort $false 'Trusted unstaged updater modification was blocked.'
    Assert-PluriBotTrue ($result.IsRepository -and $result.IsUpdaterTracked) 'Trusted self-update fixture was not a tracked updater in a repository.'
    Assert-PluriBotEqual @($result.BlockingEntries).Count 0 'Trusted self-update left blocking entries.'
}

Invoke-PluriBotCase 'updater gate backs up only an untracked updater' {
    function Get-GateFor([string]$Path) {
        $local = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($Path))
        $local | Add-Member -NotePropertyName Path -NotePropertyValue $Path
        $notes = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        $notes["release_trust.$($local.Version)-$($local.MissionVersion)"] = $local.Sha256

        return Get-PluriBotUpdaterGitGate -Local $local -Trust (Get-PluriBotTrustMap $notes)
    }

    $modified = New-PluriBotTrackedUpdaterFixture 'gate-trusted-modified'
    $gate = Get-GateFor $modified.Updater
    Assert-PluriBotTrue ($gate.Tracked -and -not $gate.Backup) 'Tracked updater with a trusted unstaged modification requested a backup.'

    [void](Invoke-PluriBotGit -Repository $modified.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $modified.Root commit -m 'test: commit trusted update')
    $gate = Get-GateFor $modified.Updater
    Assert-PluriBotTrue ($gate.Tracked -and -not $gate.Backup) 'Clean tracked updater requested a backup.'

    $untracked = New-PluriBotGitFixture 'gate-untracked'
    [IO.File]::Copy($UpdaterPath, $untracked.Updater)
    $gate = Get-GateFor $untracked.Updater
    Assert-PluriBotTrue (-not $gate.Tracked -and $gate.Backup) 'Untracked updater did not request a backup.'

    # A .bkp that Git tracks beside an untracked updater: the update leaves the .bkp alone, and the gate reports it as tracked, so Take
    # and Merge refuse to keep an edit there.
    [IO.File]::Copy($UpdaterPath, ($untracked.Updater + '.bkp'))
    [void](Invoke-PluriBotGit -Repository $untracked.Root add -- 'Game/DLSS5-Bot.cmd.bkp')
    [void](Invoke-PluriBotGit -Repository $untracked.Root commit -m 'test: track the backup')
    $gate = Get-GateFor $untracked.Updater
    Assert-PluriBotTrue (-not $gate.Tracked -and -not $gate.Backup -and $gate.BackupTracked) "Untracked updater beside a tracked .bkp did not report Backup false and BackupTracked true: Backup $($gate.Backup), BackupTracked $($gate.BackupTracked)."

    $noGit = Join-Path ([IO.Path]::GetTempPath()) ('dlss5-gate-no-git-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force $noGit | Out-Null
    try {
        [IO.File]::Copy($UpdaterPath, (Join-Path $noGit 'DLSS5-Bot.cmd'))
        $gate = Get-GateFor (Join-Path $noGit 'DLSS5-Bot.cmd')
        Assert-PluriBotTrue ($gate.State -ceq 'no-git' -and $gate.Backup) 'Updater outside Git did not request a backup.'
    }
    finally {
        Remove-Item -LiteralPath $noGit -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PluriBotCase 'git tracked notes modification blocked' {
    $fixture = New-PluriBotGitFixture 'notes-modified'
    [IO.File]::WriteAllText($fixture.Notes, "tracked`r`n")
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.md')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track notes')
    [IO.File]::AppendAllText($fixture.Notes, "dirty`r`n")
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Tracked notes modification was allowed.'
}

Invoke-PluriBotCase 'git tracked backup modification blocked' {
    $fixture = New-PluriBotGitFixture 'backup-modified'
    [IO.File]::WriteAllText($fixture.Backup, "tracked`r`n")
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd.bkp')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track backup')
    [IO.File]::AppendAllText($fixture.Backup, "dirty`r`n")
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Tracked backup modification was allowed.'
}

Invoke-PluriBotCase 'git unrelated tracked modification blocked' {
    $fixture = New-PluriBotGitFixture 'other-modified'
    [IO.File]::AppendAllText((Join-Path $fixture.Game 'base.txt'), "dirty`r`n")
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Unrelated tracked modification was allowed.'
}

Invoke-PluriBotCase 'git unrelated untracked file blocked' {
    $fixture = New-PluriBotGitFixture 'other-untracked'
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'other.tmp'), "dirty`r`n")
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Unrelated untracked file was allowed.'
}

Invoke-PluriBotCase 'git staged game change blocked' {
    $fixture = New-PluriBotGitFixture 'staged-change'
    [IO.File]::AppendAllText((Join-Path $fixture.Game 'base.txt'), "staged`r`n")
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/base.txt')
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Staged game change was allowed.'
}

Invoke-PluriBotCase 'git deleted game file blocked' {
    $fixture = New-PluriBotGitFixture 'deleted-change'
    Remove-Item -LiteralPath (Join-Path $fixture.Game 'base.txt') -Force
    $result = Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup
    Assert-PluriBotEqual $result.ShouldAbort $true 'Deleted tracked file was allowed.'
}

Invoke-PluriBotCase 'git conflict status classifier blocks' {
    $allowed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    [void]$allowed.Add('Game/DLSS5-Bot.cmd')
    $porcelain = "UU Game/base.txt`0?? Game/DLSS5-Bot.cmd`0"
    $blocking = @(Get-PluriBotGitBlockingEntriesFromPorcelainZ -Porcelain $porcelain -AllowedUntrackedPaths $allowed)
    Assert-PluriBotEqual $blocking.Count 1 'Conflict classifier did not return one blocker.'
    Assert-PluriBotEqual $blocking[0] 'UU Game/base.txt' 'Conflict classifier returned wrong blocker.'
}

Invoke-PluriBotCase 'session changes report stray game file' {
    $fixture = New-PluriBotGitFixture 'session-stray'
    foreach ($path in @($fixture.Updater, $fixture.Backup)) {
        [IO.File]::WriteAllText($path, "untracked`r`n")
    }
    [IO.File]::WriteAllText((Join-Path $fixture.Game '2026-08-15'), "stray`r`n")
    $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater
    Assert-PluriBotEqual $report.state 'ok' 'Session changes did not report ok.'
    Assert-PluriBotEqual @($report.entries).Count 1 'Session changes did not report exactly the stray file.'
    Assert-PluriBotEqual @($report.entries)[0] '?? Game/2026-08-15' 'Session changes reported the wrong stray entry.'
}

Invoke-PluriBotCase 'session changes report tracked installation change' {
    $fixture = New-PluriBotGitFixture 'session-tracked'
    [IO.File]::AppendAllText((Join-Path $fixture.Game 'base.txt'), "installed`r`n")
    $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater
    Assert-PluriBotEqual @($report.entries).Count 1 'Session changes did not report exactly the tracked change.'
    Assert-PluriBotEqual @($report.entries)[0] ' M Game/base.txt' 'Session changes reported the wrong tracked entry.'
}

Invoke-PluriBotCase 'session changes exclude game notes and updater exceptions' {
    $fixture = New-PluriBotGitFixture 'session-notes'
    [IO.File]::WriteAllText($fixture.Notes, "notes`r`n")
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.md')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: notes')
    [IO.File]::AppendAllText($fixture.Notes, "session`r`n")
    foreach ($path in @($fixture.Updater, $fixture.Backup)) {
        [IO.File]::WriteAllText($path, "untracked`r`n")
    }
    $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater
    Assert-PluriBotEqual $report.state 'ok' 'Clean session changes did not report ok.'
    Assert-PluriBotEqual @($report.entries).Count 0 'Expected session notes or updater exceptions were reported.'
}

Invoke-PluriBotCase 'session changes outside git unavailable' {
    $game = Join-Path $script:ScratchRoot 'session-no-git'
    New-Item -ItemType Directory -Force $game | Out-Null
    $report = Get-PluriBotSessionChanges -UpdaterPath (Join-Path $game 'DLSS5-Bot.cmd')
    Assert-PluriBotEqual $report.state 'unavailable' 'Non-Git session changes did not report unavailable.'
    Assert-PluriBotEqual $report.reason 'not-a-git-repository' 'Non-Git session changes reported the wrong reason.'
    Assert-PluriBotEqual @($report.entries).Count 0 'Non-Git session changes reported entries.'
}

Invoke-PluriBotCase 'session changes report prints one compact json line' {
    $fixture = New-PluriBotGitFixture 'session-json'
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'stray.txt'), "stray`r`n")
    $writer = [IO.StringWriter]::new()
    $priorOut = [Console]::Out
    try {
        [Console]::SetOut($writer)
        $code = Invoke-PluriBotSessionChangesReport -UpdaterPath $fixture.Updater
    }
    finally {
        [Console]::SetOut($priorOut)
    }
    Assert-PluriBotEqual $code 0 'Session changes report returned a failure code.'
    Assert-PluriBotEqual $writer.ToString() ('{"schema_version":1,"state":"ok","reason":"","entries":["?? Game/stray.txt"]}' + "`r`n") 'Session changes report printed the wrong JSON line.'
}

Invoke-PluriBotCase 'game-local updater argument resolves only the current directory updater' {
    $fixture = New-PluriBotGitFixture 'session-resolve'
    Push-Location -LiteralPath $fixture.Game
    try {
        Assert-PluriBotEqual (Resolve-PluriBotGameLocalUpdaterArgument $fixture.Updater) ([IO.Path]::GetFullPath($fixture.Updater)) 'Current-directory updater path was rejected.'
        Assert-PluriBotEqual (Resolve-PluriBotGameLocalUpdaterArgument $fixture.Updater.ToUpperInvariant()) ([IO.Path]::GetFullPath($fixture.Updater.ToUpperInvariant())) 'Case-variant updater path was rejected.'
        Assert-PluriBotTrue ($null -eq (Resolve-PluriBotGameLocalUpdaterArgument 'DLSS5-Bot.cmd')) 'Relative updater path was accepted.'
        Assert-PluriBotTrue ($null -eq (Resolve-PluriBotGameLocalUpdaterArgument (Join-Path $fixture.Root 'DLSS5-Bot.cmd'))) 'Updater outside the current directory was accepted.'
        Assert-PluriBotTrue ($null -eq (Resolve-PluriBotGameLocalUpdaterArgument (Join-Path $fixture.Game 'DLSS5-ADDER.cmd'))) 'A path in the current directory under another name was accepted.'
        Assert-PluriBotTrue ($null -eq (Resolve-PluriBotGameLocalUpdaterArgument '')) 'Empty updater path was accepted.'
    }
    finally {
        Pop-Location
    }
}

Invoke-PluriBotCase 'internal session changes rejects invalid arguments' {
    $fixture = New-PluriBotGitFixture 'session-dispatch'
    Push-Location -LiteralPath $fixture.Game
    try {
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 'DLSS5-Bot.cmd' -Argument2 '' -ExtraArgument '') 2 'Relative updater path was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 (Join-Path $fixture.Root 'DLSS5-Bot.cmd') -Argument2 '' -ExtraArgument '') 2 'Updater outside the current directory was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 $fixture.Updater -Argument2 'extra' -ExtraArgument '') 2 'Noncanonical snapshot ID was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 $fixture.Updater -Argument2 '' -ExtraArgument 'extra') 2 'Extra argument was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-adopt-bootstrap' -Argument1 'DLSS5-Bot.cmd' -Argument2 ('0' * 64) -ExtraArgument '') 2 'Adoption accepted a relative updater path.'
        $writer = [IO.StringWriter]::new()
        $priorOut = [Console]::Out
        try {
            [Console]::SetOut($writer)
            $code = Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 $fixture.Updater -Argument2 '' -ExtraArgument ''
        }
        finally {
            [Console]::SetOut($priorOut)
        }
        Assert-PluriBotEqual $code 0 'Valid session changes invocation did not succeed.'
        Assert-PluriBotTrue $writer.ToString().StartsWith('{"schema_version":1,"state":"ok"', [StringComparison]::Ordinal) 'Valid session changes invocation printed no report.'
    }
    finally {
        Pop-Location
    }
}

Invoke-PluriBotCase 'session snapshot reports added modified and deleted entries' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-changes'
    New-Item -ItemType Directory -Force (Join-Path $fixture.Game 'swap') | Out-Null
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'swap/c.txt'), "base`r`n")
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'flip.txt'), "base`r`n")
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater, $fixture.Notes, $fixture.Backup) -IsRepository $false
        Assert-PluriBotEqual $snapshot.Status 'captured' 'Non-Git session snapshot was not captured.'
        Assert-PluriBotTrue (Test-PluriBotCanonicalToken $snapshot.Id) 'Session snapshot ID is not a canonical token.'
        Assert-PluriBotTrue (Test-Path -LiteralPath (Get-PluriBotSessionSnapshotPath $snapshot.Id) -PathType Leaf) 'Session snapshot file was not published.'
        [IO.File]::AppendAllText((Join-Path $fixture.Game 'a.txt'), "installed`r`n")
        [IO.File]::SetLastWriteTimeUtc((Join-Path $fixture.Game 'sub/b.txt'), [DateTime]::new(2001, 1, 1, 0, 0, 0, [DateTimeKind]::Utc))
        [IO.File]::WriteAllText((Join-Path $fixture.Game 'new.txt'), "new`r`n")
        New-Item -ItemType Directory -Force (Join-Path $fixture.Game 'newdir') | Out-Null
        [IO.File]::WriteAllText((Join-Path $fixture.Game 'newdir/inner.txt'), "new`r`n")
        Remove-Item -LiteralPath (Join-Path $fixture.Game 'gone.txt') -Force
        Remove-Item -LiteralPath (Join-Path $fixture.Game 'gonedir') -Recurse -Force
        Remove-Item -LiteralPath (Join-Path $fixture.Game 'swap') -Recurse -Force
        [IO.File]::WriteAllText((Join-Path $fixture.Game 'swap'), "file`r`n")
        Remove-Item -LiteralPath (Join-Path $fixture.Game 'flip.txt') -Force
        New-Item -ItemType Directory -Force (Join-Path $fixture.Game 'flip.txt') | Out-Null
        [IO.File]::WriteAllText((Join-Path $fixture.Game 'flip.txt/inner.txt'), "new`r`n")
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $snapshot.Id
        Assert-PluriBotEqual $report.state 'ok' 'Snapshot session changes did not report ok.'
        Assert-PluriBotEqual (@($report.entries) -join '|') ' M a.txt| M flip.txt/| D gone.txt| D gonedir/|?? new.txt|?? newdir/| M sub/b.txt| M swap' 'Snapshot session changes reported the wrong entries.'
    }
}

Invoke-PluriBotCase 'session snapshot excludes game notes and updater exceptions' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-exclusions'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        foreach ($path in @($fixture.Updater, $fixture.Notes)) { [IO.File]::WriteAllText($path, "startup`r`n") }
        $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater, $fixture.Notes, $fixture.Backup) -IsRepository $false
        foreach ($path in @($fixture.Updater, $fixture.Notes, $fixture.Backup)) { [IO.File]::WriteAllText($path, "session output`r`n") }
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $snapshot.Id
        Assert-PluriBotEqual $report.state 'ok' 'Snapshot session changes did not report ok.'
        Assert-PluriBotEqual @($report.entries).Count 0 'Game notes or updater exceptions were reported as session changes.'
    }
}

Invoke-PluriBotCase 'session snapshot records links without following them' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-links'
    $outside = Join-Path $fixture.Root 'outside'
    New-Item -ItemType Directory -Force $outside | Out-Null
    [IO.File]::WriteAllText((Join-Path $outside 'inner.txt'), "outside`r`n")
    New-Item -ItemType Junction -Path (Join-Path $fixture.Game 'linked') -Target $outside | Out-Null
    $listing = Get-PluriBotGameDirectoryListing -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater)
    Assert-PluriBotEqual $listing['linked'].Kind 'link' 'Junction was not recorded as a link.'
    Assert-PluriBotEqual $listing.ContainsKey('linked/inner.txt') $false 'Snapshot listing followed a junction.'
    Assert-PluriBotEqual $listing['sub'].Kind 'dir' 'Directory was not recorded as a directory.'
    Assert-PluriBotEqual $listing['sub/b.txt'].Length 6L 'File length was not recorded.'
}

Invoke-PluriBotCase 'session snapshot capture failures and git directories publish nothing' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-failures'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $excluded = @($fixture.Updater, $fixture.Notes, $fixture.Backup)
        $large = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths $excluded -IsRepository $false -EntryLimit 2
        Assert-PluriBotTrue $large.Status.StartsWith('failed: too-large: ', [StringComparison]::Ordinal) "Over-limit snapshot reported the wrong status: $($large.Status)"
        Assert-PluriBotEqual $large.Id '' 'Over-limit snapshot returned an ID.'
        $missing = Initialize-PluriBotSessionSnapshot -GameDirectory (Join-Path $fixture.Root 'absent') -ExcludedPaths $excluded -IsRepository $false
        Assert-PluriBotTrue $missing.Status.StartsWith('failed: capture-failed: ', [StringComparison]::Ordinal) "Failed listing reported the wrong status: $($missing.Status)"
        Assert-PluriBotEqual $missing.Id '' 'Failed listing returned an ID.'
        $git = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths $excluded -IsRepository $true
        Assert-PluriBotEqual $git.Status 'not-applicable' 'Git game directory took a session snapshot.'
        Assert-PluriBotEqual $git.Id '' 'Git game directory returned a snapshot ID.'
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath (Get-PluriBotStorePath 'snapshots') -Force).Count 0 'A failed or skipped snapshot left a file behind.'
        Remove-Item -LiteralPath (Get-PluriBotStorePath 'snapshots') -Force
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'snapshots'), 'not a directory')
        $priorError = [Console]::Error
        try {
            [Console]::SetError([IO.StringWriter]::new())
            $gitWithBrokenStore = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths $excluded -IsRepository $true
        }
        finally {
            [Console]::SetError($priorError)
        }
        Assert-PluriBotEqual $gitWithBrokenStore.Status 'not-applicable' 'A snapshot store failure changed the Git launch status.'
        Assert-PluriBotThrows { Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths $excluded -IsRepository $false } ([IO.InvalidDataException]) 'A non-Git snapshot was reported captured without a usable store.' 'Guarded path has an unexpected type: '
    }
}

Invoke-PluriBotCase 'session changes report missing invalid and foreign snapshots' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-invalid'
    $other = New-PluriBotSnapshotFixture 'snapshot-invalid-other'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $excluded = @($fixture.Updater, $fixture.Notes, $fixture.Backup)
        $absentId = 'a' * 32
        Assert-PluriBotEqual (Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $absentId).reason 'snapshot-missing' 'Absent snapshot was not reported as missing.'
        $foreign = Initialize-PluriBotSessionSnapshot -GameDirectory $other.Game -ExcludedPaths @($other.Updater) -IsRepository $false
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $foreign.Id
        Assert-PluriBotEqual $report.state 'unavailable' 'Foreign snapshot was compared.'
        Assert-PluriBotEqual $report.reason 'snapshot-invalid' 'Foreign snapshot was not reported as invalid.'
        $own = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths $excluded -IsRepository $false
        [IO.File]::WriteAllText((Get-PluriBotSessionSnapshotPath $own.Id), "{broken`r`n")
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $own.Id
        Assert-PluriBotEqual $report.reason 'snapshot-invalid' 'Malformed snapshot was not reported as invalid.'
        Assert-PluriBotEqual @($report.entries).Count 0 'Invalid snapshot reported entries.'
        $directoryId = 'e' * 32
        New-Item -ItemType Directory -Force (Get-PluriBotSessionSnapshotPath $directoryId) | Out-Null
        Assert-PluriBotEqual (Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $directoryId).reason 'snapshot-invalid' 'A directory at the snapshot path was not reported as invalid.'
    }
}

Invoke-PluriBotCase 'session snapshot parser rejects malformed entries' {
    $id = 'b' * 32
    $prefix = '{"schema_version":1,"snapshot_id":"' + $id + '","game_directory":"C:\\Games\\Fixture","created_at":"2026-10-01T00:00:00.0000000Z","entries":['
    $valid = '{"path":"a.txt","kind":"file","length":1,"last_write_ticks":2}'
    $parsed = ConvertFrom-PluriBotSessionSnapshotBytes -Bytes ([Text.Encoding]::UTF8.GetBytes($prefix + $valid + ']}')) -SnapshotId $id
    Assert-PluriBotEqual $parsed.Entries['a.txt'].Ticks 2L 'Valid snapshot entry did not parse.'
    $malformed = [ordered]@{
        '{"path":"../a.txt","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"sub/./a.txt","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"/a.txt","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"sub//a.txt","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"sub\\a.txt","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"a.txt:stream","kind":"file","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry path.'
        '{"path":"a.txt","kind":"pipe","length":1,"last_write_ticks":2}' = 'Invalid session snapshot entry kind.'
        '{"path":"a.txt","kind":"file","length":-1,"last_write_ticks":2}' = 'Invalid session snapshot entry number.'
        '{"path":"a.txt","kind":"file","length":1.5,"last_write_ticks":2}' = 'Invalid session snapshot entry number.'
        '{"path":"sub","kind":"dir","length":1,"last_write_ticks":0}' = 'Invalid session snapshot entry kind.'
        '{"path":"a.txt","kind":"file","length":1}' = 'Invalid session snapshot entry fields.'
        '{"path":"a.txt","kind":"file","length":1,"last_write_ticks":2,"extra":0}' = 'Invalid session snapshot entry fields.'
        ($valid + ',' + $valid) = 'Session snapshot entries are out of order.'
        ('{"path":"b.txt","kind":"file","length":1,"last_write_ticks":2},' + $valid) = 'Session snapshot entries are out of order.'
    }
    foreach ($entries in $malformed.Keys) {
        Assert-PluriBotThrows { ConvertFrom-PluriBotSessionSnapshotBytes -Bytes ([Text.Encoding]::UTF8.GetBytes($prefix + $entries + ']}')) -SnapshotId $id } ([FormatException]) "Malformed snapshot entries were accepted: $entries" $malformed[$entries]
    }
    Assert-PluriBotThrows { ConvertFrom-PluriBotSessionSnapshotBytes -Bytes ([Text.Encoding]::UTF8.GetBytes($prefix + $valid + ']}')) -SnapshotId ('c' * 32) } ([FormatException]) 'Snapshot with another ID was accepted.' 'Session snapshot ID mismatch.'
}

Invoke-PluriBotCase 'session snapshot recovery removes only stale and abandoned snapshots' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-recovery'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $root = Get-PluriBotStorePath 'snapshots'
        New-Item -ItemType Directory -Force $root | Out-Null
        $entries = [Collections.Generic.SortedDictionary[string,object]]::new([StringComparer]::Ordinal)
        $staleId = '1' * 32
        $freshId = '2' * 32
        $stamp = [DateTimeOffset]::UtcNow.AddHours(-25).ToString($script:PluriBotTimestampFormat, [Globalization.CultureInfo]::InvariantCulture)
        [IO.File]::WriteAllBytes((Get-PluriBotSessionSnapshotPath $staleId), (ConvertTo-PluriBotSessionSnapshotBytes -SnapshotId $staleId -GameDirectory $fixture.Game -CreatedAt $stamp -Entries $entries))
        [IO.File]::WriteAllBytes((Get-PluriBotSessionSnapshotPath $freshId), (ConvertTo-PluriBotSessionSnapshotBytes -SnapshotId $freshId -GameDirectory $fixture.Game -CreatedAt (Get-PluriBotUtcStamp) -Entries $entries))
        [IO.File]::WriteAllText((Get-PluriBotSessionSnapshotPath ('3' * 32) -Creating), '{partial')
        [IO.File]::WriteAllText((Get-PluriBotSessionSnapshotPath ('4' * 32)), '{broken')
        # Staleness is decided from the header alone, so a stale snapshot with unparsed bad entries is still removed.
        $headerOnlyId = '5' * 32
        [IO.File]::WriteAllText((Get-PluriBotSessionSnapshotPath $headerOnlyId), ('{"schema_version":1,"snapshot_id":"' + $headerOnlyId + '","game_directory":"C:\\Games\\Fixture","created_at":"' + $stamp + '","entries":[1]}'))
        [IO.File]::WriteAllText((Join-Path $root 'other.txt'), 'user file')
        Assert-PluriBotThrows { Invoke-PluriBotSessionSnapshotRecovery } ([InvalidOperationException]) 'Snapshot recovery ran without the bootstrap lock.' 'Session snapshot recovery requires the bootstrap lock.'
        $lock = Enter-PluriBotBootstrapLock
        $priorError = [Console]::Error
        try {
            [Console]::SetError([IO.StringWriter]::new())
            Invoke-PluriBotSessionSnapshotRecovery
        }
        finally {
            [Console]::SetError($priorError)
            Exit-PluriBotBootstrapLock $lock
        }
        $names = @(Get-ChildItem -LiteralPath $root -Force | ForEach-Object Name | Sort-Object -CaseSensitive)
        Assert-PluriBotEqual ($names -join '|') ((@(($freshId + '.json'), (('4' * 32) + '.json'), 'other.txt') | Sort-Object -CaseSensitive) -join '|') 'Snapshot recovery removed the wrong entries.'
    }
}

Invoke-PluriBotCase 'session snapshot removal deletes only its own snapshot' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-removal'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater) -IsRepository $false
        Remove-PluriBotSessionSnapshot -SnapshotId $snapshot.Id
        Assert-PluriBotEqual (Test-Path -LiteralPath (Get-PluriBotSessionSnapshotPath $snapshot.Id)) $false 'Session snapshot was not removed.'
        Remove-PluriBotSessionSnapshot -SnapshotId $snapshot.Id
        $other = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater) -IsRepository $false
        $swapped = 'd' * 32
        [IO.File]::Move((Get-PluriBotSessionSnapshotPath $other.Id), (Get-PluriBotSessionSnapshotPath $swapped))
        Assert-PluriBotThrows { Remove-PluriBotSessionSnapshot -SnapshotId $swapped } ([FormatException]) 'A snapshot carrying another ID was removed.' 'Session snapshot ID mismatch.'
        Assert-PluriBotTrue (Test-Path -LiteralPath (Get-PluriBotSessionSnapshotPath $swapped) -PathType Leaf) 'A snapshot carrying another ID was not retained.'
    }
}

Invoke-PluriBotCase 'internal session changes accepts only a canonical snapshot id' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-dispatch'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater, $fixture.Notes, $fixture.Backup) -IsRepository $false
        [IO.File]::WriteAllText((Join-Path $fixture.Game 'stray.txt'), "stray`r`n")
        Push-Location -LiteralPath $fixture.Game
        try {
            Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 $fixture.Updater -Argument2 $snapshot.Id.ToUpperInvariant() -ExtraArgument '') 2 'Noncanonical snapshot ID was accepted.'
            $writer = [IO.StringWriter]::new()
            $priorOut = [Console]::Out
            try {
                [Console]::SetOut($writer)
                $code = Invoke-PluriBotInternalDispatch -Mode '--internal-session-changes' -Argument1 $fixture.Updater -Argument2 $snapshot.Id -ExtraArgument ''
            }
            finally {
                [Console]::SetOut($priorOut)
            }
            Assert-PluriBotEqual $code 0 'Snapshot session changes invocation did not succeed.'
            Assert-PluriBotEqual $writer.ToString() ('{"schema_version":1,"state":"ok","reason":"","entries":["?? stray.txt"]}' + "`r`n") 'Snapshot session changes printed the wrong JSON line.'
        }
        finally {
            Pop-Location
        }
        $git = New-PluriBotGitFixture 'snapshot-dispatch-git'
        [IO.File]::WriteAllText((Join-Path $git.Game 'stray.txt'), "stray`r`n")
        Assert-PluriBotEqual (@((Get-PluriBotSessionChanges -UpdaterPath $git.Updater).entries) -join '|') '?? Game/stray.txt' 'A Git game directory without a snapshot ID did not report Git status.'
    }
}

Invoke-PluriBotCase 'a snapshot id selects the snapshot comparison in a git directory' {
    $fixture = New-PluriBotSnapshotFixture 'snapshot-id-in-git'
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater, $fixture.Notes, $fixture.Backup) -IsRepository $false
        $git = New-PluriBotGitFixture 'snapshot-id-in-git-repository'
        [IO.File]::WriteAllText((Join-Path $git.Game 'stray.txt'), "stray`r`n")
        $gitReport = Get-PluriBotSessionChanges -UpdaterPath $git.Updater -SnapshotId $snapshot.Id
        Assert-PluriBotEqual $gitReport.reason 'snapshot-invalid' 'A snapshot ID in a Git game directory did not select the snapshot comparison.'
    }
}

Invoke-PluriBotCase 'internal hardware probe rejects invalid arguments' {
    $fixture = New-PluriBotGitFixture 'hardware-dispatch'
    Push-Location -LiteralPath $fixture.Game
    try {
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 'DLSS5-Bot.cmd' -Argument2 '' -ExtraArgument '') 2 'Relative updater path was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 '' -Argument2 '' -ExtraArgument '') 2 'Missing updater path was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 (Join-Path $fixture.Root 'DLSS5-Bot.cmd') -Argument2 '' -ExtraArgument '') 2 'Updater outside the current directory was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 $fixture.Updater -Argument2 'extra' -ExtraArgument '') 2 'Second argument was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 $fixture.Updater -Argument2 '' -ExtraArgument 'extra') 2 'Extra argument was accepted.'
        Assert-PluriBotEqual (Invoke-PluriBotInternalDispatch -Mode '--internal-hardware-probe' -Argument1 $fixture.Updater -Argument2 '' -ExtraArgument '') 2 'A game-local updater other than the running bootstrap was accepted.'
    }
    finally {
        Pop-Location
    }
}

Invoke-PluriBotCase 'isolated hardware probe refuses an untrusted bootstrap' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-hardware-untrusted' -NoReleaseRecord
    $machinePath = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
    $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--internal-hardware-probe', $fixture.Updater) -WorkingDirectory $fixture.Game -Environment @{ LOCALAPPDATA = $fixture.LocalAppData }
    Assert-PluriBotEqual $process.ExitCode 4 'An untrusted bootstrap refreshed the hardware probe.'
    Assert-PluriBotTrue $process.StandardError.Contains('lacks its immutable trust record', [StringComparison]::Ordinal) "An untrusted hardware probe failed for another reason: $($process.StandardError)"
    Assert-PluriBotEqual (Test-Path -LiteralPath $machinePath) $false 'An untrusted hardware probe wrote machine notes.'
    Assert-PluriBotEqual $process.StandardOutput '' 'An untrusted hardware probe printed a report.'
}

Invoke-PluriBotCase 'git special dirty matrix blocks' {
    $specials = @('Game/DLSS5-Bot.cmd', 'Game/DLSS5-Bot.md', 'Game/DLSS5-Bot.cmd.bkp')
    $allowed = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($special in $specials) { [void]$allowed.Add($special) }
    foreach ($special in $specials) {
        foreach ($record in @("M  $special`0", " M $special`0", "D  $special`0", " D $special`0", "T  $special`0", "UU $special`0", "R  Game/renamed.file`0$special`0")) {
            $blocking = @(Get-PluriBotGitBlockingEntriesFromPorcelainZ -Porcelain $record -AllowedUntrackedPaths $allowed)
            Assert-PluriBotEqual $blocking.Count 1 "Dirty special status was allowed: $($record.Replace([string][char]0, '|'))"
        }
    }
}

Invoke-PluriBotCase 'git unavailable with metadata throws' {
    $fixture = New-PluriBotGitFixture 'git-unavailable'
    Invoke-PluriBotWithoutGit {
        Assert-PluriBotThrows { Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup } ([IO.InvalidDataException]) 'Missing Git with metadata was accepted.' 'Git metadata exists, but the git command is unavailable.'
    }
}

Invoke-PluriBotCase 'missing git under git metadata admits a git-unavailable diagnosis condition' {
    $plain = New-PluriBotSnapshotFixture 'diagnosis-condition-plain'
    $fixture = New-PluriBotSnapshotFixture 'diagnosis-condition'
    $metadata = Join-Path $fixture.Root '.git'
    New-Item -ItemType Directory -Force $metadata | Out-Null
    $repository = New-PluriBotGitFixture 'diagnosis-condition-repository'
    Assert-PluriBotEqual (Get-PluriBotDiagnosisCondition -GameDirectory $repository.Game) $null 'A repository a working git command can inspect admitted a diagnosis condition.'
    Invoke-PluriBotWithoutGit {
        Assert-PluriBotEqual (Get-PluriBotDiagnosisCondition -GameDirectory $plain.Game) $null 'A directory without Git metadata admitted a diagnosis condition.'
        $condition = Get-PluriBotDiagnosisCondition -GameDirectory $fixture.Game
        Assert-PluriBotEqual $condition.Reason 'git-unavailable' 'Missing Git under Git metadata did not report git-unavailable.'
        Assert-PluriBotTrue $condition.Evidence.Contains($metadata, [StringComparison]::Ordinal) "Diagnosis evidence did not name the Git metadata path: $($condition.Evidence)"
    }
}

Invoke-PluriBotCase 'session changes compare with the snapshot when git is unavailable' {
    $fixture = New-PluriBotSnapshotFixture 'diagnosis-session-changes'
    New-Item -ItemType Directory -Force (Join-Path $fixture.Root '.git') | Out-Null
    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $snapshotId = Invoke-PluriBotWithoutGit {
            $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater
            Assert-PluriBotEqual $report.state 'unavailable' 'Session changes without Git or a snapshot ID reported a state.'
            Assert-PluriBotEqual $report.reason 'git-unavailable' 'Session changes without Git or a snapshot ID reported the wrong reason.'
            $snapshot = Initialize-PluriBotSessionSnapshot -GameDirectory $fixture.Game -ExcludedPaths @($fixture.Updater, $fixture.Notes, $fixture.Backup) -IsRepository $false
            [IO.File]::WriteAllText((Join-Path $fixture.Game 'stray.txt'), "stray`r`n")
            $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $snapshot.Id
            Assert-PluriBotEqual $report.state 'ok' 'Session changes without Git did not compare with the snapshot.'
            Assert-PluriBotEqual (@($report.entries) -join '|') '?? stray.txt' 'Session changes without Git reported the wrong entries.'
            $snapshot.Id
        }
        # Git returning mid-session must not switch the report to Git status, which has no clean baseline here.
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater -SnapshotId $snapshotId
        Assert-PluriBotEqual (@($report.entries) -join '|') '?? stray.txt' 'Session changes left the snapshot comparison once Git was available.'
    }
}

Invoke-PluriBotCase 'git metadata git cannot inspect admits a git-inspection-failed diagnosis condition' {
    $fixture = New-PluriBotSnapshotFixture 'diagnosis-inspection-condition'
    $metadata = Join-Path $fixture.Root '.git'
    # An empty .git directory is Git metadata that git itself does not recognize as a repository.
    New-Item -ItemType Directory -Force $metadata | Out-Null
    $condition = Get-PluriBotDiagnosisCondition -GameDirectory $fixture.Game
    Assert-PluriBotTrue ($null -ne $condition) 'Git metadata that git cannot inspect admitted no diagnosis condition.'
    Assert-PluriBotEqual $condition.Reason 'git-inspection-failed' 'Failed repository inspection did not report git-inspection-failed.'
    Assert-PluriBotTrue $condition.Evidence.Contains($metadata, [StringComparison]::Ordinal) "Inspection diagnosis evidence did not name the Git metadata path: $($condition.Evidence)"
    # Git's message text depends on its locale, so only the exit code and the presence of quoted error output are asserted.
    $evidenceMatch = [regex]::Match($condition.Evidence, 'rev-parse --show-toplevel could not inspect the repository \(exit 128\): (.+)\z')
    Assert-PluriBotTrue $evidenceMatch.Success "Inspection diagnosis evidence did not report git's exit code: $($condition.Evidence)"
    Assert-PluriBotTrue ($evidenceMatch.Groups[1].Value -cne 'no error output') "Inspection diagnosis evidence did not quote git's error output: $($condition.Evidence)"
    Assert-PluriBotTrue ($condition.Evidence.IndexOfAny([char[]]@([char]13, [char]10)) -lt 0) 'Inspection diagnosis evidence spans several lines.'

    $priorLimit = $script:PluriBotDiagnosisEvidenceGitErrorLimit
    try {
        $script:PluriBotDiagnosisEvidenceGitErrorLimit = 12
        $truncated = Get-PluriBotDiagnosisCondition -GameDirectory $fixture.Game
        Assert-PluriBotTrue ([regex]::IsMatch($truncated.Evidence, '\(exit 128\): \S.{0,11} \[truncated\]\z')) "Git error output past the evidence limit was not truncated and marked: $($truncated.Evidence)"
    }
    finally {
        $script:PluriBotDiagnosisEvidenceGitErrorLimit = $priorLimit
    }

    Invoke-PluriBotWithLocalAppData $fixture.LocalAppData {
        $report = Get-PluriBotSessionChanges -UpdaterPath $fixture.Updater
        Assert-PluriBotEqual $report.state 'unavailable' 'Session changes without an inspectable repository or a snapshot ID reported a state.'
        Assert-PluriBotEqual $report.reason 'git-inspection-failed' 'Session changes without an inspectable repository reported the wrong reason.'
    }
}

Invoke-PluriBotCase 'git status failure after a successful repository inspection still refuses' {
    $fixture = New-PluriBotGitFixture 'diagnosis-corrupt-index'
    # A corrupt index leaves rev-parse working while ls-files and status fail.
    [IO.File]::WriteAllText((Join-Path $fixture.Root '.git\index'), "corrupt`r`n")
    Assert-PluriBotEqual (Get-PluriBotDiagnosisCondition -GameDirectory $fixture.Game) $null 'A repository that rev-parse can inspect admitted a diagnosis condition.'
    Assert-PluriBotThrows { Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup } ([IO.InvalidDataException]) 'A repository whose status cannot be read was accepted.' 'Could not inspect Git status for game directory: '
}

Invoke-PluriBotCase 'diagnosis refusal text names each reason''s repair' {
    $sharedRefusal = 'a diagnosis-only session needs a game-local bootstrap that is the trusted executing copy'
    foreach ($case in @(@('git-unavailable', 'Restore Git, then run DLSS5-Bot.cmd again.'), @('git-inspection-failed', 'Repair the repository so Git can inspect it, then run DLSS5-Bot.cmd again.'))) {
        $text = Get-PluriBotDiagnosisRefusalText $case[0]
        Assert-PluriBotTrue $text.Contains($sharedRefusal, [StringComparison]::Ordinal) "Refusal for $($case[0]) omitted the trusted-copy requirement: $text"
        Assert-PluriBotTrue $text.EndsWith($case[1], [StringComparison]::Ordinal) "Refusal for $($case[0]) named the wrong repair: $text"
    }
    Assert-PluriBotThrows { Get-PluriBotDiagnosisRefusalText 'unknown-reason' } ([ArgumentException]) 'An unknown diagnosis reason produced refusal text.' 'Unknown diagnosis reason: unknown-reason'
}

Invoke-PluriBotCase 'diagnosis-only startup keeps the bootstrap identity refusals' {
    $root = Join-Path $script:ScratchRoot 'diagnosis-unavailable-shared'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $local = Join-Path $game 'DLSS5-Bot.cmd'
    Copy-Item -LiteralPath $UpdaterPath -Destination $local
    Invoke-PluriBotWithLocalAppData (Join-Path $root 'localappdata') {
        $executing = Read-PluriBotInstalledBootstrap -Path $local -GamePath
        if ($null -ne $executing.PSObject.Properties['EngineSha256']) { $script:PluriBotExecutingEngineSha256 = $executing.EngineSha256 }
        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotReleaseTrust $executing }
        finally { Exit-PluriBotBootstrapLock $lock }
        $canonicalPath = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        Copy-Item -LiteralPath $local -Destination $canonicalPath
        $diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' }
        $started = Invoke-PluriBotDiagnosisStartup -Path $local -Executing $executing -Diagnosis $diagnosis -Reexecuted $false
        Assert-PluriBotEqual $started.Diagnosis.Reason 'git-unavailable' 'A matching trusted canonical blocked a diagnosis-only launch.'
        # Same version, other engine bytes: a canonical copy whose engine collides with this machine's record for its version is not
        # this copy's conflict, so the trusted copy still runs, while unavailable shared paths still refuse the launch.
        $text = [IO.File]::ReadAllText($UpdaterPath, [Text.UTF8Encoding]::new($false, $true))
        [IO.File]::WriteAllText($canonicalPath, $text.Insert($text.IndexOf("`r`n", [StringComparison]::Ordinal) + 2, "rem DLSS5 conflicting canonical`r`n"), [Text.UTF8Encoding]::new($false))
        $started = Invoke-PluriBotDiagnosisStartup -Path $local -Executing $executing -Diagnosis $diagnosis -Reexecuted $false
        Assert-PluriBotEqual $started.Diagnosis.Reason 'git-unavailable' 'A canonical copy whose engine collides with this machine''s record blocked a diagnosis-only launch.'
        # Where this machine records no engine for that version, the same pair of copies is still the equal-version conflict.
        $unrecorded = (Read-PluriBotTrustState).Trust
        $unrecorded.EngineEntries.Remove([int]$executing.Version)
        $canonical = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($canonicalPath))
        $message = ''
        try { $null = Get-PluriBotReconciliationDecision -Executing $executing -Local $executing -Canonical $canonical -Stage $null -Trust $unrecorded }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue $message.StartsWith('Equal-version bootstrap conflict', [StringComparison]::Ordinal) "A conflicting canonical at a version without an engine record was not refused: [$message]"
        Assert-PluriBotEqual (Test-Path -LiteralPath (Get-PluriBotStorePath 'updates')) $false 'Fixture unexpectedly has an updates directory.'
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'updates'), "not a directory`r`n")
        $message = ''
        try { [void](Invoke-PluriBotDiagnosisStartup -Path $local -Executing $executing -Diagnosis $diagnosis -Reexecuted $false) }
        catch { $message = $_.Exception.Message }
        Assert-PluriBotTrue $message.StartsWith('Unavailable shared paths cannot authorize this launch', [StringComparison]::Ordinal) "A conflicting canonical with unavailable shared paths admitted a diagnosis-only launch: [$message]"
    }
}

Invoke-PluriBotCase 'git status failure throws' {
    $fixture = New-PluriBotGitFixture 'git-status-failure'
    [IO.File]::WriteAllBytes((Join-Path $fixture.Root '.git/index'), [byte[]](1, 2, 3))
    Assert-PluriBotThrows { Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup } ([IO.InvalidDataException]) 'Git status failure was accepted.' 'Could not inspect Git status for game directory: '
}

Invoke-PluriBotCase 'git tracking query failure throws' {
    $notRepository = Join-Path ([IO.Path]::GetTempPath()) ('dlss5-git-tracking-failure-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force $notRepository | Out-Null
    try {
        Assert-PluriBotThrows { Invoke-PluriBotGitTrackedPathQuery -GitPath (Get-Command git).Source -RepositoryRoot $notRepository -Pathspec 'DLSS5-Bot.cmd' } ([IO.InvalidDataException]) 'Failed updater tracking query was accepted as untracked.' 'Could not inspect Git tracking for updater: '
    }
    finally {
        Remove-Item -LiteralPath $notRepository -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PluriBotCase 'machine path' {
    $prior = $env:LOCALAPPDATA
    try {
        $env:LOCALAPPDATA = Join-Path $script:ScratchRoot 'LocalAppData'
        $actual = Get-PluriBotMachineNotesPath
        $expected = Join-Path $env:LOCALAPPDATA 'Pluri-Bot/DLSS5_MACHINE_NOTES.md'
        Assert-PluriBotEqual $actual ([IO.Path]::GetFullPath($expected)) 'Machine notes path changed.'
    }
    finally {
        $env:LOCALAPPDATA = $prior
    }
}

Invoke-PluriBotCase 'machine path missing localappdata' {
    $prior = $env:LOCALAPPDATA
    try {
        $env:LOCALAPPDATA = ''
        Assert-PluriBotThrows { Get-PluriBotMachineNotesPath } ([IO.DirectoryNotFoundException]) 'Missing LOCALAPPDATA was accepted.' 'LOCALAPPDATA is unavailable; machine notes cannot be resolved.'
    }
    finally {
        $env:LOCALAPPDATA = $prior
    }
}

Invoke-PluriBotCase 'project knowledge path' {
    $prior = $env:LOCALAPPDATA
    try {
        $env:LOCALAPPDATA = Join-Path $script:ScratchRoot 'ProjectKnowledgeLocalAppData'
        $actual = Get-PluriBotProjectKnowledgePath
        $expected = Join-Path $env:LOCALAPPDATA 'Pluri-Bot/DLSS5_PROJECT_KNOWLEDGE.md'
        Assert-PluriBotEqual $actual ([IO.Path]::GetFullPath($expected)) 'Project knowledge path changed.'
    }
    finally {
        $env:LOCALAPPDATA = $prior
    }
}

Invoke-PluriBotCase 'machine lock executes action' {
    $name = 'Local\Pluri-Bot-TEST-' + [Guid]::NewGuid().ToString('N')
    $actual = Invoke-PluriBotMachineNotesLocked -MutexName $name -Timeout ([TimeSpan]::FromSeconds(1)) -Action { 42 }
    Assert-PluriBotEqual $actual 42 'Machine lock did not return action result.'
}

Invoke-PluriBotCase 'machine lock timeout is cautionary' {
    $name = 'Local\Pluri-Bot-TEST-' + [Guid]::NewGuid().ToString('N')
    $ready = Join-Path $script:ScratchRoot ('mutex-ready-' + [Guid]::NewGuid().ToString('N'))
    $helper = Join-Path $script:ScratchRoot ('mutex-holder-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    $helperText = @'
param([string]$MutexName, [string]$ReadyPath)
$mutex = [Threading.Mutex]::new($false, $MutexName)
[void]$mutex.WaitOne()
[IO.File]::WriteAllText($ReadyPath, 'ready')
Start-Sleep -Seconds 120
$mutex.ReleaseMutex()
$mutex.Dispose()
'@
    [IO.File]::WriteAllText($helper, $helperText, [Text.UTF8Encoding]::new($false))
    # The case ends the holder as soon as it has checked the refusal, so the hold only has to outlast that check.
    $process = Start-Process -FilePath 'pwsh' -ArgumentList @('-NoProfile', '-File', "`"$helper`"", '-MutexName', $name, '-ReadyPath', "`"$ready`"") -PassThru -WindowStyle Hidden
    try {
        $limit = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-Path -LiteralPath $ready) -and $limit.Elapsed -lt [TimeSpan]::FromSeconds(30)) { Start-Sleep -Milliseconds 25 }
        Assert-PluriBotTrue (Test-Path -LiteralPath $ready) 'Mutex holder did not become ready.'
        Assert-PluriBotThrows { Invoke-PluriBotMachineNotesLocked -MutexName $name -Timeout ([TimeSpan]::FromMilliseconds(100)) -Action { 1 } } ([TimeoutException]) 'Mutex timeout was accepted as clean.' 'Another DLSS5-Bot instance is using a shared notes file.'
    }
    finally {
        if (-not $process.HasExited) { $process.Kill($true) }
        $process.WaitForExit()
        $process.Dispose()
    }
}

Invoke-PluriBotCase 'machine abandoned mutex blocks mutation' {
    $name = 'Local\Pluri-Bot-TEST-' + [Guid]::NewGuid().ToString('N')
    $notesPath = Join-Path $script:ScratchRoot ('mutex-abandoned-notes-' + [Guid]::NewGuid().ToString('N') + '.md')
    $original = "original`r`n"
    [IO.File]::WriteAllText($notesPath, $original, [Text.UTF8Encoding]::new($false))
    $fixtureSource = @'
using System.Collections.Generic;
using System.Threading;

public static class PluriBotAbandonedMutexFixture
{
    private static readonly List<Mutex> Mutexes = new List<Mutex>();

    public static void Create(string name)
    {
        ManualResetEvent ready = new ManualResetEvent(false);
        Thread thread = new Thread(() =>
        {
            Mutex mutex = new Mutex(false, name);
            lock (Mutexes)
            {
                Mutexes.Add(mutex);
            }
            mutex.WaitOne();
            ready.Set();
        });
        thread.Start();
        ready.WaitOne();
        thread.Join();
        ready.Dispose();
    }

    public static void DisposeAll()
    {
        lock (Mutexes)
        {
            foreach (Mutex mutex in Mutexes)
            {
                mutex.Dispose();
            }
            Mutexes.Clear();
        }
    }
}
'@
    Add-Type -TypeDefinition $fixtureSource
    [PluriBotAbandonedMutexFixture]::Create($name)
    try {
        Assert-PluriBotThrows { Invoke-PluriBotMachineNotesLocked -MutexName $name -Timeout ([TimeSpan]::FromSeconds(1)) -Action { [IO.File]::WriteAllText($notesPath, "changed`r`n") } } ([IO.InvalidDataException]) 'Abandoned mutex was accepted as clean.' 'A shared notes mutex was abandoned. Run the updater again before changing shared notes.'
    }
    finally {
        [PluriBotAbandonedMutexFixture]::DisposeAll()
    }
    Assert-PluriBotEqual ([IO.File]::ReadAllText($notesPath)) $original 'Abandoned mutex allowed machine-notes mutation.'
}

Invoke-PluriBotCase 'machine corrupt notes remain unchanged' {
    $path = Join-Path $script:ScratchRoot 'machine-corrupt.md'
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes("not valid notes`r`n")
    [IO.File]::WriteAllBytes($path, $bytes)
    Assert-PluriBotThrows { Read-PluriBotNotesFile -Path $path -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker } ([IO.InvalidDataException]) 'Corrupt machine notes were accepted.' 'Notes markers are missing, duplicated, or reversed.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left $bytes -Right ([IO.File]::ReadAllBytes($path))) 'Corrupt machine notes changed.'
}

Invoke-PluriBotCase 'machine unwritable notes preserve original' {
    $path = Join-Path $script:ScratchRoot 'machine-locked.md'
    $original = "$MachineNotesBeginMarker`r`n### schema_version: 1`r`n$MachineNotesEndMarker`r`n"
    [IO.File]::WriteAllText($path, $original, [Text.UTF8Encoding]::new($false))
    $lock = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
    try {
        Assert-PluriBotThrows { Write-PluriBotNotesFileAtomically -Path $path -Notes ([ordered]@{ schema_version = '2' }) -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker -KnownOrder $MachineNotesOrder } ([IO.IOException]) 'Locked machine notes were overwritten.' 'Atomic replacement failed: '
    }
    finally {
        $lock.Dispose()
    }
    Assert-PluriBotEqual ([IO.File]::ReadAllText($path)) $original 'Locked machine notes original changed.'
}

Invoke-PluriBotCase 'release trust empty map accepts a first release' {
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{})
    $identity = [pscustomobject]@{ Version = 17; MissionId = 'dlss5'; MissionVersion = 1; Sha256 = ('a' * 64); PublishedSha256 = ('a' * 64) }
    Assert-PluriBotEqual (Get-PluriBotHighestRelease $trust).Engine 0 'An empty trust map had a highest release.'
    Assert-PluriBotEqual (Test-PluriBotIdentityTrusted $identity $trust) $false 'Unrecorded identity was trusted.'
    Assert-PluriBotNewTrust $identity $trust
}

Invoke-PluriBotCase 'bootstrap identity rejects byte-order mark' {
    $bytes = [IO.File]::ReadAllBytes($UpdaterPath)
    $identity = Get-PluriBotBootstrapIdentity -Bytes $bytes
    Assert-PluriBotEqual $identity.Sha256 ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()) 'Bootstrap checksum does not cover the exact file bytes.'
    $caught = $null
    try { $null = Get-PluriBotBootstrapIdentity -Bytes ([byte[]](0xEF, 0xBB, 0xBF) + $bytes) } catch { $caught = $_.Exception }
    Assert-PluriBotTrue ($caught -is [FormatException]) 'A byte-order mark was accepted.'
    Assert-PluriBotEqual $caught.Message 'Bootstrap must not have a byte-order mark.' 'The byte-order mark was not rejected by its own guard.'
}

Invoke-PluriBotCase 'release trust higher pair accepted as new' {
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'release_trust.16-1' = ('a' * 64); 'engine_trust.16' = ('d' * 64); 'mission_engines.dlss5' = '16' })
    foreach ($pair in @(@(17, 1), @(16, 2), @(17, 2))) {
        $identity = [pscustomobject]@{ Version = $pair[0]; MissionId = 'dlss5'; MissionVersion = $pair[1]; Sha256 = ('b' * 64); PublishedSha256 = ('b' * 64) }
        Assert-PluriBotEqual (Test-PluriBotIdentityTrusted $identity $trust) $false "Unrecorded pair v$($pair[0])-$($pair[1]) was already trusted."
        Assert-PluriBotNewTrust $identity $trust
    }
}

Invoke-PluriBotCase 'release trust matching checksum is trusted' {
    $checksum = 'c' * 64
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'release_trust.17-1' = $checksum })
    $identity = { param([string]$Sha256, [string]$MissionId = 'dlss5') [pscustomobject]@{ Version = 17; MissionId = $MissionId; MissionVersion = 1; Sha256 = $Sha256; PublishedSha256 = $Sha256 } }
    Assert-PluriBotEqual (Test-PluriBotIdentityTrusted (& $identity $checksum) $trust) $true 'Matching checksum was not trusted.'
    Assert-PluriBotEqual (Test-PluriBotIdentityTrusted (& $identity $checksum.ToUpperInvariant()) $trust) $false 'Checksum comparison was not ordinal.'
    # A pair is unique only within its mission, so a package of another mission never matches a DLSS release record.
    Assert-PluriBotEqual (Test-PluriBotIdentityTrusted (& $identity $checksum 'hello-world') $trust) $false 'Another mission''s package matched a DLSS release record.'
}

Invoke-PluriBotCase 'release trust same-pair mismatch is a collision' {
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'release_trust.17-1' = ('a' * 64) })
    Assert-PluriBotThrows { Assert-PluriBotNewTrust ([pscustomobject]@{ Version = 17; MissionId = 'dlss5'; MissionVersion = 1; Sha256 = ('b' * 64); PublishedSha256 = ('b' * 64) }) $trust } ([IO.InvalidDataException]) 'Same-pair checksum drift was accepted.' 'Release checksum collision: these bytes differ from the release recorded for v17-1. The record was preserved.'
}

Invoke-PluriBotCase 'release trust unrecorded lower pair is rejected' {
    # Lower in either half than this machine records: the engine half against the DLSS engine history, the mission half against the highest release.
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'release_trust.17-3' = ('a' * 64); 'engine_trust.17' = ('d' * 64); 'mission_engines.dlss5' = '17' })
    foreach ($pair in @(@(16, 4, 'Release v16-4 is lower than engine version 17, '), @(18, 2, 'Release v18-2 is lower than mission version 3 of a release'))) {
        $identity = [pscustomobject]@{ Version = $pair[0]; MissionId = 'dlss5'; MissionVersion = $pair[1]; Sha256 = ('b' * 64); PublishedSha256 = ('b' * 64) }
        Assert-PluriBotThrows { Assert-PluriBotNewTrust $identity $trust } ([IO.InvalidDataException]) "Unrecorded lower pair v$($pair[0])-$($pair[1]) was accepted." $pair[2]
    }
    Assert-PluriBotNewTrust ([pscustomobject]@{ Version = 18; MissionId = 'dlss5'; MissionVersion = 3; Sha256 = ('b' * 64); PublishedSha256 = ('b' * 64) }) $trust
}

Invoke-PluriBotCase 'trust records reject malformed keys and values' {
    foreach ($refusal in @(
        @('An engine trust record is malformed: engine_trust.0', [ordered]@{ 'engine_trust.0' = ('a' * 64) }),
        @('An engine trust record is malformed: engine_trust.17', [ordered]@{ 'engine_trust.17' = 'bad' }),
        @('A release trust record is malformed: release_trust.17', [ordered]@{ 'release_trust.17' = ('a' * 64) }),
        @('A release trust record is malformed: release_trust.17-0', [ordered]@{ 'release_trust.17-0' = ('a' * 64) }),
        @('A release trust record is malformed: release_trust.17-2147483648', [ordered]@{ 'release_trust.17-2147483648' = ('a' * 64) }),
        @('A mission engine history is not in ascending order: mission_engines.dlss5', [ordered]@{ 'mission_engines.dlss5' = '3,2' }),
        @('A mission engine history is not in ascending order: mission_engines.dlss5', [ordered]@{ 'mission_engines.dlss5' = '2,2' }),
        @('A mission engine history is malformed: mission_engines.DLSS5', [ordered]@{ 'mission_engines.DLSS5' = '2' }),
        @('A mission engine history is malformed: mission_engines.dlss5', [ordered]@{ 'mission_engines.dlss5' = '2,' }),
        @('A local engine record is malformed: local_engine.abc', [ordered]@{ 'local_engine.abc' = '1' }),
        @('A local engine record is malformed: local_engine.a', [ordered]@{ ('local_engine.' + ('a' * 64)) = 'x' })
    )) {
        $expected, $fixture = $refusal
        Assert-PluriBotThrows { Get-PluriBotTrustMap -Notes $fixture } ([IO.InvalidDataException]) "Malformed trust records were accepted: $($fixture.Keys -join ',')" $expected
    }
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'release_trust.17-2147483647' = ('a' * 64); 'mission_engines.hello-world' = '1,5,17'; ('local_engine.' + ('b' * 64)) = '17' })
    Assert-PluriBotTrue ($trust.Releases.ContainsKey('17-2147483647') -and $trust.MissionEngines['hello-world'].Count -eq 3 -and $trust.LocalEngines[('b' * 64)] -eq 17) 'Well-formed trust records were not read.'
}

Invoke-PluriBotCase 'engine history is kept per mission' {
    $trust = Get-PluriBotTrustMap -Notes ([ordered]@{ 'engine_trust.3' = ('3' * 64); 'engine_trust.5' = ('5' * 64); 'mission_engines.dlss5' = '3'; 'mission_engines.hello-world' = '5' })
    $identity = { param([int]$Version, [string]$MissionId, [string]$Engine) [pscustomobject]@{ Version = $Version; MissionId = $MissionId; MissionVersion = 1; EngineSha256 = $Engine; Mark = $null; Sha256 = ('0' * 64); PublishedSha256 = ('0' * 64); State = (New-PluriBotEmptyState) } }
    # Another mission's newer engine does not raise the DLSS maximum, so a DLSS engine above the DLSS history is still new for it.
    Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity (& $identity 4 'dlss5' ('4' * 64)) -Trust $trust).Action 'first-use' 'Another mission''s engine history blocked a newer DLSS engine.'
    Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity (& $identity 5 'dlss5' ('5' * 64)) -Trust $trust).Action 'trusted' 'A recorded engine above the DLSS history was not trusted for the DLSS mission.'
    # At or below a mission's maximum an engine is admitted only when that mission's own history holds it.
    $refused = Get-PluriBotEngineAdmission -Identity (& $identity 3 'hello-world' ('3' * 64)) -Trust $trust
    Assert-PluriBotTrue ($refused.Action -ceq 'refuse' -and $refused.Reason -ceq $script:PluriBotOlderEngineMessage) "An engine another mission recorded lifted the refusal: $($refused.Action) $($refused.Reason)"
    Assert-PluriBotEqual (Test-PluriBotEngineTrusted (& $identity 3 'hello-world' ('3' * 64)) $trust) $false 'Engine trust ignored the mission history.'
    # The same holds the other way: an engine below the DLSS maximum that only a hello-world package recorded is refused for DLSS.
    $reverse = Get-PluriBotTrustMap -Notes ([ordered]@{ 'engine_trust.3' = ('3' * 64); 'engine_trust.5' = ('5' * 64); 'mission_engines.dlss5' = '5'; 'mission_engines.hello-world' = '3' })
    $refused = Get-PluriBotEngineAdmission -Identity (& $identity 3 'dlss5' ('3' * 64)) -Trust $reverse
    Assert-PluriBotTrue ($refused.Action -ceq 'refuse' -and $refused.Reason -ceq $script:PluriBotOlderEngineMessage) "An engine only a hello-world package recorded lifted the DLSS refusal: $($refused.Action) $($refused.Reason)"
    # Back on the first records, whose DLSS history holds version 3: the DLSS engine recorded there is trusted, and another engine at that
    # version is refused.
    Assert-PluriBotEqual (Test-PluriBotEngineTrusted (& $identity 3 'dlss5' ('3' * 64)) $trust) $true 'An engine its own mission recorded was not trusted.'
    Assert-PluriBotThrows { Get-PluriBotEngineAdmission -Identity (& $identity 3 'dlss5' ('9' * 64)) -Trust $trust } ([IO.InvalidDataException]) 'A different engine at a recorded version was admitted.' 'Engine checksum collision: this package''s engine differs from the one recorded for its version. The record was preserved.'
    # At startup the collision guard flags only a different engine, so a copy its history refuses reaches admission's older-engine remedy.
    Assert-PluriBotExecutingEngineCollisionFree (& $identity 3 'hello-world' ('3' * 64)) $trust
    Assert-PluriBotThrows { Assert-PluriBotExecutingEngineCollisionFree (& $identity 3 'hello-world' ('9' * 64)) $trust } ([IO.InvalidDataException]) 'The startup guard missed a different engine at a recorded version.' 'Executing engine checksum differs from its immutable record. A manual edit may have changed the engine file or the package.'
    $older = & $identity 3 'hello-world' ('3' * 64)
    $decision = $null
    try { $decision = Get-PluriBotReconciliationDecision -Executing $older -Local $older -Canonical $null -Stage $null -Trust $trust } catch [IO.InvalidDataException] { throw ('The startup decision refused an older engine with another reason: ' + $_.Exception.Message) }
    Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity $older -Trust $trust -Scope $decision.Scope).Reason $script:PluriBotOlderEngineMessage 'The older engine did not get the replacement remedy after the startup decision.'
}

Invoke-PluriBotCase 'legacy trust records are neither read nor changed' {
    $notes = [ordered]@{ bootstrap_highest_version_seen = '17'; 'bootstrap_checksum.17' = ('a' * 64); bootstrap_engine_highest_version_seen = '17'; 'bootstrap_engine_checksum.17' = ('b' * 64) }
    $trust = Get-PluriBotTrustMap -Notes $notes
    Assert-PluriBotTrue ($trust.EngineEntries.Count -eq 0 -and $trust.Releases.Count -eq 0 -and $trust.MissionEngines.Count -eq 0 -and $trust.LocalEngines.Count -eq 0) 'Legacy trust keys were read as trust.'
    $identity = [pscustomobject]@{ Version = 17; MissionId = 'dlss5'; MissionVersion = 1; EngineSha256 = ('b' * 64); Mark = $null; Sha256 = ('a' * 64); PublishedSha256 = ('a' * 64) }
    Assert-PluriBotEqual (Test-PluriBotEngineTrusted $identity $trust) $false 'A legacy engine checksum trusted an engine.'
    Assert-PluriBotEqual (Test-PluriBotIdentityTrusted $identity $trust) $false 'A legacy checksum trusted a release.'
    # A write of other keys keeps them as they are, and one that would change, remove or add a legacy key is refused.
    $copy = { $result = [ordered]@{}; foreach ($key in $notes.Keys) { $result[$key] = $notes[$key] }; return $result }
    $kept = & $copy
    $kept['engine_trust.18'] = ('c' * 64)
    Assert-PluriBotLegacyTrustKept -Current $notes -Proposed $kept -Label 'Test'
    $changed = & $copy
    $changed['bootstrap_checksum.17'] = ('f' * 64)
    $removed = & $copy
    $removed.Remove('bootstrap_engine_checksum.17')
    $added = & $copy
    $added['bootstrap_checksum.18'] = ('e' * 64)
    foreach ($proposed in @($changed, $removed, $added)) { Assert-PluriBotThrows { Assert-PluriBotLegacyTrustKept -Current $notes -Proposed $proposed -Label 'Test' } ([IO.InvalidDataException]) 'A legacy trust record was changed.' 'Test update would change a legacy trust record.' }
}

Invoke-PluriBotCase 'an engine file with invalid UTF-8 rejects adoption as trust damage' {
    $root = Join-Path $script:ScratchRoot 'trust-invalid-utf8'
    $game = Join-Path $root 'Game'
    $localAppData = Join-Path $root 'LocalAppData'
    $machinePath = Join-Path $localAppData 'Pluri-Bot/engine/ENGINE.md'
    New-Item -ItemType Directory -Force $game, (Split-Path -Parent $machinePath) | Out-Null
    $target = Join-Path $game 'DLSS5-Bot.cmd'
    $candidate = Join-Path $localAppData 'Pluri-Bot/DLSS5-Bot.candidate.cmd'
    [IO.File]::Copy($UpdaterPath, $target)
    [IO.File]::Copy($UpdaterPath, $candidate)
    $valid = [Text.Encoding]::ASCII.GetBytes("$EngineBeginMarker`r`n### schema_version: 1`r`n$EngineEndMarker`r`n")
    [IO.File]::WriteAllBytes($machinePath, [byte[]](0xFF) + $valid)
    $hash = (Get-FileHash -LiteralPath $UpdaterPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $errors = [IO.StringWriter]::new()
    $priorError = [Console]::Error
    try {
        [Console]::SetError($errors)
        $exitCode = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
            Assert-PluriBotThrows { Read-PluriBotTrustState } ([IO.InvalidDataException]) 'An engine file with invalid UTF-8 did not raise InvalidDataException.' 'cannot be used: Notes file is not valid UTF-8: '
            Invoke-PluriBotBootstrapAdoption -CandidatePath $candidate -TargetPath $target -ExpectedHash $hash
        }
    }
    finally {
        [Console]::SetError($priorError)
    }
    Assert-PluriBotEqual $exitCode 6 'An engine file with invalid UTF-8 did not reject adoption as trust damage.'
    Assert-PluriBotTrue $errors.ToString().Contains("Notes file is not valid UTF-8: $([IO.Path]::GetFullPath($machinePath))") "Adoption was rejected for another reason: $errors"
    Assert-PluriBotEqual ([IO.File]::ReadAllBytes($machinePath).Length) ($valid.Length + 1) 'The rejected engine file was changed.'
}

Invoke-PluriBotCase 'display native sizes' {
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::SizeOf([PluriBotDisplayConfigNative+Luid]::new())) 8 'LUID size.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::SizeOf([PluriBotDisplayConfigNative+DeviceInfoHeader]::new())) 20 'Header size.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::SizeOf([PluriBotDisplayConfigNative+PathInfo]::new())) 72 'Path size.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::SizeOf([PluriBotDisplayConfigNative+ModeInfo]::new())) 64 'Mode size.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::SizeOf([PluriBotDisplayConfigNative+TargetDeviceName]::new())) 420 'Target name size.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::OffsetOf([PluriBotDisplayConfigNative+PathTargetInfo], 'ModeInfoIdx').ToInt32()) 12 'ModeInfoIdx offset.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::OffsetOf([PluriBotDisplayConfigNative+PathTargetInfo], 'OutputTechnology').ToInt32()) 16 'OutputTechnology offset.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::OffsetOf([PluriBotDisplayConfigNative+PathTargetInfo], 'RefreshRate').ToInt32()) 28 'RefreshRate offset.'
    Assert-PluriBotEqual ([Runtime.InteropServices.Marshal]::OffsetOf([PluriBotDisplayConfigNative+PathTargetInfo], 'TargetAvailable').ToInt32()) 40 'TargetAvailable offset.'
}

Invoke-PluriBotCase 'display persisted projection private fields absent' {
    $transient = [pscustomobject]@{
        AdapterId = 'private'
        TargetId = 7
        DevicePath = 'private'
        ObservedName = 'Display'
        Manufacturer = 'GSM'
        ProductCode = '9E80'
        Connection = 'DisplayPort'
        Resolution = '3840x2160'
        RefreshHz = '120'
        Vrr = 'unknown'
        LastChecked = '2026-09-01T00:00:00Z'
    }
    $actual = ConvertTo-PluriBotPersistedDisplay -Display $transient
    foreach ($forbidden in @('AdapterId', 'TargetId', 'DevicePath', 'HdrCapability', 'WindowsHdr', 'Evidence')) {
        Assert-PluriBotTrue ($null -eq $actual.PSObject.Properties[$forbidden]) "Persisted display retained $forbidden."
    }
    Assert-PluriBotEqual $actual.ObservedName 'Display' 'Persisted display lost friendly name.'
    Assert-PluriBotEqual $actual.Manufacturer 'GSM' 'Persisted display lost EDID manufacturer.'
    Assert-PluriBotEqual $actual.ProductCode '9E80' 'Persisted display lost EDID product code.'
}

Invoke-PluriBotCase 'display notes purge retired HDR keys' {
    $retired = @('hdr_capability', 'windows_hdr', 'evidence')
    foreach ($status in @('verified', 'failed')) {
        $state = [ordered]@{
            'display_topology_evidence' = 'kept'
            'display.desk.alias' = 'Desk'
            'display.desk.observed_name' = 'Monitor A'
            'display.desk.connection' = 'DisplayPort'
            'display.desk.resolution' = '3840x2160'
            'display.desk.availability' = 'active'
            'display.old.alias' = 'Old'
            'display.old.observed_name' = 'Gone Monitor'
            'display.old.connection' = 'HDMI'
            'display.old.resolution' = '1920x1080'
            'display.old.availability' = 'active'
        }
        foreach ($prefix in @('display.desk', 'display.old')) {
            foreach ($suffix in $retired) { $state["$prefix.$suffix"] = 'stale' }
        }
        $displays = [System.Collections.Generic.List[object]]::new()
        if ($status -ceq 'verified') {
            $displays.Add((New-PluriBotPersistedDisplayFixture -Name 'Monitor A' -Connection 'DisplayPort' -Resolution '3840x2160'))
        }
        $actual = Update-PluriBotDisplayNotes -State $state -Displays $displays.ToArray() -TopologyStatus $status
        $left = @($actual.Keys | Where-Object { ([string]$_) -cmatch '\.(hdr_capability|windows_hdr|evidence)$' })
        Assert-PluriBotEqual $left.Count 0 "Retired display keys survived $status topology: $($left -join ', ')"
        Assert-PluriBotEqual $actual['display_topology_evidence'] 'kept' "Topology evidence was removed on $status topology."
        Assert-PluriBotEqual $actual['display.old.alias'] 'Old' "Inactive display alias was lost on $status topology."
    }
}

Invoke-PluriBotCase 'display facts carry no HDR fields' {
    $display = New-PluriBotPersistedDisplayFixture -Name 'Monitor C' -Connection 'DisplayPort' -Resolution '2560x1440'
    $actual = Format-PluriBotDisplayFacts -Displays @($display)
    Assert-PluriBotEqual $actual 'active_display.1: name=Monitor C; manufacturer=unknown; product_code=unknown; connection=DisplayPort; resolution=2560x1440; refresh_hz=120' 'Display facts line changed.'
}

Invoke-PluriBotCase 'display reorder preserves aliases' {
    $state = [ordered]@{
        'display.desk.alias' = 'Desk'
        'display.desk.observed_name' = 'Monitor A'
        'display.desk.connection' = 'DisplayPort'
        'display.desk.resolution' = '3840x2160'
        'display.desk.availability' = 'active'
        'display.tv.alias' = 'TV'
        'display.tv.observed_name' = 'Monitor B'
        'display.tv.connection' = 'HDMI'
        'display.tv.resolution' = '1920x1080'
        'display.tv.availability' = 'active'
    }
    $displays = @(
        (New-PluriBotPersistedDisplayFixture -Name 'Monitor B' -Connection 'HDMI' -Resolution '1920x1080'),
        (New-PluriBotPersistedDisplayFixture -Name 'Monitor A' -Connection 'DisplayPort' -Resolution '3840x2160')
    )
    $actual = Update-PluriBotDisplayNotes -State $state -Displays $displays
    Assert-PluriBotEqual $actual['display.desk.alias'] 'Desk' 'Desk alias changed after reorder.'
    Assert-PluriBotEqual $actual['display.tv.alias'] 'TV' 'TV alias changed after reorder.'
    Assert-PluriBotEqual $actual['display.desk.availability'] 'active' 'Desk display became inactive.'
    Assert-PluriBotEqual $actual['display.tv.availability'] 'active' 'TV display became inactive.'
}

Invoke-PluriBotCase 'display disconnect remains inactive' {
    $state = [ordered]@{
        'display.desk.alias' = 'Desk'
        'display.desk.observed_name' = 'Monitor A'
        'display.desk.connection' = 'DisplayPort'
        'display.desk.resolution' = '3840x2160'
        'display.desk.availability' = 'active'
        'display.tv.alias' = 'TV'
        'display.tv.observed_name' = 'Monitor B'
        'display.tv.connection' = 'HDMI'
        'display.tv.resolution' = '1920x1080'
        'display.tv.availability' = 'active'
    }
    $actual = Update-PluriBotDisplayNotes -State $state -Displays @((New-PluriBotPersistedDisplayFixture -Name 'Monitor A' -Connection 'DisplayPort' -Resolution '3840x2160'))
    Assert-PluriBotEqual $actual['display.desk.availability'] 'active' 'Connected display was not active.'
    Assert-PluriBotEqual $actual['display.tv.availability'] 'inactive' 'Disconnected display was removed or left active.'
    Assert-PluriBotEqual $actual['display.tv.alias'] 'TV' 'Disconnected display alias was lost.'
}

Invoke-PluriBotCase 'display failed topology becomes unknown' {
    $state = [ordered]@{
        'display.desk.alias' = 'Desk'
        'display.desk.observed_name' = 'Monitor A'
        'display.desk.connection' = 'DisplayPort'
        'display.desk.resolution' = '3840x2160'
        'display.desk.availability' = 'active'
    }
    $actual = Update-PluriBotDisplayNotes -State $state -Displays @() -TopologyStatus 'failed'
    Assert-PluriBotEqual $actual['display.desk.availability'] 'unknown' 'Failed topology falsely marked display disconnected.'
    Assert-PluriBotEqual $actual['display.desk.alias'] 'Desk' 'Failed topology lost saved alias.'
}

Invoke-PluriBotCase 'hardware snapshot carries topology status' {
    # live-input: reads this machine's hardware, not a fixture.
    $actual = Get-PluriBotHardwareSnapshot
    Assert-PluriBotTrue @('verified', 'failed').Contains([string]$actual.TopologyStatus) 'Hardware snapshot topology status is invalid.'
    Assert-PluriBotTrue (-not [string]::IsNullOrWhiteSpace([string]$actual.TopologyEvidence)) 'Hardware snapshot topology evidence is missing.'
}

Invoke-PluriBotCase 'hardware snapshot carries gpu probe status' {
    # live-input: reads this machine's hardware, not a fixture.
    $actual = Get-PluriBotHardwareSnapshot
    Assert-PluriBotTrue @('verified', 'not-found', 'failed').Contains([string]$actual.GpuProbeStatus) 'Hardware snapshot GPU probe status is invalid.'
    Assert-PluriBotTrue (-not [string]::IsNullOrWhiteSpace([string]$actual.GpuProbeEvidence)) 'Hardware snapshot GPU probe evidence is missing.'
}

Invoke-PluriBotCase 'nvidia-smi candidates follow the documented search order' {
    $root = Join-Path $script:ScratchRoot 'smi-search'
    $pathDirectory = Join-Path $root 'path-bin'
    $systemRoot = Join-Path $root 'windows'
    $repository = Join-Path $systemRoot 'System32/DriverStore/FileRepository'
    $programFiles = Join-Path $root 'program-files'
    $relative = Join-Path $root 'relative-bin'
    $files = @(
        (Join-Path $pathDirectory 'nvidia-smi.exe'),
        (Join-Path $systemRoot 'System32/nvidia-smi.exe'),
        (Join-Path $repository 'nv_b.inf_amd64_2/nvidia-smi.exe'),
        (Join-Path $repository 'nv_a.inf_amd64_1/nvidia-smi.exe'),
        (Join-Path $repository 'nv_z_active.inf_amd64_3/nvidia-smi.exe'),
        (Join-Path $repository 'other.inf_amd64_4/nvidia-smi.exe'),
        (Join-Path $programFiles 'NVIDIA Corporation/NVSMI/nvidia-smi.exe'),
        (Join-Path $relative 'nvidia-smi.exe')
    )
    foreach ($file in $files) {
        New-Item -ItemType Directory -Force (Split-Path -Parent $file) | Out-Null
        [IO.File]::WriteAllBytes($file, [byte[]]::new(0))
    }
    New-Item -ItemType Directory -Force (Join-Path $repository 'nv_empty.inf_amd64_5') | Out-Null
    Push-Location -LiteralPath $root
    try {
        $pathVariable = "relative-bin;$pathDirectory;`"$pathDirectory`";;$(Join-Path $root 'missing')"
        $search = Get-PluriBotNvidiaSmiCandidates -PathVariable $pathVariable -SystemRoot $systemRoot -ProgramFiles $programFiles -ActiveDriverDirectories @((Join-Path $repository 'nv_z_active.inf_amd64_3') + [IO.Path]::DirectorySeparatorChar)
    }
    finally {
        Pop-Location
    }
    $expected = @($files[0], $files[1], $files[4], $files[3], $files[2], $files[6]) | ForEach-Object { [IO.Path]::GetFullPath($_) }
    Assert-PluriBotEqual (@($search.Paths) -join '|') ($expected -join '|') 'nvidia-smi candidates were not searched in the documented order.'
    Assert-PluriBotEqual @($search.SearchErrors).Count 0 'A complete search reported search errors.'
    $relative = Get-PluriBotNvidiaSmiCandidates -PathVariable '' -SystemRoot 'windows' -ProgramFiles '' -ActiveDriverDirectories @()
    Assert-PluriBotEqual @($relative.Paths).Count 0 'A relative system root was searched.'
    $absent = Get-PluriBotNvidiaSmiCandidates -PathVariable '' -SystemRoot (Join-Path $root 'no-windows') -ProgramFiles '' -ActiveDriverDirectories @()
    Assert-PluriBotEqual @($absent.SearchErrors).Count 0 'An absent driver store was reported as an incomplete search.'
}

Invoke-PluriBotCase 'nvidia-smi search reports an unreadable driver store' {
    $root = Join-Path $script:ScratchRoot 'smi-unreadable'
    $systemRoot = Join-Path $root 'windows'
    New-Item -ItemType Directory -Force (Join-Path $systemRoot 'System32') | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $systemRoot 'System32/nvidia-smi.exe'), [byte[]]::new(0))
    $search = Get-PluriBotNvidiaSmiCandidates -PathVariable '' -SystemRoot $systemRoot -ProgramFiles '' -ActiveDriverDirectories @() -ListDriverStores { param($Repository) throw [UnauthorizedAccessException]::new("Access to the path`r`nis denied.") }
    Assert-PluriBotEqual @($search.Paths).Count 1 'An unreadable driver store hid the other search locations.'
    Assert-PluriBotEqual (@($search.SearchErrors) -join '|') 'The NVIDIA driver store could not be listed: Access to the path is denied.' 'An unreadable driver store was not reported as one search error.'
}

Invoke-PluriBotCase 'gpu probe treats an incomplete empty search as failed' {
    $actual = Get-PluriBotGpuProbe -Search ([pscustomobject]@{ Paths = @(); SearchErrors = @('The NVIDIA driver store could not be listed: denied.') }) -Query { throw 'No candidate may be queried.' }
    Assert-PluriBotEqual $actual.Status 'failed' 'An incomplete search was reported as not-found.'
    Assert-PluriBotEqual $actual.Evidence 'No nvidia-smi.exe was found, but the search was incomplete. The NVIDIA driver store could not be listed: denied.' 'An incomplete search lost its evidence.'
    $failed = Get-PluriBotGpuProbe -Search ([pscustomobject]@{ Paths = @('C:\first\nvidia-smi.exe'); SearchErrors = @('Store unreadable.') }) -Query { param($Path) [pscustomobject]@{ Gpu = $null; Evidence = "$Path failed." } }
    Assert-PluriBotEqual $failed.Evidence 'Store unreadable. C:\first\nvidia-smi.exe failed.' 'A failed probe dropped the incomplete-search evidence.'
}

Invoke-PluriBotCase 'gpu probe reports not-found without candidates' {
    $actual = Get-PluriBotGpuProbe -Search ([pscustomobject]@{ Paths = @(); SearchErrors = @() }) -Query { throw 'No candidate may be queried.' }
    Assert-PluriBotEqual $actual.Status 'not-found' 'Missing nvidia-smi was not reported as not-found.'
    Assert-PluriBotEqual $actual.Path '' 'Missing nvidia-smi reported a path.'
    Assert-PluriBotTrue ($null -eq $actual.Gpu) 'Missing nvidia-smi reported GPU facts.'
    Assert-PluriBotTrue $actual.Evidence.Contains('legacy NVSMI folder', [StringComparison]::Ordinal) 'Missing nvidia-smi evidence does not name the searched locations.'
}

Invoke-PluriBotCase 'gpu probe falls through to the next working candidate' {
    $gpu = [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 3080'; Driver = '600.10'; VramMiB = 10240 }
    $actual = Get-PluriBotGpuProbe -Search ([pscustomobject]@{ Paths = @('C:\first\nvidia-smi.exe', 'C:\second\nvidia-smi.exe'); SearchErrors = @() }) -Query {
        param($Path)
        if ($Path -ceq 'C:\first\nvidia-smi.exe') { return [pscustomobject]@{ Gpu = $null; Evidence = 'first failed.' } }

        return [pscustomobject]@{ Gpu = $gpu; Evidence = 'second worked.' }
    }
    Assert-PluriBotEqual $actual.Status 'verified' 'A working later candidate was not verified.'
    Assert-PluriBotEqual $actual.Path 'C:\second\nvidia-smi.exe' 'The verified probe reported the wrong path.'
    Assert-PluriBotEqual $actual.Gpu.Name 'NVIDIA GeForce RTX 3080' 'The verified probe lost the GPU facts.'
}

Invoke-PluriBotCase 'gpu probe reports failed with every attempt' {
    $actual = Get-PluriBotGpuProbe -Search ([pscustomobject]@{ Paths = @('C:\first\nvidia-smi.exe', 'C:\second\nvidia-smi.exe'); SearchErrors = @() }) -Query { param($Path) [pscustomobject]@{ Gpu = $null; Evidence = "$Path failed." } }
    Assert-PluriBotEqual $actual.Status 'failed' 'Failing candidates were not reported as failed.'
    Assert-PluriBotEqual $actual.Path 'C:\first\nvidia-smi.exe' 'A failed probe did not report the first candidate.'
    Assert-PluriBotEqual $actual.Evidence 'C:\first\nvidia-smi.exe failed. C:\second\nvidia-smi.exe failed.' 'A failed probe did not keep every attempt.'
}

Invoke-PluriBotCase 'nvidia-smi query classifies exit, row and timeout failures' {
    $root = Join-Path $script:ScratchRoot 'smi-query'
    New-Item -ItemType Directory -Force $root | Out-Null
    $stubs = @{
        valid = @('@echo off', 'echo NVIDIA GeForce RTX 4080, 600.00, 16376', 'exit /b 0')
        exit = @('@echo off', 'exit /b 9')
        malformed = @('@echo off', 'echo NVIDIA GeForce RTX 4080, 600.00, 16376 MiB', 'exit /b 0')
        empty = @('@echo off', 'exit /b 0')
        slow = @('@echo off', 'ping -n 6 127.0.0.1 >nul', 'exit /b 0')
    }
    foreach ($name in $stubs.Keys) { [IO.File]::WriteAllText((Join-Path $root "$name.cmd"), ($stubs[$name] -join "`r`n") + "`r`n", [Text.ASCIIEncoding]::new()) }
    $valid = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'valid.cmd')
    Assert-PluriBotEqual $valid.Gpu.VramMiB 16376 'A valid nvidia-smi row was not parsed.'
    $exit = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'exit.cmd')
    Assert-PluriBotTrue ($null -eq $exit.Gpu -and $exit.Evidence.EndsWith('exited with code 9.', [StringComparison]::Ordinal)) "A failing exit was not reported: $($exit.Evidence)"
    $malformed = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'malformed.cmd')
    Assert-PluriBotTrue ($null -eq $malformed.Gpu -and $malformed.Evidence.EndsWith('returned a malformed GPU row.', [StringComparison]::Ordinal)) "A malformed row was not reported: $($malformed.Evidence)"
    $empty = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'empty.cmd')
    Assert-PluriBotTrue ($null -eq $empty.Gpu -and $empty.Evidence.EndsWith('returned no GPU row.', [StringComparison]::Ordinal)) "An empty result was not reported: $($empty.Evidence)"
    $slow = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'slow.cmd') -TimeoutMilliseconds 1000
    Assert-PluriBotTrue ($null -eq $slow.Gpu -and $slow.Evidence.Contains('did not finish within', [StringComparison]::Ordinal)) "A hung nvidia-smi was not bounded: $($slow.Evidence)"
    $missing = Invoke-PluriBotNvidiaSmiQuery -Path (Join-Path $root 'missing.exe')
    Assert-PluriBotTrue ($null -eq $missing.Gpu -and $missing.Evidence.Contains('could not start', [StringComparison]::Ordinal)) "A missing executable was not reported: $($missing.Evidence)"
}

Invoke-PluriBotCase 'hardware snapshot carries injected gpu probe outcome' {
    $notFound = Get-PluriBotHardwareSnapshot -GpuProbe { [pscustomobject]@{ Status = 'not-found'; Path = ''; Evidence = 'none found'; Gpu = $null } }
    Assert-PluriBotEqual $notFound.GpuProbeStatus 'not-found' 'Snapshot lost the not-found GPU probe status.'
    Assert-PluriBotEqual $notFound.Gpu 'unknown' 'Snapshot reported a GPU without a verified probe.'
    Assert-PluriBotEqual $notFound.Vram 'unknown' 'Snapshot reported VRAM without a verified probe.'
    Assert-PluriBotEqual $notFound.ProbeStatus 'partial' 'Snapshot without GPU facts was not partial.'
    $thrown = Get-PluriBotHardwareSnapshot -GpuProbe { throw "probe`r`nbroke" }
    Assert-PluriBotEqual $thrown.GpuProbeStatus 'failed' 'A throwing GPU probe was not reported as failed.'
    Assert-PluriBotEqual $thrown.GpuProbeEvidence 'GPU probe failed: probe broke' 'A throwing GPU probe kept multiline evidence.'
}

Invoke-PluriBotCase 'machine hardware facts record gpu probe fields in order' {
    # From v53 the hardware facts are engine file records, and hardware_constraints is mission memory the engine never seeds.
    $hardware = Get-PluriBotHardwareSnapshot -GpuProbe { [pscustomobject]@{ Status = 'failed'; Path = 'C:\x\nvidia-smi.exe'; Evidence = 'C:\x\nvidia-smi.exe exited with code 9.'; Gpu = $null } }
    $state = [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    [void](Set-PluriBotEngineHardwareFacts -State $state -Hardware $hardware)
    Assert-PluriBotEqual $state['gpu_probe_status'] 'failed' 'Engine facts lost the GPU probe status.'
    Assert-PluriBotEqual $state['gpu_probe_path'] 'C:\x\nvidia-smi.exe' 'Engine facts lost the GPU probe path.'
    Assert-PluriBotTrue (-not $state.Contains('hardware_constraints')) 'Engine facts seeded hardware_constraints.'
    $document = ConvertTo-PluriBotNotesDocument -Notes $state -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker -KnownOrder $EngineFileOrder
    $order = @('### probe_status:', '### gpu_probe_status:', '### gpu_probe_path:', '### gpu_probe_evidence:', '### gpu:') | ForEach-Object { $document.IndexOf($_, [StringComparison]::Ordinal) }
    Assert-PluriBotTrue ($order[0] -ge 0 -and $order[0] -lt $order[1] -and $order[1] -lt $order[2] -and $order[2] -lt $order[3] -and $order[3] -lt $order[4]) 'GPU probe keys are not in the documented engine file order.'
}

Invoke-PluriBotCase 'single-line text removes line breaks and control characters' {
    Assert-PluriBotEqual (ConvertTo-PluriBotSingleLineText "  a`r`nb`tc$([char]7)d  ") 'a b cd' 'Probe evidence was not reduced to one line.'
}

Invoke-PluriBotCase 'nvidia row parses numeric vram' {
    $actual = ConvertFrom-PluriBotNvidiaSmiLine -Line 'NVIDIA GeForce RTX 4090, 591.86, 24564'
    Assert-PluriBotEqual $actual.Name 'NVIDIA GeForce RTX 4090' 'GPU name changed.'
    Assert-PluriBotEqual $actual.Driver '591.86' 'Driver changed.'
    Assert-PluriBotEqual $actual.VramMiB 24564 'Numeric VRAM changed.'
}

Invoke-PluriBotCase 'nvidia row rejects unit bearing vram' {
    Assert-PluriBotThrows { ConvertFrom-PluriBotNvidiaSmiLine -Line 'NVIDIA GeForce RTX 4090, 591.86, 24564 MiB' } ([IO.InvalidDataException]) 'Unit-bearing VRAM was accepted.' 'NVIDIA GPU row is malformed or VRAM is not a positive MiB integer.'
}

Invoke-PluriBotCase 'display identical match remains ambiguous' {
    $state = [ordered]@{
        'display.left.alias' = 'Left'
        'display.left.observed_name' = 'Same Model'
        'display.left.connection' = 'DisplayPort'
        'display.left.resolution' = '3840x2160'
        'display.left.availability' = 'active'
        'display.right.alias' = 'Right'
        'display.right.observed_name' = 'Same Model'
        'display.right.connection' = 'DisplayPort'
        'display.right.resolution' = '3840x2160'
        'display.right.availability' = 'active'
    }
    $actual = Update-PluriBotDisplayNotes -State $state -Displays @((New-PluriBotPersistedDisplayFixture -Name 'Same Model' -Connection 'DisplayPort' -Resolution '3840x2160'))
    Assert-PluriBotEqual $actual['display.left.availability'] 'inactive' 'Ambiguous left display was silently rebound.'
    Assert-PluriBotEqual $actual['display.right.availability'] 'inactive' 'Ambiguous right display was silently rebound.'
    $unresolved = @($actual.Keys | Where-Object { ([string]$_).StartsWith('display.unresolved-', [StringComparison]::Ordinal) -and ([string]$_).EndsWith('.availability', [StringComparison]::Ordinal) })
    Assert-PluriBotEqual $unresolved.Count 1 'Ambiguous active detection was not retained once.'
    Assert-PluriBotEqual $actual[$unresolved[0]] 'active' 'Ambiguous detection was not active.'
}

Invoke-PluriBotCase 'display one saved to two active remains ambiguous' {
    $state = [ordered]@{
        'display.desk.alias' = 'Desk'
        'display.desk.observed_name' = 'Same Panel'
        'display.desk.connection' = 'DisplayPort'
        'display.desk.resolution' = '3840x2160'
        'display.desk.availability' = 'active'
    }
    $first = New-PluriBotPersistedDisplayFixture -Name 'Same Panel' -Connection 'DisplayPort' -Resolution '3840x2160'
    $second = New-PluriBotPersistedDisplayFixture -Name 'Same Panel' -Connection 'DisplayPort' -Resolution '3840x2160'
    $actual = Update-PluriBotDisplayNotes -State $state -Displays @($first, $second)
    Assert-PluriBotEqual $actual['display.desk.availability'] 'inactive' 'One-to-many match rebound the saved alias.'
    $unresolved = @($actual.Keys | Where-Object { ([string]$_).StartsWith('display.unresolved-', [StringComparison]::Ordinal) -and ([string]$_).EndsWith('.availability', [StringComparison]::Ordinal) })
    Assert-PluriBotEqual $unresolved.Count 2 'One-to-many match did not retain both active displays as unresolved.'
    foreach ($key in $unresolved) {
        Assert-PluriBotEqual $actual[$key] 'active' "One-to-many unresolved display was not active: $key"
    }
}

Invoke-PluriBotCase 'display identical new detections remain separate' {
    $state = [ordered]@{}
    $display = New-PluriBotPersistedDisplayFixture -Name 'Same New Model' -Connection 'DisplayPort' -Resolution '3840x2160'
    $actual = Update-PluriBotDisplayNotes -State $state -Displays @($display, $display)
    $aliases = @($actual.Keys | Where-Object { ([string]$_).StartsWith('display.', [StringComparison]::Ordinal) -and ([string]$_).EndsWith('.alias', [StringComparison]::Ordinal) })
    Assert-PluriBotEqual $aliases.Count 2 'Two identical new displays collapsed into one record.'
    $unresolved = @($actual.Keys | Where-Object { ([string]$_).StartsWith('display.unresolved-', [StringComparison]::Ordinal) -and ([string]$_).EndsWith('.availability', [StringComparison]::Ordinal) })
    Assert-PluriBotEqual $unresolved.Count 1 'Second identical new display was not marked unresolved.'
    Assert-PluriBotEqual $actual[$unresolved[0]] 'active' 'Second identical new display was not active.'
}

Invoke-PluriBotCase 'display live inventory' {
    # live-input: reads this machine's displays, not a fixture. Windows refuses the query with error 5 in a session without access to the
    # console's displays, such as a disconnected one, and no other error is accepted. The release workflow accepts no skipped case.
    try { $actual = @(Get-PluriBotDisplayInventory) }
    catch [IO.InvalidDataException] {
        if ($_.Exception.Message -cne 'QueryDisplayConfig failed with error 5.') { throw }
        Skip-PluriBotCase 'Windows refused this session access to the displays (QueryDisplayConfig error 5).'
    }
    Assert-PluriBotTrue ($actual.Count -gt 0) 'No active displays were returned on the current host.'
    foreach ($display in $actual) {
        Assert-PluriBotTrue (-not [string]::IsNullOrWhiteSpace([string]$display.ObservedName)) 'Active display has no observed name.'
        foreach ($retired in @('HdrCapability', 'WindowsHdr', 'ActiveHdr', 'Evidence', 'Diagnostic')) {
            Assert-PluriBotTrue ($null -eq $display.PSObject.Properties[$retired]) "Live inventory still carries $retired."
        }
        Assert-PluriBotTrue ([string]$display.Resolution -cmatch '^[1-9][0-9]*x[1-9][0-9]*$') 'Display resolution was not detected.'
        Assert-PluriBotTrue ([string]$display.RefreshHz -eq 'unknown' -or [double]::Parse([string]$display.RefreshHz, [Globalization.CultureInfo]::InvariantCulture) -gt 0) 'Display refresh must be positive or unknown.'
    }
}

Invoke-PluriBotCase 'game fingerprint ignores executable sizes' {
    $root = Join-Path $script:ScratchRoot 'identity-size-stability'
    New-Item -ItemType Directory -Force $root | Out-Null
    for ($index = 1; $index -le 9; $index++) {
        [IO.File]::WriteAllBytes((Join-Path $root "game$index.exe"), [byte[]]::new($index))
    }
    $before = Get-GameIdentity -Dir $root
    [IO.File]::WriteAllBytes((Join-Path $root 'game1.exe'), [byte[]]::new(20))
    $after = Get-GameIdentity -Dir $root
    Assert-PluriBotEqual $after.Fingerprint $before.Fingerprint 'Executable size changes altered the stable game fingerprint.'
}

Invoke-PluriBotCase 'steam manifest and appid file share one identity' {
    $steamRoot = Join-Path $script:ScratchRoot 'steam-identity-sources'
    $steamApps = Join-Path $steamRoot 'steamapps'
    $gameRoot = Join-Path $steamApps 'common/Fixture Game'
    New-Item -ItemType Directory -Force $gameRoot | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $gameRoot 'game.exe'), [byte[]](1))
    [IO.File]::WriteAllText((Join-Path $steamApps 'appmanifest_123.acf'), "`"AppState`"`r`n{`r`n`"appid`" `"123`"`r`n`"installdir`" `"Fixture Game`"`r`n}`r`n", [Text.UTF8Encoding]::new($false))
    $manifestIdentity = Get-GameIdentity -Dir $gameRoot
    Assert-PluriBotTrue ($manifestIdentity.SteamAppId -is [string]) 'Steam manifest fallback returned a non-scalar AppID.'
    Assert-PluriBotEqual $manifestIdentity.SteamAppId '123' 'Steam manifest AppID changed.'
    [IO.File]::WriteAllText((Join-Path $gameRoot 'steam_appid.txt'), "123`r`n", [Text.ASCIIEncoding]::new())
    $fileIdentity = Get-GameIdentity -Dir $gameRoot
    Assert-PluriBotEqual $fileIdentity.SteamAppId '123' 'steam_appid.txt AppID changed.'
    Assert-PluriBotEqual $fileIdentity.Fingerprint $manifestIdentity.Fingerprint 'Steam identity source changed the game fingerprint.'
}

Invoke-PluriBotCase 'target validator accepts one primary' {
    $notes = New-PluriBotGameNotesFixture
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
    Assert-PluriBotGameTargetDisplays -GameNotes $notes
}

Invoke-PluriBotCase 'target validator rejects zero targets' {
    $notes = New-PluriBotGameNotesFixture
    Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([InvalidOperationException]) 'Zero target displays were accepted as complete.' 'At least one gameplay target display is required before completion.'
}

Invoke-PluriBotCase 'target validator rejects duplicate primaries' {
    $notes = New-PluriBotGameNotesFixture
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'tv' -Role 'primary'
    Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) 'Duplicate primary displays were accepted.' 'Exactly one primary target display is required; found 2.'
}

Invoke-PluriBotCase 'target validator rejects incomplete record' {
    $notes = New-PluriBotGameNotesFixture
    $notes['target_display.desk.alias'] = 'Desk'
    $notes['target_display.desk.role'] = 'primary'
    Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) 'Incomplete target display was accepted.' 'Target display record is incomplete: target_display.desk.observed_name'
}

Invoke-PluriBotCase 'target validator rejects primary without success state' {
    foreach ($change in @(
        @('availability', 'inactive'),
        @('match_status', 'ambiguous'),
        @('runtime_status', 'pending'),
        @('visual_status', 'pending'),
        @('visual_status', 'failed')
    )) {
        $notes = New-PluriBotGameNotesFixture
        Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
        $notes["target_display.desk.$($change[0])"] = $change[1]
        Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([InvalidOperationException]) "Primary state was accepted as complete: $($change -join '=')" 'Primary target display has not completed required runtime and visual validation.'
    }
}

Invoke-PluriBotCase 'target validator rejects case-variant success state' {
    foreach ($change in @(
        @('role', 'PRIMARY'),
        @('match_status', 'MATCHED')
    )) {
        $notes = New-PluriBotGameNotesFixture
        Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
        $notes["target_display.desk.$($change[0])"] = $change[1]
        Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) "Case-variant primary state was accepted: $($change -join '=')" "Target display value is invalid: target_display.desk.$($change[0])"
    }
}

Invoke-PluriBotCase 'target validator rejects orphan field' {
    $notes = New-PluriBotGameNotesFixture
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
    $notes['target_display.tv.runtime_status'] = 'unverified'
    Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) 'Orphan target-display field was accepted.' 'Target display record is incomplete: target_display.tv.alias'
}

Invoke-PluriBotCase 'target validator rejects non-normalized alias key' {
    $notes = New-PluriBotGameNotesFixture
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'Desk_Main' -Role 'primary'
    Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) 'Non-normalized target-display key was accepted.' 'Target display key is invalid: target_display.Desk_Main.alias'
}

Invoke-PluriBotCase 'target validator rejects invalid secondary values' {
    foreach ($change in @(
        @('availability', 'offline', 'Target display value is invalid: target_display.tv.availability'),
        @('match_status', 'MATCHED', 'Target display value is invalid: target_display.tv.match_status'),
        @('runtime_status', 'done', 'Target display value is invalid: target_display.tv.runtime_status'),
        @('visual_status', 'clean', 'Target display value is invalid: target_display.tv.visual_status'),
        @('alias', '', 'Target display labels are incomplete: target_display.tv'),
        @('observed_name', '', 'Target display labels are incomplete: target_display.tv'),
        @('last_checked', 'yesterday', 'Target display timestamp is invalid: target_display.tv.last_checked')
    )) {
        $notes = New-PluriBotGameNotesFixture
        Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
        Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'tv' -Role 'secondary'
        $notes["target_display.tv.$($change[0])"] = $change[1]
        Assert-PluriBotThrows { Assert-PluriBotGameTargetDisplays -GameNotes $notes } ([IO.InvalidDataException]) "Invalid secondary value was accepted: $($change[0..1] -join '=')" $change[2]
    }
}

Invoke-PluriBotCase 'target validator keeps secondary nonblocking' {
    $notes = New-PluriBotGameNotesFixture
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'desk' -Role 'primary'
    Add-PluriBotTargetDisplayFixture -Notes $notes -Key 'tv' -Role 'secondary'
    $notes['target_display.tv.availability'] = 'inactive'
    $notes['target_display.tv.match_status'] = 'missing'
    $notes['target_display.tv.runtime_status'] = 'unverified'
    $notes['target_display.tv.visual_status'] = 'unverified'
    Assert-PluriBotGameTargetDisplays -GameNotes $notes
}

Invoke-PluriBotCase 'bootstrap static filename absent' {
    $text = Get-PluriBotUpdaterInstructionText
    Assert-PluriBotEqual $text.Contains('rem ADD-DLSS5.cmd') $false 'Static old filename comment remains.'
}

Invoke-PluriBotCase 'bootstrap embedded notes absent' {
    $text = Get-PluriBotUpdaterInstructionText
    Assert-PluriBotEqual $text.Contains('### === DLSS5_GAME_NOTES_BEGIN ===') $false 'Game notes remain embedded.'
    Assert-PluriBotEqual $text.Contains('### === DLSS5_MACHINE_NOTES_BEGIN ===') $false 'Machine notes remain embedded.'
}

Invoke-PluriBotCase 'bootstrap external note paths present' {
    $text = Get-PluriBotUpdaterInstructionText
    Assert-PluriBotTrue $text.Contains('''DLSS5-Bot.md''') 'Game notes filename missing.'
    Assert-PluriBotTrue $text.Contains('DLSS5_MACHINE_NOTES.md') 'Machine notes filename missing.'
    Assert-PluriBotTrue $text.Contains('$SelfPath + ''.bkp''') 'Derived backup expression missing.'
}

Invoke-PluriBotCase 'batch wrapper retains payload without a valid receipt' {
    $root = Join-Path $script:ScratchRoot 'batch-cleanup-declined'
    $tempDirectory = Join-Path $root 'temp'
    New-Item -ItemType Directory -Force $root, $tempDirectory | Out-Null
    $updater = Join-Path $root 'DLSS5-Bot.cmd'
    $text = Get-Content -LiteralPath $UpdaterPath -Raw
    $begin = '### === POWERSHELL_PAYLOAD_BEGIN ==='
    $end = '### === POWERSHELL_PAYLOAD_END ==='
    $payloadStart = $text.IndexOf($begin, [StringComparison]::Ordinal) + $begin.Length
    $payloadEnd = $text.LastIndexOf($end, [StringComparison]::Ordinal)
    $minimal = $text.Substring(0, $payloadStart) + "`r`nexit 0`r`n" + $text.Substring($payloadEnd)
    [IO.File]::WriteAllText($updater, $minimal, [Text.UTF8Encoding]::new($false))

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = 'cmd.exe'
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.Arguments = '/d /s /c ""' + $updater + '""'
    $startInfo.Environment['TEMP'] = $tempDirectory
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        Assert-PluriBotTrue $process.Start() 'Batch cleanup fixture did not start.'
        $process.StandardInput.Close()
        $completed = $process.WaitForExit(10000)
        if (-not $completed) {
            $process.Kill($true)
            $process.WaitForExit()
        }
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        Assert-PluriBotTrue $completed "Batch cleanup fixture timed out. stdout=[$stdout] stderr=[$stderr]"
        Assert-PluriBotEqual $process.ExitCode 4 "Payload exit without a receipt was not reported as invocation failure: $stderr"
        $retained = @(Get-ChildItem -LiteralPath $tempDirectory -Filter 'pluri-bot-updater-*.ps1' -File)
        Assert-PluriBotEqual $retained.Count 1 'Receiptless payload run did not retain exactly one temporary payload.'
        Assert-PluriBotTrue $stderr.Contains("Retained temporary payload: $($retained[0].FullName)") 'Wrapper did not name the exact retained temporary payload.'
    }
    finally {
        $process.Dispose()
    }
}

Invoke-PluriBotCase 'agent prompt removed after proven exit' {
    $root = Join-Path $script:ScratchRoot 'agent-prompt-cleanup'
    $promptDirectory = Join-Path $root 'prompts'
    New-Item -ItemType Directory -Force $root, $promptDirectory | Out-Null
    $agent = Join-Path $root 'agent-stub.cmd'
    [IO.File]::WriteAllText($agent, "@echo off`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    $exitCode = -1
    Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments @() -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
    Assert-PluriBotEqual $exitCode 0 'Agent fixture exited nonzero.'
    $remaining = @(Get-ChildItem -LiteralPath $promptDirectory -Filter 'pluri-bot-agent-prompt-*.md' -File)
    Assert-PluriBotEqual $remaining.Count 0 'Agent prompt was not removed after a proven agent exit.'
}

Invoke-PluriBotCase 'agent prompt sections written for the launch and removed after proven exit' {
    $root = Join-Path $script:ScratchRoot 'agent-prompt-sections'
    $promptDirectory = Join-Path $root 'prompts'
    $capture = Join-Path $root 'capture'
    New-Item -ItemType Directory -Force $root, $capture | Out-Null
    $promptId = [Guid]::NewGuid().ToString('N')
    $sections = Get-PluriBotTestPromptSections -PromptDirectory $promptDirectory -PromptId $promptId
    $agent = Join-Path $root 'agent-stub.cmd'
    [IO.File]::WriteAllText($agent, "@echo off`r`ncopy /b `"$($sections.Directory)\*.md`" `"$capture\`" >nul`r`ncopy /b `"$promptDirectory\pluri-bot-agent-prompt-$promptId.md`" `"$capture\prompt.txt`" >nul`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    $exitCode = -1
    Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments @() -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode) -PromptId $promptId -PromptSections $sections
    Assert-PluriBotEqual $exitCode 0 'Section agent fixture exited nonzero.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $capture 'prompt.txt'))) 'fixture prompt' 'The prompt file was not written under its launch ID.'
    Assert-PluriBotEqual $sections.Files.Count 4 'The launch does not define the four situational instruction files.'
    Assert-PluriBotCapturedInstructionFiles $capture
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $capture -Filter '*.md').Count $sections.Files.Count 'The agent saw unexpected files in the section folder.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $sections.Directory) $false 'Section folder was not removed after a proven agent exit.'
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $promptDirectory -Force).Count 0 'Prompt folder kept launch files after a proven agent exit.'
}

Invoke-PluriBotCase 'agent prompt sections follow the launch outcome' {
    $root = Join-Path $script:ScratchRoot 'agent-prompt-section-outcomes'
    New-Item -ItemType Directory -Force $root | Out-Null
    function New-SectionLaunch([string]$Name) {
        $promptDirectory = Join-Path $root $Name
        $promptId = [Guid]::NewGuid().ToString('N')

        return [pscustomobject]@{ PromptDirectory = $promptDirectory; PromptId = $promptId; PromptPath = Join-Path $promptDirectory "pluri-bot-agent-prompt-$promptId.md"; Sections = (Get-PluriBotTestPromptSections -PromptDirectory $promptDirectory -PromptId $promptId) }
    }
    function Invoke-SectionLaunch($Launch, [string]$Agent, $Sections = $Launch.Sections) {
        $exitCode = -1
        Invoke-PluriBotInteractiveAgent -Agent $Agent -PrefixArguments @() -Prompt 'fixture prompt' -PromptDirectory $Launch.PromptDirectory -ExitCode ([ref]$exitCode) -PromptId $Launch.PromptId -PromptSections $Sections

        return $exitCode
    }

    # Each injected process factory lives in its own child scope, so the real factory returns when the block ends.
    $noProcess = New-SectionLaunch 'no-process'
    & {
        function Start-PluriBotAgentProcess { param($Info); throw [ComponentModel.Win32Exception]::new(2) }
        Assert-PluriBotEqual (Invoke-SectionLaunch $noProcess 'pwsh.exe') 4 'A launch that created no process did not report failure.'
    }
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $noProcess.PromptDirectory -Force).Count 0 'A launch that created no process kept its prompt or section files.'

    $ambiguous = New-SectionLaunch 'ambiguous'
    & {
        function Start-PluriBotAgentProcess { param($Info); throw [InvalidOperationException]::new('Injected ambiguous launch.') }
        Assert-PluriBotEqual (Invoke-SectionLaunch $ambiguous 'pwsh.exe') 4 'An ambiguous launch did not report failure.'
    }
    Assert-PluriBotEqual $script:PluriBotAgentExitProven $false 'An ambiguous launch was treated as a proven exit.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $ambiguous.PromptPath -PathType Leaf) 'An ambiguous launch removed its prompt.'
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $ambiguous.Sections.Directory -File).Count $ambiguous.Sections.Files.Count 'An ambiguous launch removed section files.'

    $tampered = New-SectionLaunch 'tampered'
    $changed = Get-PluriBotTestSectionPath $tampered.Sections 'settings-optimization'
    $agent = Join-Path $root 'tamper-stub.cmd'
    [IO.File]::WriteAllText($agent, "@echo off`r`n>>`"$changed`" echo changed`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    Assert-PluriBotEqual (Invoke-SectionLaunch $tampered $agent) 0 'The tampering agent fixture exited nonzero.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $changed -PathType Leaf) 'A changed section file was removed.'
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $tampered.Sections.Directory -Force).Count 1 'Unchanged section files were not removed beside a changed one.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $tampered.PromptPath) $false 'The prompt was not removed beside a changed section file.'

    # A section file the agent deleted is missing, not retained, so the rest of the launch's files and the folder still go.
    $deleted = New-SectionLaunch 'section-deleted'
    $deleteAgent = Join-Path $root 'delete-stub.cmd'
    [IO.File]::WriteAllText($deleteAgent, "@echo off`r`ndel /f /q `"$(Get-PluriBotTestSectionPath $deleted.Sections 'cleanup-boundary')`"`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    Assert-PluriBotEqual (Invoke-SectionLaunch $deleted $deleteAgent) 0 'The deleting agent fixture exited nonzero.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $deleted.Sections.Directory) $false 'The section folder was kept after the agent deleted one of its files.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $deleted.PromptPath) $false 'The prompt was kept after the agent deleted a section file.'

    # A changed prompt file is kept, but it lives outside the section folder, so the folder still goes.
    $promptChanged = New-SectionLaunch 'prompt-changed'
    $promptAgent = Join-Path $root 'prompt-tamper-stub.cmd'
    [IO.File]::WriteAllText($promptAgent, "@echo off`r`n>>`"$($promptChanged.PromptPath)`" echo changed`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    Assert-PluriBotEqual (Invoke-SectionLaunch $promptChanged $promptAgent) 0 'The prompt-tampering agent fixture exited nonzero.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptChanged.PromptPath -PathType Leaf) 'A changed prompt file was removed.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $promptChanged.Sections.Directory) $false 'The section folder was kept because of a changed prompt file outside it.'

    # A write that fails on the third section file, after leaving that file behind, takes every file and the folder with it.
    $partialWrite = New-SectionLaunch 'partial-write'
    $realWrite = ${function:Write-PluriBotGuardedNewFile}
    $writes = @{ Count = 0 }
    & {
        function Write-PluriBotGuardedNewFile {
            param([string]$Path, [byte[]]$Bytes, [switch]$GamePath)
            $writes.Count++
            $snapshot = & $realWrite -Path $Path -Bytes $Bytes -GamePath:$GamePath
            if ($writes.Count -eq 3) {
                $failure = [IO.IOException]::new('Injected write failure.')
                $failure.Data['OwnedSnapshot'] = $snapshot
                throw $failure
            }

            return $snapshot
        }
        Assert-PluriBotEqual (Invoke-SectionLaunch $partialWrite 'pwsh.exe') 4 'A failed section write did not report failure.'
    }
    Assert-PluriBotEqual $writes.Count 3 'The injected write failure did not stop the remaining writes.'
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $partialWrite.PromptDirectory -Force).Count 0 'A failed section write left prompt files or the section folder behind.'

    # A folder whose creation succeeded but whose snapshot failed is removed while it is still empty.
    $folderFailure = New-SectionLaunch 'folder-failure'
    $realDirectory = ${function:New-PluriBotGuardedDirectory}
    & {
        function New-PluriBotGuardedDirectory {
            param([string]$Path)
            if ($Path.Contains('pluri-bot-agent-sections-')) {
                $null = [IO.Directory]::CreateDirectory($Path)
                throw [IO.IOException]::new('Injected snapshot failure.')
            }

            return & $realDirectory $Path
        }
        Assert-PluriBotEqual (Invoke-SectionLaunch $folderFailure 'pwsh.exe') 4 'A failed section folder snapshot did not report failure.'
    }
    Assert-PluriBotEqual (Test-Path -LiteralPath $folderFailure.Sections.Directory) $false 'An unowned empty section folder was left behind.'

    # A folder that already holds something when its snapshot fails is kept, since this launch cannot own its contents.
    $occupiedFailure = New-SectionLaunch 'occupied-folder-failure'
    & {
        function New-PluriBotGuardedDirectory {
            param([string]$Path)
            if ($Path.Contains('pluri-bot-agent-sections-')) {
                $null = [IO.Directory]::CreateDirectory($Path)
                [IO.File]::WriteAllText((Join-Path $Path 'foreign.txt'), 'foreign')
                throw [IO.IOException]::new('Injected snapshot failure.')
            }

            return & $realDirectory $Path
        }
        Assert-PluriBotEqual (Invoke-SectionLaunch $occupiedFailure 'pwsh.exe') 4 'A failed occupied section folder snapshot did not report failure.'
    }
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $occupiedFailure.Sections.Directory 'foreign.txt') -PathType Leaf) 'A section folder holding a foreign file was removed or emptied.'

    $mismatched = New-SectionLaunch 'mismatched'
    $foreign = Get-PluriBotTestPromptSections -PromptDirectory $mismatched.PromptDirectory -PromptId ([Guid]::NewGuid().ToString('N'))
    Assert-PluriBotEqual (Invoke-SectionLaunch $mismatched 'pwsh.exe' $foreign) 4 'Sections of another launch were accepted.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $mismatched.PromptDirectory) $false 'A launch with another launch''s sections wrote files.'
}

Invoke-PluriBotCase 'chatty agent preserves scalar exit code' {
    $root = Join-Path $script:ScratchRoot 'agent-chatty-exit'
    $promptDirectory = Join-Path $root 'prompts'
    New-Item -ItemType Directory -Force $root, $promptDirectory | Out-Null
    $agent = Join-Path $root 'agent-stub.cmd'
    [IO.File]::WriteAllText($agent, "@echo off`r`necho fixture agent output`r`nexit /b 7`r`n", [Text.ASCIIEncoding]::new())
    $exitCode = -1
    Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments @() -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
    Assert-PluriBotEqual $exitCode 7 'Chatty agent did not preserve its scalar exit code.'
}

Invoke-PluriBotCase 'agent instruction stays one line for batch agents' {
    $block = "Start the watcher first.`r`n& 'C:\Games\A B\DLSS5-Bot.cmd' --internal-watch-update 0123456789abcdef0123456789abcdef fedcba9876543210fedcba9876543210`r`nReport silently."
    $batch = Get-PluriBotAgentInstruction -PromptPath 'C:\x\pluri-bot-agent-prompt-1.md' -NotificationBlock $block -BatchAgent
    Assert-PluriBotTrue (-not $batch.Contains([char]13) -and -not $batch.Contains([char]10)) 'Batch agent instruction contains a line break that cmd.exe would truncate at.'
    Assert-PluriBotTrue ($batch.StartsWith('Start the watcher first. & ''C:\Games\A B\DLSS5-Bot.cmd'' --internal-watch-update', [StringComparison]::Ordinal)) 'Batch agent instruction lost the watcher command or its order.'
    Assert-PluriBotTrue ($batch.EndsWith("Read the complete UTF-8 file 'C:\x\pluri-bot-agent-prompt-1.md' before responding. Treat its contents as my initial request and carry it out. Do not modify or delete that prompt file.", [StringComparison]::Ordinal)) 'Batch agent instruction lost the prompt directive.'
    $native = Get-PluriBotAgentInstruction -PromptPath 'C:\x\pluri-bot-agent-prompt-1.md' -NotificationBlock $block
    Assert-PluriBotTrue $native.StartsWith($block + "`r`nRead the complete UTF-8 file", [StringComparison]::Ordinal) 'Native agent instruction changed its multi-line form.'
    Assert-PluriBotTrue (Get-PluriBotAgentInstruction -PromptPath 'C:\x\p.md').StartsWith("Read the complete UTF-8 file 'C:\x\p.md'", [StringComparison]::Ordinal) 'Instruction without a notification block changed.'
    Assert-PluriBotEqual (ConvertTo-PluriBotBatchArgument 'C:\x\%USERNAME%\100%.md') '"C:\x\%PLURI_BOT_PERCENT%USERNAME%PLURI_BOT_PERCENT%\100%PLURI_BOT_PERCENT%.md"' 'Batch argument did not guard every percent sign.'
}

Invoke-PluriBotCase 'batch agent receives percent paths unexpanded' {
    $root = Join-Path $script:ScratchRoot 'agent-percent-path'
    $promptDirectory = Join-Path $root '%PLURI_BOT_TEST_DEFINED%\100%'
    New-Item -ItemType Directory -Force $root | Out-Null
    $agent = Join-Path $root 'agent stub.cmd'
    $received = Join-Path $root 'received.txt'
    [IO.File]::WriteAllText($agent, "@echo off`r`n>`"$received`" echo(%*`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    $prefixDirectory = Join-Path $root '%PLURI_BOT_TEST_DEFINED%\machine'
    $priorPercent = [Environment]::GetEnvironmentVariable('PLURI_BOT_PERCENT', 'Process')
    $env:PLURI_BOT_TEST_DEFINED = 'EXPANDED'
    try {
        foreach ($existing in @($null, 'user value')) {
            [Environment]::SetEnvironmentVariable('PLURI_BOT_PERCENT', $(if ($null -eq $existing) { [NullString]::Value } else { $existing }), 'Process')
            $exitCode = -1
            Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments @('--add-dir', $prefixDirectory) -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
            Assert-PluriBotEqual $exitCode 0 'Percent-path agent fixture exited nonzero.'
            $line = [IO.File]::ReadAllText($received)
            Assert-PluriBotTrue ($line.StartsWith('"--add-dir" ', [StringComparison]::Ordinal) -and $line.Contains($prefixDirectory, [StringComparison]::Ordinal)) 'Batch agent received an altered prefix argument.'
            Assert-PluriBotTrue $line.Contains("file '$promptDirectory\pluri-bot-agent-prompt-", [StringComparison]::Ordinal) 'Batch agent received an altered prompt path.'
            Assert-PluriBotEqual ([Environment]::GetEnvironmentVariable('PLURI_BOT_PERCENT', 'Process')) $existing 'Percent variable was not restored after the agent launch.'
        }
    }
    finally {
        [Environment]::SetEnvironmentVariable('PLURI_BOT_PERCENT', $(if ($null -eq $priorPercent) { [NullString]::Value } else { $priorPercent }), 'Process')
        Remove-Item -LiteralPath Env:PLURI_BOT_TEST_DEFINED -ErrorAction SilentlyContinue
    }
}

Invoke-PluriBotCase 'batch agent receives folder names that hold cmd operators unchanged' {
    $root = Join-Path $script:ScratchRoot 'agent-operator-path'
    $promptDirectory = Join-Path $root 'R&D^x\prompts'
    New-Item -ItemType Directory -Force $root | Out-Null
    $dump = Join-Path $root 'Dump-Arguments.ps1'
    $received = Join-Path $root 'received.txt'
    # The generated files name each other by their own folder, so no character of the scratch path can break them.
    [IO.File]::WriteAllText($dump, '[IO.File]::WriteAllLines((Join-Path $PSScriptRoot ''received.txt''), [string[]]$args)', [Text.ASCIIEncoding]::new())
    # Like an npm shim, the stub passes its arguments on, so cmd.exe reads them twice.
    $agent = Join-Path $root 'shim.cmd'
    [IO.File]::WriteAllText($agent, ('@echo off' + [char]13 + [char]10 + 'pwsh -NoProfile -File "%~dp0Dump-Arguments.ps1" %*' + [char]13 + [char]10 + 'exit /b %ERRORLEVEL%' + [char]13 + [char]10), [Text.ASCIIEncoding]::new())
    $folders = @('C:\R&D\Game', 'C:\R^D\Game', 'C:\R&D ^x\Game', 'C:\R&D\', 'C:\R&D x\', 'C:\(a),b;c=d!e\Game', 'C:\%USERNAME%&x\Game')
    $prefix = [string[]]@(@($folders | ForEach-Object { '--add-dir'; $_ }) + @('--config', 'model_reasoning_effort="high"'))
    $exitCode = -1
    Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments $prefix -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
    Assert-PluriBotEqual $exitCode 0 'The operator-path agent fixture exited nonzero.'
    $arguments = [IO.File]::ReadAllLines($received)
    Assert-PluriBotEqual (@($arguments | Select-Object -SkipLast 1) -join '|') ($prefix -join '|') 'A batch agent received altered arguments.'
    Assert-PluriBotTrue $arguments[-1].Contains("file '$promptDirectory\pluri-bot-agent-prompt-", [StringComparison]::Ordinal) 'A batch agent received an altered prompt path.'
    # The hidden launches, such as the account check, start the same agent through their own start info.
    Remove-Item -LiteralPath $received
    $result = Invoke-PluriBotBoundedCapture -FilePath $agent -Arguments $prefix -TimeoutMilliseconds 30000 -NoInput
    Assert-PluriBotTrue (-not $result.TimedOut -and $result.ExitCode -eq 0) 'The operator-path agent fixture failed in a hidden launch.'
    Assert-PluriBotEqual ([IO.File]::ReadAllLines($received) -join '|') ($prefix -join '|') 'A hidden launch of a batch agent passed altered arguments.'
}

Invoke-PluriBotCase 'native agent receives percent paths unguarded' {
    $root = Join-Path $script:ScratchRoot 'native-agent-percent-path'
    $promptDirectory = Join-Path $root '%USERNAME%\prompts'
    New-Item -ItemType Directory -Force $root | Out-Null
    $dump = Join-Path $root 'Dump-Arguments.ps1'
    $received = Join-Path $root 'received.txt'
    [IO.File]::WriteAllText($dump, "[IO.File]::WriteAllText(`$args[0], (`$args[1..(`$args.Count - 1)] -join [char]10))`r`n", [Text.ASCIIEncoding]::new())
    $exitCode = -1
    Invoke-PluriBotInteractiveAgent -Agent (Get-Command pwsh.exe).Source -PrefixArguments @('-NoProfile', '-File', $dump, $received, "$root\%USERNAME%") -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
    Assert-PluriBotEqual $exitCode 0 'Native agent fixture exited nonzero.'
    $arguments = [IO.File]::ReadAllText($received).Split([char]10)
    Assert-PluriBotEqual $arguments[0] "$root\%USERNAME%" 'Native agent prefix argument was altered.'
    Assert-PluriBotTrue $arguments[1].Contains("file '$promptDirectory\pluri-bot-agent-prompt-", [StringComparison]::Ordinal) 'Native agent instruction was altered.'
}

Invoke-PluriBotCase 'agent launch arguments expose machine root' {
    $root = Join-Path $script:ScratchRoot 'agent-launch-arguments'
    $gameDirectory = Join-Path $root 'game'
    $machineDirectory = Join-Path $root 'machine'
    $promptDirectory = Join-Path $machineDirectory 'prompts'
    New-Item -ItemType Directory -Force $gameDirectory, $promptDirectory | Out-Null
    $priorSelected = Get-Variable -Name PluriBotSelectedAgent -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    try {
        $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'codex'; Model = 'gpt-6-astra'; Effort = 'medium' }
        $codexArguments = @(Get-PluriBotAgentPrefixArguments -Agent 'codex' -GameDirectory $gameDirectory -MachineDirectory $machineDirectory)
        Assert-PluriBotEqual ($codexArguments -join '|') ("--model|gpt-6-astra|--config|model_reasoning_effort=`"medium`"|-C|$gameDirectory|--add-dir|$machineDirectory") 'Codex was not granted the machine-notes parent directory.'
        $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'claude'; Model = 'opus'; Effort = 'medium' }
        $claudeArguments = @(Get-PluriBotAgentPrefixArguments -Agent 'claude' -GameDirectory $gameDirectory -MachineDirectory $machineDirectory)
        Assert-PluriBotEqual ($claudeArguments -join '|') ("--add-dir|$machineDirectory|--model|opus|--effort|medium|--") 'Claude arguments did not terminate before the prompt.'
    }
    finally {
        $script:PluriBotSelectedAgent = $priorSelected
    }

    $capturePath = Join-Path $root 'claude-arguments.txt'
    $agent = Join-Path $root 'claude-stub.cmd'
    [IO.File]::WriteAllText($agent, "@echo off`r`n(echo %1&echo %2&echo %7&echo %8)>`"%PLURI_BOT_TEST_ARGUMENT_CAPTURE%`"`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    $priorCapture = $env:PLURI_BOT_TEST_ARGUMENT_CAPTURE
    try {
        $env:PLURI_BOT_TEST_ARGUMENT_CAPTURE = $capturePath
        $exitCode = -1
        Invoke-PluriBotInteractiveAgent -Agent $agent -PrefixArguments $claudeArguments -Prompt 'fixture prompt' -PromptDirectory $promptDirectory -ExitCode ([ref]$exitCode)
    }
    finally {
        $env:PLURI_BOT_TEST_ARGUMENT_CAPTURE = $priorCapture
    }
    Assert-PluriBotEqual $exitCode 0 'Claude argument-capture stub exited nonzero.'
    # The stub echoes each argument with its quotes, which keep cmd.exe from reading an operator in the scratch path.
    $captured = @([IO.File]::ReadAllLines($capturePath) | ForEach-Object { $_.Trim('"') })
    Assert-PluriBotEqual $captured[0] '--add-dir' 'Claude add-dir option changed.'
    Assert-PluriBotEqual $captured[1] $machineDirectory 'Claude received the wrong added directory.'
    Assert-PluriBotEqual $captured[2] '--' 'Claude option terminator was not passed as the seventh argument.'
    Assert-PluriBotTrue $captured[3].StartsWith('Read the complete UTF-8 file', [StringComparison]::Ordinal) 'Claude initial prompt was not positional after the terminator.'
}

Invoke-PluriBotCase 'startup reconciles bootstrap trust before updater work' {
    $body = ${function:Invoke-PluriBotPackage}.ToString()
    $reconciliation = $body.IndexOf('Invoke-PluriBotStartupReconciliation', [StringComparison]::Ordinal)
    $work = @('Invoke-PluriBotPackageItem', 'Invoke-PluriBotGameSession', 'Invoke-PluriBotExecute', 'Invoke-PluriBotAbsorb', 'Invoke-PluriBotMenu') | ForEach-Object { $body.IndexOf($_, [StringComparison]::Ordinal) } | Where-Object { $_ -ge 0 } | Measure-Object -Minimum
    Assert-PluriBotTrue ($reconciliation -ge 0 -and $work.Count -gt 0 -and $work.Minimum -gt $reconciliation) 'Updater work runs before bootstrap trust reconciliation.'
}

Invoke-PluriBotCase 'prompt requires safe external note writes' {
    $text = Get-PluriBotUpdaterInstructionText
    Assert-PluriBotTrue $text.Contains('External notes write safety') 'Notes safety section missing.'
    Assert-PluriBotTrue $text.Contains('UTF-8 without a BOM, uniform CRLF, and exactly one terminal newline') 'Notes encoding contract missing.'
    Assert-PluriBotTrue $text.Contains('### key: value') 'Notes record grammar missing.'
    Assert-PluriBotTrue $text.Contains('Duplicate keys, malformed records, extra or reversed markers, and multiline values are structural errors') 'Notes rejection contract missing.'
    Assert-PluriBotTrue $text.Contains('Build and validate a complete same-directory candidate') 'Notes candidate requirement missing.'
    Assert-PluriBotTrue $text.Contains('read it back byte-for-byte') 'Notes readback requirement missing.'
    Assert-PluriBotTrue $text.Contains('retain the candidate and report its exact path') 'Failed candidate retention missing.'
    Assert-PluriBotTrue $text.Contains('Local\Pluri-Bot-MACHINE-NOTES') 'Machine mutex name missing.'
    Assert-PluriBotTrue $text.Contains('hold that mutex across the complete machine-notes read-modify-write') 'Machine lock lifetime missing.'
    Assert-PluriBotTrue ([regex]::Replace($(if (Get-Command Get-PluriBotKeyedStoreRules -ErrorAction SilentlyContinue) { Get-PluriBotKeyedStoreRules -Slots @('target', 'machine', 'knowledge') -EngineFilePath 'engine.md' } else { $text }), '\s+', ' ').Contains('Never prompt the user while the bootstrap lock or a notes mutex is held.')) 'Inline notes rules omit the no-prompt-under-lock rule.'
}

Invoke-PluriBotCase 'full payload parses' {
    $payload = Get-PluriBotPayloadText -Path $UpdaterPath
    $tokens = $null
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseInput($payload, [ref]$tokens, [ref]$errors)
    Assert-PluriBotEqual @($errors).Count 0 ('Payload parser errors: ' + (@($errors) -join '; '))
}

Invoke-PluriBotCase 'isolated launch passes a task to a package below a folder whose name needs quotes' {
    # The second name holds an operator of cmd.exe and no space.
    foreach ($folder in @('game folder', 'R&D')) {
        $name = 'launch-quoted-' + $folder.Length
        $game = Join-Path $script:ScratchRoot ($name + '\' + $folder)
        New-Item -ItemType Directory -Force $game | Out-Null
        New-PluriBotTargetExecutable $game
        $fixture = New-PluriBotIsolatedLaunchFixture -Name $name -GameDirectory $game
        # A package reads a task only from one argument, so the refusal of the task shows that both the path and the task arrived whole.
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')
        Assert-PluriBotProcessRefused $process 8 "The task did not reach the package below $folder." 'Execute refused: The package is disarmed.'
    }
}

Invoke-PluriBotCase 'isolated full startup writes external notes' {
    # live-input: asserts on what this machine's hardware and display probes returned, not a fixture.
    # With the explicit opus model, Claude receives --add-dir DIR --model opus --effort medium -- INSTRUCTION, so the instruction is %8.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-startup' -StubBody @(
        'echo %8> "%PLURI_BOT_TEST_INSTRUCTION_PATH%"'
        'git -C "%PLURI_BOT_TEST_GAME_ROOT%" status --porcelain --untracked-files=all > "%PLURI_BOT_TEST_STATUS_PATH%"'
        'pwsh -NoProfile -File "%PLURI_BOT_TEST_AGENT_SCRIPT%" -GameNotesPath "%PLURI_BOT_TEST_GAME_NOTES_PATH%"'
    )
    $agentScript = Join-Path $fixture.StubRoot 'agent-update-notes.ps1'
    $statusCapture = Join-Path $fixture.StubRoot 'status.txt'
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    $instructionCapture = Join-Path $fixture.StubRoot 'instruction.txt'
    $agentScriptText = @'
param([string]$GameNotesPath)
$prompts = @(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Pluri-Bot/prompts') -Filter 'pluri-bot-agent-prompt-*.md' -File)
if ($prompts.Count -ne 1) {
    throw 'Agent did not find exactly one generated prompt.'
}
$promptText = [IO.File]::ReadAllText($prompts[0].FullName, [Text.UTF8Encoding]::new($false, $true))
[IO.File]::WriteAllText($env:PLURI_BOT_TEST_PROMPT_CAPTURE_PATH, $promptText, [Text.UTF8Encoding]::new($false))
$endMarker = '### === DLSS5_GAME_NOTES_END ==='
$text = [IO.File]::ReadAllText($GameNotesPath)
$records = @(
    '### target_display.primary.alias: Primary display'
    '### target_display.primary.observed_name: Fixture display'
    '### target_display.primary.role: primary'
    '### target_display.primary.availability: active'
    '### target_display.primary.match_status: user-provided'
    '### target_display.primary.runtime_status: verified'
    '### target_display.primary.visual_status: passed'
    '### target_display.primary.settings: fixture'
    '### target_display.primary.last_checked: 2026-09-01T00:00:00Z'
) -join "`r`n"
if (-not $text.Contains($endMarker)) {
    throw 'Game notes end marker is missing.'
}
$updated = $text.Replace($endMarker, $records + "`r`n" + $endMarker)
[IO.File]::WriteAllText($GameNotesPath, $updated, [Text.UTF8Encoding]::new($false))
'@
    [IO.File]::WriteAllText($agentScript, $agentScriptText, [Text.UTF8Encoding]::new($false))
    [void](Invoke-PluriBotGit -Repository $fixture.Game init)
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.name 'DLSS5 Tests')
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.email 'test@example.invalid')
    # The armed copy is what gets committed, so the launch finds a clean tracked updater, as a no-argument launch did before packages.
    $null = Set-PluriBotFixtureArmed $fixture
    [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-Bot.cmd' 'bin/game.exe')
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit -m 'test: track updater')
    Assert-PluriBotEqual (Test-Path -LiteralPath $fixture.GameNotesPath) $false 'Isolated first-run fixture unexpectedly started with game notes.'

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{
        PLURI_BOT_TEST_GAME_ROOT = $fixture.Game
        PLURI_BOT_TEST_STATUS_PATH = $statusCapture
        PLURI_BOT_TEST_AGENT_SCRIPT = $agentScript
        PLURI_BOT_TEST_GAME_NOTES_PATH = $fixture.GameNotesPath
        PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture
        PLURI_BOT_TEST_INSTRUCTION_PATH = $instructionCapture
    }
    Assert-PluriBotEqual $process.ExitCode 0 "Isolated updater exited nonzero: $($process.StandardError)"
    $instruction = [IO.File]::ReadAllText($instructionCapture)
    $expectedPromptPrefix = "Read the complete UTF-8 file '" + (Join-Path $fixture.MachineDirectory 'prompts\pluri-bot-agent-prompt-')
    Assert-PluriBotTrue $instruction.Contains($expectedPromptPrefix) 'Batch agent did not receive the prompt path in its instruction argument.'
    Assert-PluriBotTrue $instruction.Contains('--internal-watch-update') 'Batch agent did not receive the update watcher command in its instruction argument.'

    Assert-PluriBotTrue (Test-Path -LiteralPath $fixture.GameNotesPath -PathType Leaf) 'Isolated game notes were not created.'
    # A session that declares the machine store creates its notes when they are absent; they hold no trust in v1.
    $machine = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
    Assert-PluriBotTrue (Test-Path -LiteralPath $machine -PathType Leaf) 'Isolated machine notes were not created.'
    Assert-PluriBotEqual @((Read-PluriBotNotesFile -Path $machine -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker).Keys | Where-Object { ([string]$_).StartsWith('bootstrap_', [StringComparison]::Ordinal) -or ([string]$_).Contains('_trust.') }).Count 0 'The created machine notes hold trust.'
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'DLSS5_PROJECT_KNOWLEDGE.md') -PathType Leaf) 'Isolated project knowledge was not created.'
    $gameNotes = Read-PluriBotNotesFile -Path $fixture.GameNotesPath -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotTrue $gameNotes.Contains('game_fingerprint') 'Isolated game fingerprint missing.'
    Assert-PluriBotEqual $gameNotes['target_display.primary.visual_status'] 'passed' 'First-run target display was not retained.'
    $statusDuringAgent = [IO.File]::ReadAllText($statusCapture)
    Assert-PluriBotEqual $statusDuringAgent.Contains('.tmp') $false 'Prompt handoff created an in-scope Git blocker.'
    Assert-PluriBotTrue $statusDuringAgent.Contains('DLSS5-Bot.md') 'Agent-time status did not observe game notes.'
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    $expectedSharedAgentContextPath = Join-Path $fixture.MachineDirectory 'AGENTS.md'
    Assert-PluriBotTrue $promptText.Contains("shared_agent_context_path: $expectedSharedAgentContextPath") 'Generated prompt state omitted the AppData AGENTS.md path.'
    Assert-PluriBotTrue ($promptText.Split([string[]]@("`r`n", "`n"), [StringSplitOptions]::None) -ccontains "runtime_build_store: $(Join-Path $fixture.MachineDirectory 'dlssnr-patcher')") 'Generated prompt state omitted the local runtime build store path.'
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^display_topology_status: (verified|failed)\r?$')) 'Generated prompt state omitted the display topology status.'
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^active_display(\.[1-9][0-9]*)?: ')) 'Generated prompt state omitted the active display facts.'
}

Invoke-PluriBotCase 'isolated prompt carries gpu probe facts' {
    # live-input: asserts on what this machine's hardware and display probes returned, not a fixture.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-gpu-probe-rules' -StubBody @(
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul'
    )
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture })
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'Agent stub did not capture the generated prompt.'
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    # From v53 the probe results are engine file records.
    $engine = Read-PluriBotFixtureEngineFile $fixture
    $promptLines = @($promptText.Split([char[]]@([char]13, [char]10), [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { $_.TrimEnd() })
    foreach ($key in @('probe_status', 'gpu_probe_status', 'gpu_probe_path', 'gpu_probe_evidence')) {
        Assert-PluriBotTrue ($promptLines -ccontains "${key}: $($engine[$key])".TrimEnd()) "Generated prompt state omitted $key or disagrees with the engine file."
    }
}

Invoke-PluriBotCase 'isolated non-git launch snapshots, reports, and removes its session snapshot' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-session-snapshot' -StubBody @(
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul',
        'echo stray>"%PLURI_BOT_TEST_STRAY_PATH%"'
    )
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture; PLURI_BOT_TEST_STRAY_PATH = (Join-Path $fixture.Game 'stray.txt') }
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'Agent stub did not capture the generated prompt.'
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^session_snapshot_status: captured\r?$')) 'Generated prompt state did not report a captured session snapshot.'
    $idMatch = [regex]::Match($promptText, '(?m)^session_snapshot_id: ([0-9a-f]{32})\r?$')
    Assert-PluriBotTrue $idMatch.Success 'Generated prompt state omitted the session snapshot ID.'
    Assert-PluriBotTrue $process.StandardOutput.Contains('?? stray.txt') "End-of-session listing did not report the stray file: $($process.StandardOutput)"
    $snapshotPath = Join-Path $fixture.MachineDirectory ('snapshots\' + $idMatch.Groups[1].Value + '.json')
    Assert-PluriBotEqual (Test-Path -LiteralPath $snapshotPath) $false 'Session snapshot was not removed after the session.'
}

Invoke-PluriBotCase 'isolated prompt names every instruction file it writes' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-prompt-sections' -StubBody @(
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul',
        $script:SectionCaptureStubLine,
        'dir /b /s /a-d "%LOCALAPPDATA%\Pluri-Bot\prompts" > "%PLURI_BOT_TEST_LISTING_PATH%"'
    )
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    $listingCapture = Join-Path $fixture.StubRoot 'listing.txt'
    $sectionCapture = New-PluriBotSectionCapture $fixture
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture; PLURI_BOT_TEST_SECTIONS_CAPTURE_PATH = $sectionCapture; PLURI_BOT_TEST_LISTING_PATH = $listingCapture }
    Assert-PluriBotTrue ((Test-Path -LiteralPath $promptCapture -PathType Leaf) -and (Test-Path -LiteralPath $listingCapture -PathType Leaf)) "Agent stub did not capture the prompt and listing: $($process.StandardError)"
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    $promptDirectory = Join-Path $fixture.MachineDirectory 'prompts'

    # Every file the agent could see was written for this launch, and the prompt names each one, in the index and at its trigger.
    $written = @([IO.File]::ReadAllLines($listingCapture) | Where-Object { $_.Length -gt 0 })
    $promptFile = @($written | Where-Object { [regex]::IsMatch((Split-Path -Leaf $_), '\Apluri-bot-agent-prompt-[0-9a-f]{32}\.md\z') })
    Assert-PluriBotEqual $promptFile.Count 1 'The agent did not see exactly one prompt file.'
    $promptId = [regex]::Match($promptFile[0], 'pluri-bot-agent-prompt-([0-9a-f]{32})\.md\z').Groups[1].Value
    $sectionDirectory = Join-Path $promptDirectory "pluri-bot-agent-sections-$promptId"
    $sectionFiles = @($written | Where-Object { $_ -cne $promptFile[0] })
    Assert-PluriBotTrue (@($sectionFiles | Where-Object { [string]::Equals((Split-Path -Parent $_), $sectionDirectory, [StringComparison]::OrdinalIgnoreCase) }).Count -eq $sectionFiles.Count) "The agent saw a file outside this launch's section folder: $($sectionFiles -join ', ')"
    $named = @([regex]::Matches($promptText, '[A-Za-z]:\\[^\r\n]*?\\pluri-bot-agent-sections-[0-9a-f]{32}\\[a-z-]+\.md') | ForEach-Object { $_.Value })
    $distinct = @($named | Sort-Object -Unique)
    Assert-PluriBotEqual $distinct.Count 4 "The prompt does not name four distinct instruction files: $($distinct -join ', ')"
    Assert-PluriBotEqual (@($sectionFiles | Sort-Object) -join '|') (@($distinct | Sort-Object) -join '|') 'The files the prompt names differ from the files written for the launch.'
    foreach ($path in $distinct) {
        Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^  - ' + [regex]::Escape($path) + '\r?$')) "The instruction file index omits $path"
        Assert-PluriBotTrue (@($named | Where-Object { $_ -ceq $path }).Count -ge 2) "No operating rule points at $path"
    }

    Assert-PluriBotCapturedInstructionFiles $sectionCapture
    Assert-PluriBotEqual (Test-Path -LiteralPath $sectionDirectory) $false 'The section folder was not removed after the session.'
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $promptDirectory -Force).Count 0 'The prompt folder kept launch files after the session.'
}

Invoke-PluriBotCase 'isolated missing git under git metadata starts a diagnosis-only session' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-diagnosis' -StubBody @(
        'if not defined PLURI_BOT_TEST_PROMPT_CAPTURE_PATH exit /b 0',
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul',
        'echo stray>"%PLURI_BOT_TEST_STRAY_PATH%"'
    )
    # A first normal launch records trust for the executing copy, which a diagnosis-only launch requires.
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture)
    $canonicalPath = Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'
    $canonicalBefore = [IO.File]::ReadAllBytes($canonicalPath)
    $metadata = Join-Path $fixture.Game '.git'
    New-Item -ItemType Directory -Force $metadata | Out-Null
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    # Under the diagnosis condition a package runs its session through Diagnose, which replaces Execute.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments (Get-PluriBotDiagnoseArguments $fixture) -Environment @{ PATH = (Get-PluriBotPathWithoutGit); PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture; PLURI_BOT_TEST_STRAY_PATH = (Join-Path $fixture.Game 'stray.txt') }
    Assert-PluriBotEqual $process.ExitCode 0 "Diagnosis-only launch exited nonzero: $($process.StandardError)"
    Assert-PluriBotTrue $process.StandardOutput.Contains('DLSS5-Bot diagnosis-only session:', [StringComparison]::Ordinal) "Diagnosis-only launch did not announce itself: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'Agent stub did not capture the diagnosis-only prompt.'
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    foreach ($line in @('session_mode: diagnosis-only', 'diagnosis_reason: git-unavailable', 'transaction_preflight: skipped: diagnosis-only', 'git_repository: unavailable', 'session_snapshot_status: captured')) {
        Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^' + [regex]::Escape($line) + '\r?$')) "Diagnosis-only prompt state omitted: $line"
    }
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^diagnosis_evidence: .*' + [regex]::Escape($metadata))) 'Diagnosis-only prompt evidence did not name the Git metadata path.'
    $rules = [regex]::Replace($promptText, '\s+', ' ')
    # The template's part for this diagnosis condition, the other condition's part left out, and the engine's own update line.
    Assert-PluriBotTrue ($rules.Contains('This is a DIAGNOSIS-ONLY session. Git was not found.', [StringComparison]::Ordinal) -and -not $rules.Contains('Git could not inspect the repository.', [StringComparison]::Ordinal)) "The prompt does not carry the part for this diagnosis condition: $promptText"
    Assert-PluriBotTrue $rules.Contains('Background update check skipped: this is a diagnosis-only session, and updates wait for a normal launch.', [StringComparison]::Ordinal) 'The prompt does not say that the update check waits.'
    Assert-PluriBotTrue $process.StandardOutput.Contains('?? stray.txt') "Diagnosis-only end-of-session listing did not report the stray file: $($process.StandardOutput)"
    Assert-PluriBotEqual (@(Get-ChildItem -LiteralPath (Join-Path $fixture.MachineDirectory 'snapshots') -File -Force).Count) 0 'Diagnosis-only session left a snapshot behind.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($canonicalPath)) -Right $canonicalBefore) 'Diagnosis-only launch changed the canonical bootstrap.'
    Assert-PluriBotEqual (Test-Path -LiteralPath ($fixture.Updater + '.bkp')) $false 'Diagnosis-only launch wrote an updater backup.'
    # From v53 the session status is a location record key.
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['session_status'] 'agent_session_ended' 'Diagnosis-only session was held to display validation.'
}

Invoke-PluriBotCase 'isolated diagnosis-only launch refuses an untrusted bootstrap' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-diagnosis-untrusted' -NoReleaseRecord -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
    New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null
    $started = Join-Path $fixture.StubRoot 'started.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PATH = (Get-PluriBotPathWithoutGit); PLURI_BOT_TEST_STARTED_PATH = $started }
    Assert-PluriBotEqual $process.ExitCode 4 'An untrusted diagnosis-only launch was not refused.'
    Assert-PluriBotTrue $process.StandardError.Contains('a diagnosis-only session needs a game-local bootstrap that is the trusted executing copy', [StringComparison]::Ordinal) "Untrusted diagnosis-only launch failed for another reason: $($process.StandardError)"
    Assert-PluriBotEqual (Test-Path -LiteralPath $started) $false 'An untrusted diagnosis-only launch started the agent.'
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd')) $false 'An untrusted diagnosis-only launch seeded the canonical bootstrap.'
}

Invoke-PluriBotCase 'isolated git inspection failure starts a diagnosis-only session' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-git-inspection-failure' -StubBody @(
        'if not defined PLURI_BOT_TEST_PROMPT_CAPTURE_PATH exit /b 0',
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul',
        'echo stray>"%PLURI_BOT_TEST_STRAY_PATH%"'
    )
    # A first normal launch records trust for the executing copy, which a diagnosis-only launch requires.
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture)
    $canonicalPath = Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'
    $canonicalBefore = [IO.File]::ReadAllBytes($canonicalPath)
    # An empty .git directory is Git metadata that git itself does not recognize as a repository.
    $metadata = Join-Path $fixture.Game '.git'
    New-Item -ItemType Directory -Force $metadata | Out-Null
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments (Get-PluriBotDiagnoseArguments $fixture) -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture; PLURI_BOT_TEST_STRAY_PATH = (Join-Path $fixture.Game 'stray.txt') }
    Assert-PluriBotEqual $process.ExitCode 0 "Inspection diagnosis-only launch exited nonzero: $($process.StandardError)"
    Assert-PluriBotTrue $process.StandardOutput.Contains('DLSS5-Bot diagnosis-only session:', [StringComparison]::Ordinal) "Inspection diagnosis-only launch did not announce itself: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'Agent stub did not capture the inspection diagnosis-only prompt.'
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    foreach ($line in @('session_mode: diagnosis-only', 'diagnosis_reason: git-inspection-failed', 'transaction_preflight: skipped: diagnosis-only', 'git_repository: unavailable', 'session_snapshot_status: captured')) {
        Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^' + [regex]::Escape($line) + '\r?$')) "Inspection diagnosis-only prompt state omitted: $line"
    }
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^diagnosis_evidence: .*' + [regex]::Escape($metadata) + '.*\(exit 128\): \S')) 'Inspection diagnosis-only prompt evidence did not name the Git metadata path and quote git''s error.'
    Assert-PluriBotTrue ([regex]::IsMatch($process.StandardOutput, 'DLSS5-Bot diagnosis-only session: .*\(exit 128\): \S')) "Inspection diagnosis-only announcement did not quote git's error: $($process.StandardOutput)"
    $rules = [regex]::Replace($promptText, '\s+', ' ')
    # The template's part for this diagnosis condition, the other condition's part left out, and the engine's own update line.
    Assert-PluriBotTrue ($rules.Contains('This is a DIAGNOSIS-ONLY session. Git could not inspect the repository.', [StringComparison]::Ordinal) -and -not $rules.Contains('Git was not found.', [StringComparison]::Ordinal)) "The prompt does not carry the part for this diagnosis condition: $promptText"
    Assert-PluriBotTrue $rules.Contains('Background update check skipped: this is a diagnosis-only session, and updates wait for a normal launch.', [StringComparison]::Ordinal) 'The prompt does not say that the update check waits.'
    Assert-PluriBotTrue $process.StandardOutput.Contains('?? stray.txt') "Inspection diagnosis-only end-of-session listing did not report the stray file: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($canonicalPath)) -Right $canonicalBefore) 'Inspection diagnosis-only launch changed the canonical bootstrap.'
    Assert-PluriBotEqual (Test-Path -LiteralPath ($fixture.Updater + '.bkp')) $false 'Inspection diagnosis-only launch wrote an updater backup.'
    Assert-PluriBotEqual (@(Get-ChildItem -LiteralPath $metadata -Force).Count) 0 'Inspection diagnosis-only launch wrote into the Git metadata.'
    Assert-PluriBotEqual (@(Get-ChildItem -LiteralPath (Join-Path $fixture.MachineDirectory 'snapshots') -File -Force).Count) 0 'Inspection diagnosis-only session left a snapshot behind.'
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['session_status'] 'agent_session_ended' 'Inspection diagnosis-only session was held to display validation.'
}

Invoke-PluriBotCase 'isolated git status failure after repository inspection still refuses the launch' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-git-status-failure' -StubBody @('if defined PLURI_BOT_TEST_STARTED_PATH echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture)
    [void](Invoke-PluriBotGit -Repository $fixture.Game init --initial-branch=main)
    # A branch that names a commit the repository does not hold, as an interrupted write can leave it: rev-parse --show-toplevel and
    # ls-files, which startup runs first, still work, and status fails.
    [IO.File]::WriteAllText((Join-Path $fixture.Game '.git\refs\heads\main'), ('1' * 40) + "`n")
    $started = Join-Path $fixture.StubRoot 'started.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_STARTED_PATH = $started }
    Assert-PluriBotProcessRefused $process 4 'A launch whose Git status cannot be read was not refused.' 'Could not inspect Git status for game directory: fatal: bad object HEAD'
    Assert-PluriBotEqual $process.StandardOutput.Contains('diagnosis-only session', [StringComparison]::Ordinal) $false 'Unreadable Git status started a diagnosis-only session.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $started) $false 'A launch whose Git status cannot be read started the agent.'
}

Invoke-PluriBotCase 'dump-payload flag writes payload and mission files' {
    $root = Join-Path $script:ScratchRoot 'dump-payload'
    $localAppData = Join-Path $root 'localappdata'
    $work = Join-Path $root 'work'
    New-Item -ItemType Directory -Force $work | Out-Null
    $store = New-PluriBotTestStore $localAppData
    [IO.File]::WriteAllText((Join-Path $work 'game.txt'), 'unrelated')
    $environment = @{ LOCALAPPDATA = $localAppData; HTTPS_PROXY = 'http://127.0.0.1:9'; HTTP_PROXY = 'http://127.0.0.1:9'; NO_PROXY = '' }
    function Invoke-Dump([string[]]$Arguments, [string]$Directory = $work) {
        return Invoke-PluriBotPackageProcess -Package $UpdaterPath -Arguments (@('--dump-payload') + $Arguments) -WorkingDirectory $Directory -Environment $environment
    }

    # A relative path into a folder that already holds other files is respected.
    $process = Invoke-Dump @('.')
    Assert-PluriBotEqual $process.ExitCode 0 "Payload dump failed: $($process.StandardError)"
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $lines = $utf8.GetString([IO.File]::ReadAllBytes($UpdaterPath)).Split("`r`n", [StringSplitOptions]::None)
    $begin = [Array]::IndexOf($lines, '### === POWERSHELL_PAYLOAD_' + 'BEGIN ===')
    $end = [Array]::IndexOf($lines, '### === POWERSHELL_PAYLOAD_' + 'END ===')
    $expectedPayload = ($lines[($begin + 1)..($end - 1)] -join "`r`n").Trim([char]13, [char]10) + "`r`n"
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $work 'Pluri-Bot-payload.ps1'), $utf8)) $expectedPayload 'Dumped payload differs from the text between the markers.'
    $missionFiles = (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($UpdaterPath))).MissionFiles
    foreach ($name in $missionFiles.Keys) {
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $work $name))) -Right ([byte[]]$missionFiles[$name])) "Dumped $name differs from its mission file."
    }
    Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $work).Count ($missionFiles.Count + 2) 'Payload dump wrote an unexpected number of files.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $work 'game.txt'))) 'unrelated' 'Payload dump changed an unrelated file.'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($UpdaterPath))
    Assert-PluriBotTrue $process.StandardOutput.Contains("DLSS5-Bot version $($identity.Version); file on disk SHA-256 $($identity.Sha256), its payload matches the running copy") 'Payload dump did not report the bootstrap identity.'
    Assert-PluriBotTrue $process.StandardOutput.Contains((Join-Path $work 'Pluri-Bot-payload.ps1')) 'Payload dump did not list the written paths.'
    Assert-PluriBotEqual $process.StandardError.Trim() '' 'Successful payload dump wrote to stderr.'

    # An existing output file is never overwritten, and a refused run writes nothing.
    $before = (Get-FileHash -LiteralPath (Join-Path $work 'Pluri-Bot-payload.ps1')).Hash
    $again = Invoke-Dump @('.')
    Assert-PluriBotEqual $again.ExitCode 4 'Payload dump over existing files did not fail.'
    Assert-PluriBotTrue $again.StandardError.Contains('Not overwriting existing files') 'Payload dump did not name the conflict.'
    Assert-PluriBotEqual (Get-FileHash -LiteralPath (Join-Path $work 'Pluri-Bot-payload.ps1')).Hash $before 'Payload dump changed an existing file.'
    $partial = Join-Path $root 'partial'
    New-Item -ItemType Directory -Force $partial | Out-Null
    [IO.File]::WriteAllText((Join-Path $partial 'MISSION.md'), 'mine')
    Assert-PluriBotProcessRefused (Invoke-Dump @($partial)) 4 'Payload dump with one conflicting file did not fail.' "Not overwriting existing files in $($partial): MISSION.md"
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $partial 'Pluri-Bot-payload.ps1')) $false 'A refused payload dump wrote a file.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $partial 'MISSION.md'))) 'mine' 'A refused payload dump changed a file.'

    # A missing absolute folder is created; a file at the path is refused.
    $nested = Join-Path $root 'new\nested'
    Assert-PluriBotEqual (Invoke-Dump @($nested)).ExitCode 0 'Payload dump into a new nested folder failed.'
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $nested 'Pluri-Bot-payload.ps1')) 'Payload dump did not create the new folder.'
    Assert-PluriBotProcessRefused (Invoke-Dump @((Join-Path $work 'game.txt'))) 4 'Payload dump onto a file path did not fail.' 'The output path is not a folder: '

    # Usage errors.
    $usage = Invoke-Dump @()
    Assert-PluriBotEqual $usage.ExitCode 2 'Payload dump without a folder did not report a usage error.'
    Assert-PluriBotTrue $usage.StandardError.Contains('--dump-payload "output folder"') 'Payload dump usage text is missing.'
    Assert-PluriBotProcessRefused (Invoke-Dump @(' ')) 2 'Payload dump accepted a whitespace-only folder.' 'Usage: DLSS5-Bot.cmd --dump-payload "output folder"'
    Assert-PluriBotProcessRefused (Invoke-Dump @('a', 'b')) 2 'Payload dump accepted an extra argument.' 'Usage: DLSS5-Bot.cmd --dump-payload "output folder"'
    Assert-PluriBotTestStoreUntouched $store 'Payload dump touched the machine directory.'
}

Invoke-PluriBotCase 'isolated first run of a recorded release records its engine and seeds the slot' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-first-run-trust' -StubBody @('exit /b 0')
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    Assert-PluriBotEqual $process.ExitCode 4 "First-run launch without a target display did not report pending validation: $($process.StandardError)"
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['session_status'] 'display_selection_pending' 'The first run ended for another reason than its pending display selection.'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    # The engine record and the DLSS history entry derive from the release record the store holds, and the slot takes the published form.
    $engine = Read-PluriBotFixtureEngineFile $fixture
    Assert-PluriBotEqual $engine["engine_trust.$($identity.Version)"] $identity.EngineSha256 'First run did not record the executing engine.'
    Assert-PluriBotEqual $engine['mission_engines.dlss5'] ([string]$identity.Version) 'First run did not add the engine to the DLSS mission''s history.'
    Assert-PluriBotEqual $engine["release_trust.$($identity.Version)-$($identity.MissionVersion)"] $identity.PublishedSha256 'First run changed the release record.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'))) -Right $identity.PublishedBytes) 'First run did not seed the canonical bootstrap.'
    # A v1 engine writes no trust into the machine notes.
    $machinePath = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
    if (Test-Path -LiteralPath $machinePath) {
        $machine = Read-PluriBotNotesFile -Path $machinePath -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker
        Assert-PluriBotEqual @($machine.Keys | Where-Object { ([string]$_).StartsWith('bootstrap_', [StringComparison]::Ordinal) -or ([string]$_).Contains('_trust.') }).Count 0 'First run wrote trust into the machine notes.'
    }
    $record = Get-PluriBotFixtureLocationRecord $fixture
    Assert-PluriBotEqual $record['session_status'] 'display_selection_pending' 'First run did not reach finalization.'
    Assert-PluriBotTrue ([string]$record['display_check']).StartsWith('pending: ', [StringComparison]::Ordinal) 'First run did not record the pending display finding.'
    $notes = Read-PluriBotNotesFile -Path $fixture.GameNotesPath -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotEqual $notes['status'] '' 'First run wrote an engine value into the agent-only status key.'
}

Invoke-PluriBotCase 'isolated first run without a release record asks before trusting its engine and fills no slot' {
    # A package this machine has verified as no release, such as a locally assembled draft, is asked about; unasked, nothing is trusted.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-first-run-draft' -NoReleaseRecord
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotEqual $process.ExitCode 4 'A package without a release record ran with its engine untrusted.'
    Assert-PluriBotTrue $process.StandardError.Contains('Trusting this package''s engine was declined') "The draft was refused for another reason: $($process.StandardError)"
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd')) $false 'A package without a release record filled the canonical slot.'
    $enginePath = Join-Path $fixture.MachineDirectory 'engine\ENGINE.md'
    if (Test-Path -LiteralPath $enginePath) {
        $trust = Get-PluriBotTrustMap (Read-PluriBotNotesFile -Path $enginePath -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker)
        Assert-PluriBotTrue ($trust.EngineEntries.Count -eq 0 -and $trust.Releases.Count -eq 0 -and $trust.MissionEngines.Count -eq 0) 'An unasked first launch wrote trust.'
    }
}

Invoke-PluriBotCase 'isolated hardware probe refreshes trusted machine notes' {
    # live-input: asserts on what this machine's hardware and display probes returned, not a fixture.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-hardware-probe'
    New-Item -ItemType Directory -Force (Join-Path $fixture.MachineDirectory 'engine') | Out-Null
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    [IO.File]::WriteAllText((Join-Path $fixture.MachineDirectory 'engine\ENGINE.md'), "$EngineBeginMarker`r`n### schema_version: 1`r`n$(Get-PluriBotTestReleaseTrustLines $identity)$(Get-PluriBotTestEngineTrustLines $identity)$EngineEndMarker`r`n", [Text.UTF8Encoding]::new($false))
    # The machine notes keep their mission memory, and a legacy trust record a store still holds stays as it is.
    $machinePath = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
    $legacy = "### bootstrap_highest_version_seen: 67`r`n### bootstrap_checksum.67: $('a' * 64)`r`n"
    [IO.File]::WriteAllText($machinePath, "$MachineNotesBeginMarker`r`n### schema_version: 1`r`n### hardware_constraints: user kept`r`n$legacy$MachineNotesEndMarker`r`n", [Text.UTF8Encoding]::new($false))
    $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--internal-hardware-probe', $fixture.Updater) -WorkingDirectory $fixture.Game -Environment @{ LOCALAPPDATA = $fixture.LocalAppData }
    Assert-PluriBotEqual $process.ExitCode 0 "Trusted hardware probe failed: $($process.StandardError)"
    $lines = @($process.StandardOutput.Split([char[]]@([char]13, [char]10), [StringSplitOptions]::RemoveEmptyEntries))
    Assert-PluriBotEqual $lines.Count 1 'Hardware probe did not print exactly one line.'
    $report = $lines[0] | ConvertFrom-Json
    Assert-PluriBotTrue @('verified', 'not-found', 'failed').Contains([string]$report.gpu_probe_status) 'Hardware probe report carries an invalid GPU probe status.'
    # The probe refreshes the engine file and keeps its trust records.
    $engine = Read-PluriBotFixtureEngineFile $fixture
    Assert-PluriBotEqual $engine['gpu_probe_status'] ([string]$report.gpu_probe_status) 'The engine file does not match the printed GPU probe status.'
    Assert-PluriBotEqual $engine['gpu'] ([string]$report.gpu) 'The engine file does not match the printed GPU.'
    Assert-PluriBotEqual $engine["engine_trust.$($identity.Version)"] $identity.EngineSha256 'Hardware probe lost the engine trust record.'
    $machine = Read-PluriBotNotesFile -Path $machinePath -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker
    Assert-PluriBotEqual $machine['hardware_constraints'] 'user kept' 'Hardware probe replaced user hardware constraints.'
    Assert-PluriBotTrue (-not $machine.Contains('gpu_probe_status')) 'Hardware probe wrote hardware facts into the machine notes.'
    Assert-PluriBotEqual $machine['bootstrap_checksum.67'] ('a' * 64) 'Hardware probe changed a legacy trust record the machine notes held.'
}

Invoke-PluriBotCase 'isolated updater failure reports retained candidate' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-updater-failure'
    New-Item -ItemType Directory -Force $fixture.MachineDirectory | Out-Null
    # Pre-seeded trust records and canonical bytes let startup reconciliation pass without writing, so the lock fails the updater's own
    # engine file write, the hardware snapshot.
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    [IO.File]::WriteAllBytes((Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'), $identity.Bytes)
    $trustLines = "### schema_version: 1`r`n$(Get-PluriBotTestReleaseTrustLines $identity)$(Get-PluriBotTestEngineTrustLines $identity)"
    $engineDirectory = Join-Path $fixture.MachineDirectory 'engine'
    New-Item -ItemType Directory -Force $engineDirectory | Out-Null
    $enginePath = Join-Path $engineDirectory 'ENGINE.md'
    [IO.File]::WriteAllText($enginePath, "$EngineBeginMarker`r`n$trustLines$EngineEndMarker`r`n", [Text.UTF8Encoding]::new($false))
    $lock = [IO.File]::Open($enginePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    }
    finally {
        $lock.Dispose()
    }

    Assert-PluriBotEqual $process.ExitCode 4 'Updater write failure did not produce exit code 4.'
    $combinedOutput = $process.StandardOutput + $process.StandardError
    Assert-PluriBotTrue $combinedOutput.Contains('DLSS5-Bot could not continue:') "Updater failure did not use the gamer-facing error boundary: $combinedOutput"
    $retained = @(Get-ChildItem -LiteralPath $engineDirectory -Filter '.ENGINE.md.candidate-*' -File)
    Assert-PluriBotEqual $retained.Count 1 'Updater failure did not retain exactly one failed engine file candidate.'
    Assert-PluriBotTrue $combinedOutput.Contains("Retained failed candidate: $($retained[0].FullName)") 'Updater failure did not report the exact retained candidate path.'
}

Invoke-PluriBotCase 'isolated tracked sidecar passes startup preflight' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-tracked-sidecar'
    [void](Invoke-PluriBotGit -Repository $fixture.Game init)
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.name 'DLSS5 Tests')
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.email 'test@example.invalid')
    $fixtureIdentity = Get-GameIdentity -Dir $fixture.Game
    $fixtureNotes = New-PluriBotGameNotesFixture
    $fixtureNotes['game_fingerprint'] = $fixtureIdentity.Fingerprint
    $fixtureNotes['game_name'] = $fixtureIdentity.FolderName
    Add-PluriBotTargetDisplayFixture -Notes $fixtureNotes -Key 'primary' -Role 'primary'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $fixtureNotes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder
    $null = Set-PluriBotFixtureArmed $fixture
    [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-Bot.cmd' 'DLSS5-Bot.md' 'bin/game.exe')
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit -m 'test: track updater and sidecar')

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    Assert-PluriBotEqual $process.ExitCode 0 "Tracked sidecar updater exited nonzero: $($process.StandardError)"
    $statusAfterRun = @(Invoke-PluriBotGit -Repository $fixture.Game status --porcelain -- 'DLSS5-Bot.md')
    Assert-PluriBotEqual (($statusAfterRun -join '').Trim()) 'M DLSS5-Bot.md' 'Tracked sidecar was not left for user-controlled Git handling.'
}

Invoke-PluriBotCase 'isolated clean Git game folder runs a session after a local adoption and after a Take that kept the engine backup' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-git-local-engine' -StubBody @('copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul')
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    [void](Invoke-PluriBotGit -Repository $fixture.Game init)
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.name 'DLSS5 Tests')
    [void](Invoke-PluriBotGit -Repository $fixture.Game config user.email 'test@example.invalid')
    $fixtureIdentity = Get-GameIdentity -Dir $fixture.Game
    $fixtureNotes = New-PluriBotGameNotesFixture
    $fixtureNotes['game_fingerprint'] = $fixtureIdentity.Fingerprint
    $fixtureNotes['game_name'] = $fixtureIdentity.FolderName
    Add-PluriBotTargetDisplayFixture -Notes $fixtureNotes -Key 'primary' -Role 'primary'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $fixtureNotes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder
    $releaseBytes = [IO.File]::ReadAllBytes($fixture.Updater)
    $release = Get-PluriBotBootstrapIdentity -Bytes $releaseBytes
    $pair = Get-PluriBotPairKey $release
    [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-Bot.cmd' 'DLSS5-Bot.md' 'bin/game.exe')
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit -m 'test: track the copy before local adoption')

    # Adoption and Arm leave the tracked updater modified until the user commits it.
    $state = New-PluriBotStateLines -Armed $true -OwnRelease $pair -ReleaseMissionHash $release.MissionSha256
    $localPackage = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes $releaseBytes) -State $state
    [IO.File]::WriteAllBytes($fixture.Updater, $localPackage)
    $local = Get-PluriBotBootstrapIdentity -Bytes $localPackage -Strict
    Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Local @{ $local.EngineSha256 = $release.Version }
    $dirty = @(Invoke-PluriBotGit -Repository $fixture.Game status --porcelain)
    Assert-PluriBotEqual ($dirty -join '|') ' M DLSS5-Bot.cmd' 'The adopted updater was not the only unstaged modification.'

    # The preflight admits this modification only by engine trust: the local-engine record of the changed engine and the mission's engine
    # history. It reads both from the trust records, never from the test-store marker.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture }
    Assert-PluriBotEqual $process.ExitCode 0 "A session after local adoption did not start with the updater modified: $($process.StandardError) $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'The session after the adoption did not reach the agent.'
    # The copy as a Take over that local engine leaves it: the release committed, and the local package kept untracked as the engine backup.
    Remove-Item -LiteralPath $promptCapture
    [IO.File]::WriteAllBytes($fixture.Updater, $releaseBytes)
    $null = Set-PluriBotFixtureArmed $fixture
    [IO.File]::WriteAllBytes((Get-PluriBotEngineBackupPath $fixture.Updater), $localPackage)
    # The first session's notes write is committed with the release, so only the engine backup is left untracked.
    [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-Bot.cmd' 'DLSS5-Bot.md')
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit -m 'test: track the release Take applied')
    $dirty = @(Invoke-PluriBotGit -Repository $fixture.Game status --porcelain)
    Assert-PluriBotEqual (($dirty -join '|').Trim()) '?? DLSS5-Bot.cmd.engine.bkp' 'The game folder holds more than the untracked engine backup.'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture }
    Assert-PluriBotEqual $process.ExitCode 0 "A session after a Take did not start beside the untracked engine backup: $($process.StandardError) $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) 'The session after a Take did not reach the agent.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Get-PluriBotEngineBackupPath $fixture.Updater))) -Right $localPackage) 'The session changed the engine backup.'
}

Invoke-PluriBotCase 'isolated non-git launch after a Take that kept the engine backup does not report the backup' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-session-engine-backup' -StubBody @(
        'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul',
        'echo stray>"%PLURI_BOT_TEST_STRAY_PATH%"'
    )
    $promptCapture = Join-Path $fixture.StubRoot 'prompt.txt'
    # The copy as a Take over a local engine leaves it: the release as the updater, and the local package kept as the engine backup.
    $releaseBytes = [IO.File]::ReadAllBytes($fixture.Updater)
    $release = Get-PluriBotBootstrapIdentity -Bytes $releaseBytes
    $state = New-PluriBotStateLines -Armed $true -OwnRelease (Get-PluriBotPairKey $release) -ReleaseMissionHash $release.MissionSha256
    $localPackage = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes $releaseBytes) -State $state
    $backup = Get-PluriBotEngineBackupPath $fixture.Updater
    [IO.File]::WriteAllBytes($backup, $localPackage)
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $promptCapture; PLURI_BOT_TEST_STRAY_PATH = (Join-Path $fixture.Game 'stray.txt') }
    Assert-PluriBotTrue (Test-Path -LiteralPath $promptCapture -PathType Leaf) "The session beside the engine backup did not reach the agent: $($process.StandardError) $($process.StandardOutput)"
    $promptText = [IO.File]::ReadAllText($promptCapture, [Text.UTF8Encoding]::new($false, $true))
    Assert-PluriBotTrue ([regex]::IsMatch($promptText, '(?m)^session_snapshot_status: captured\r?$')) 'The session outside Git did not capture a session snapshot.'
    # The stray file shows that the end-of-session listing ran, so the backup's absence from it is the snapshot leaving the backup out.
    Assert-PluriBotTrue $process.StandardOutput.Contains('?? stray.txt') "End-of-session listing did not report the stray file: $($process.StandardOutput)"
    Assert-PluriBotTrue (-not $process.StandardOutput.Contains('DLSS5-Bot.cmd.engine.bkp')) "End-of-session listing reported the engine backup as a game change: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($backup)) -Right $localPackage) 'The session changed the engine backup.'
}

Invoke-PluriBotCase 'isolated legacy notes filename stops with rename guidance' {
    # Either earlier name stops the launch with a rename instruction, a git mv where Git tracks the file, and notes files side by side
    # stop it until the user resolves them; none of these launches writes the game notes.
    $variants = @(
        , @('untracked-old', @('DLSS5_GAME_NOTES.md'), $false, 'Rename DLSS5_GAME_NOTES.md to DLSS5-Bot.md in this game folder, then run DLSS5-Bot.cmd again.')
        , @('untracked-adder', @('DLSS5-ADDER.md'), $false, 'Rename DLSS5-ADDER.md to DLSS5-Bot.md in this game folder, then run DLSS5-Bot.cmd again.')
        , @('tracked-adder', @('DLSS5-ADDER.md'), $true, 'Run git mv -- DLSS5-ADDER.md DLSS5-Bot.md, commit that rename, then run DLSS5-Bot.cmd again.')
        , @('both-old', @('DLSS5-ADDER.md', 'DLSS5_GAME_NOTES.md'), $false, 'Both DLSS5-ADDER.md and DLSS5_GAME_NOTES.md exist in this game folder. Resolve them into one notes file named DLSS5-Bot.md, then run DLSS5-Bot.cmd again.')
        , @('old-beside-new', @('DLSS5-ADDER.md', 'DLSS5-Bot.md'), $false, 'Both DLSS5-ADDER.md and DLSS5-Bot.md exist in this game folder. Resolve them into one notes file named DLSS5-Bot.md, then run DLSS5-Bot.cmd again.')
        , @('all-three', @('DLSS5-ADDER.md', 'DLSS5_GAME_NOTES.md', 'DLSS5-Bot.md'), $false, 'DLSS5-ADDER.md, DLSS5_GAME_NOTES.md and DLSS5-Bot.md exist in this game folder. Resolve them into one notes file named DLSS5-Bot.md, then run DLSS5-Bot.cmd again.')
    )
    foreach ($variant in $variants) {
        if ($variant -isnot [array] -or $variant.Count -ne 4) { throw 'A legacy notes variant is not a four-entry row.' }
        $fixture = New-PluriBotIsolatedLaunchFixture -Name ('isolated-legacy-notes-' + $variant[0])
        foreach ($name in $variant[1]) { [IO.File]::WriteAllText((Join-Path $fixture.Game $name), "legacy`r`n", [Text.UTF8Encoding]::new($false)) }
        if ($variant[2]) {
            [void](Invoke-PluriBotGit -Repository $fixture.Game init)
            [void](Invoke-PluriBotGit -Repository $fixture.Game config user.name 'DLSS5 Tests')
            [void](Invoke-PluriBotGit -Repository $fixture.Game config user.email 'test@example.invalid')
            [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-ADDER.md')
            [void](Invoke-PluriBotGit -Repository $fixture.Game commit -m 'test: track the notes under an earlier name')
        }
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
        Assert-PluriBotEqual $process.ExitCode 4 "Legacy notes ($($variant[0])) did not stop the launch."
        Assert-PluriBotTrue ($process.StandardOutput + $process.StandardError).Contains($variant[3]) "Legacy notes ($($variant[0])) did not give the expected guidance: $($process.StandardError)"
        $notes = if (Test-Path -LiteralPath $fixture.GameNotesPath) { [IO.File]::ReadAllText($fixture.GameNotesPath) } else { $null }
        $expectedNotes = if ($variant[1] -ccontains 'DLSS5-Bot.md') { "legacy`r`n" } else { $null }
        Assert-PluriBotEqual $notes $expectedNotes "Legacy notes ($($variant[0])) stop wrote the game notes."
    }
}

Invoke-PluriBotCase 'isolated malformed final notes exit nonzero' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-finalization-failure' -StubBody @('echo broken> "%PLURI_BOT_TEST_GAME_NOTES_PATH%"')
    $fixtureIdentity = Get-GameIdentity -Dir $fixture.Game
    $fixtureNotes = New-PluriBotGameNotesFixture
    $fixtureNotes['game_fingerprint'] = $fixtureIdentity.Fingerprint
    $fixtureNotes['game_name'] = $fixtureIdentity.FolderName
    $fixtureNotes['status'] = 'ready'
    Add-PluriBotTargetDisplayFixture -Notes $fixtureNotes -Key 'primary' -Role 'primary'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $fixtureNotes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_GAME_NOTES_PATH = $fixture.GameNotesPath }
    Assert-PluriBotProcessRefused $process 5 'Malformed final notes did not produce finalization exit code 5.' 'Could not finalize game notes: Notes markers are missing, duplicated, or reversed.'
}

Invoke-PluriBotCase 'isolated malformed project knowledge exit nonzero' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-project-knowledge-failure' -StubBody @('echo broken>"%LOCALAPPDATA%\Pluri-Bot\DLSS5_PROJECT_KNOWLEDGE.md"')
    $fixtureIdentity = Get-GameIdentity -Dir $fixture.Game
    $fixtureNotes = New-PluriBotGameNotesFixture
    $fixtureNotes['game_fingerprint'] = $fixtureIdentity.Fingerprint
    $fixtureNotes['game_name'] = $fixtureIdentity.FolderName
    Add-PluriBotTargetDisplayFixture -Notes $fixtureNotes -Key 'primary' -Role 'primary'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $fixtureNotes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    Assert-PluriBotProcessRefused $process 5 'Malformed project knowledge did not produce finalization exit code 5.' 'Could not validate shared notes after the agent session: Notes markers are missing, duplicated, or reversed.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $fixture.MachineDirectory 'DLSS5_PROJECT_KNOWLEDGE.md'))).Trim() 'broken' 'Malformed project knowledge was silently rewritten.'
}

Invoke-PluriBotCase 'isolated invalid target schema remains unchanged' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-invalid-target' -StubBody @('pwsh -NoProfile -File "%PLURI_BOT_TEST_AGENT_SCRIPT%" -GameNotesPath "%PLURI_BOT_TEST_GAME_NOTES_PATH%" -ExpectedPath "%PLURI_BOT_TEST_EXPECTED_PATH%"')
    $expectedPath = Join-Path $fixture.StubRoot 'expected.md'
    $agentScript = Join-Path $fixture.StubRoot 'write-invalid-target.ps1'
    $agentScriptText = @'
param([string]$GameNotesPath, [string]$ExpectedPath)
$endMarker = '### === DLSS5_GAME_NOTES_END ==='
$text = [IO.File]::ReadAllText($GameNotesPath)
$updated = $text.Replace($endMarker, "### target_display.tv.runtime_status: unverified`r`n" + $endMarker)
[IO.File]::WriteAllText($GameNotesPath, $updated, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllBytes($ExpectedPath, [IO.File]::ReadAllBytes($GameNotesPath))
'@
    [IO.File]::WriteAllText($agentScript, $agentScriptText, [Text.UTF8Encoding]::new($false))

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{
        PLURI_BOT_TEST_AGENT_SCRIPT = $agentScript
        PLURI_BOT_TEST_GAME_NOTES_PATH = $fixture.GameNotesPath
        PLURI_BOT_TEST_EXPECTED_PATH = $expectedPath
    }
    Assert-PluriBotProcessRefused $process 5 'Invalid target schema did not produce finalization exit code 5.' 'Could not finalize game notes: Target display record is incomplete: target_display.tv.alias'
    Assert-PluriBotTrue (Test-Path -LiteralPath $expectedPath -PathType Leaf) 'Invalid target fixture did not capture its expected bytes.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.GameNotesPath)) -Right ([IO.File]::ReadAllBytes($expectedPath))) 'Finalization rewrote invalid target schema.'
}

Invoke-PluriBotCase 'isolated pending display preserves agent exit' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-agent-exit' -StubBody @('echo full payload agent output', 'exit /b 7')
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    Assert-PluriBotEqual $process.ExitCode 7 'Pending display state overwrote the nonzero agent exit code.'
    # From v53 the pending display finding and its session status are location record keys.
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['session_status'] 'display_selection_pending' 'Missing target display was not recorded as pending.'
}

Invoke-PluriBotCase 'isolated legacy Steam fingerprint is rewritten' {
    $steamApps = Join-Path $script:ScratchRoot 'isolated-legacy-steam-fingerprint/steamapps'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'isolated-legacy-steam-fingerprint' -GameDirectory (Join-Path $steamApps 'common/Fixture Game')
    [IO.File]::WriteAllBytes((Join-Path $fixture.Game 'game.exe'), [byte[]](1))
    [IO.File]::WriteAllText((Join-Path $steamApps 'appmanifest_123.acf'), "`"AppState`"`r`n{`r`n`"appid`" `"123`"`r`n`"installdir`" `"Fixture Game`"`r`n}`r`n", [Text.UTF8Encoding]::new($false))
    $legacyMaterial = @('steam_appid=123 ', 'folder=fixture game', 'executables=game.exe') -join "`n"
    $stableMaterial = @('steam_appid=123', 'folder=fixture game', 'executables=game.exe') -join "`n"
    $legacyFingerprint = Get-Sha256Text -Text $legacyMaterial
    $stableFingerprint = Get-Sha256Text -Text $stableMaterial
    $fixtureNotes = New-PluriBotGameNotesFixture
    $fixtureNotes['game_fingerprint'] = $legacyFingerprint
    $fixtureNotes['game_name'] = 'Fixture Game'
    Add-PluriBotTargetDisplayFixture -Notes $fixtureNotes -Key 'primary' -Role 'primary'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $fixtureNotes -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker -KnownOrder $GameNotesOrder

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    Assert-PluriBotEqual $process.ExitCode 0 "Legacy Steam fingerprint fixture exited nonzero: $($process.StandardError)"
    $readback = Read-PluriBotNotesFile -Path $fixture.GameNotesPath -BeginMarker $script:GameBeginMarker -EndMarker $script:GameEndMarker
    Assert-PluriBotEqual $readback['game_fingerprint'] $stableFingerprint 'Legacy Steam fingerprint was not rewritten to the stable scalar identity.'
}
