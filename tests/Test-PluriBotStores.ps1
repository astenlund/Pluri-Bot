# Loaded by Test-PluriBotEngine.ps1: the cases of the engine store and its location records.

function New-PluriBotLegacyMachineNotes {
    # Machine notes as a legacy engine left them, holding a legacy trust record a v1 engine neither reads nor changes.
    $notes = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    $notes['schema_version'] = '1'
    $notes['bootstrap_highest_version_seen'] = '52'
    $notes['bootstrap_checksum.52'] = 'a' * 64

    return $notes
}

function Write-PluriBotTestStoreNotes {
    param([Parameter(Mandatory=$true)][Collections.IDictionary]$Notes, [switch]$Machine)

    # Writes the engine file, or the machine notes, of the current store directly, as an earlier release or a test fixture would.
    $path = if ($Machine) { Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md' } else { Get-PluriBotEngineFilePath }
    New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null
    if (-not $Notes.Contains('schema_version')) { $Notes['schema_version'] = '1' }
    $text = if ($Machine) { ConvertTo-PluriBotNotesDocument -Notes $Notes -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker -KnownOrder $MachineNotesOrder }
    else { ConvertTo-PluriBotNotesDocument -Notes $Notes -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker -KnownOrder $EngineFileOrder }
    [IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($false))

    return $path
}

function Read-PluriBotTestStoreNotes {
    param([switch]$Machine)

    if ($Machine) { return Read-PluriBotNotesFile -Path (Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md') -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker }

    return Read-PluriBotNotesFile -Path (Get-PluriBotEngineFilePath) -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker
}

Invoke-PluriBotCase 'store engine file and location record round trip' {
    Invoke-PluriBotStoreCase -Name 'store-round-trip' -Body {
        param($Case)
        $trust = New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = ('a' * 64) } -Engine @{ $script:CandidateVersion = ('b' * 64) }
        $lock = Enter-PluriBotBootstrapLock
        try {
            $notes = $trust.Notes
            $notes['gpu'] = 'Fixture GPU'
            $notes['display.desk.alias'] = 'Desk'
            Write-PluriBotEngineFileNotes -Notes $notes -Current (Read-PluriBotEngineFile)
        }
        finally { Exit-PluriBotBootstrapLock $lock }
        $engine = Read-PluriBotEngineFile
        Assert-PluriBotEqual $engine.Notes['gpu'] 'Fixture GPU' 'The engine file lost a hardware fact.'
        Assert-PluriBotEqual $engine.Trust.EngineEntries[[int]$script:CandidateVersion] ('b' * 64) 'The engine file lost its engine entry.'
        $text = [IO.File]::ReadAllText((Get-PluriBotEngineFilePath))
        Assert-PluriBotEqual $text (ConvertTo-PluriBotNotesDocument -Notes $engine.Notes -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker -KnownOrder $EngineFileOrder) 'The engine file did not round trip byte for byte.'
        Assert-PluriBotTrue $text.StartsWith($EngineBeginMarker + "`r`n### schema_version: 1`r`n### engine_trust.", [StringComparison]::Ordinal) 'The engine file does not open with its marker, schema and trust records.'
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Assert-PluriBotTrue $step.Result.Created 'The first session did not create the location record.'
        $state = Get-PluriBotLocationState -Location $step.Location
        $lines = @([IO.File]::ReadAllLines($state.RecordPath))
        Assert-PluriBotEqual $lines[0] $LocationBeginMarker 'The location record does not open with its marker.'
        Assert-PluriBotEqual (@($lines[1..($lines.Count - 2)] | ForEach-Object { $_.Substring(4, $_.IndexOf(':') - 4) }) -join ',') ($LocationRecordOrder -join ',') 'The location record does not hold exactly its key set in order.'
        Assert-PluriBotEqual $state.Record.Notes['location_path'] $step.Location.Path 'The record does not name its location.'
        Assert-PluriBotEqual $state.Record.Notes['folder_token'] (Get-PluriBotGuardToken $Case.Package) 'The record does not carry the guard token of its folder.'
        Assert-PluriBotEqual $state.Record.Notes['game_fingerprint'] $step.Identity.Fingerprint 'The record does not carry the computed fingerprint.'
        Assert-PluriBotEqual $state.Record.Notes['game_name'] 'Store Game' 'The record does not carry the game name.'
        Assert-PluriBotEqual $state.Record.Notes['session_status'] 'new_game_detected' 'A new record was not marked new_game_detected.'
        $again = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Assert-PluriBotTrue (-not $again.Result.Created) 'A second session created another record.'
        Assert-PluriBotEqual @(Get-PluriBotLocationFolders).Count 1 'A second session left more than one location folder.'
    }
}

Invoke-PluriBotCase 'store location naming, collision refusal, and junction and case variants giving one record' {
    Invoke-PluriBotStoreCase -Name 'store-naming' -Body {
        param($Case)
        $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
        Assert-PluriBotEqual $location.Path ([IO.Path]::GetFullPath($Case.Game)) 'The location path is not the folder''s final path.'
        Assert-PluriBotEqual $location.FolderName (Get-PluriBotTestLocationFolderName $location.Path) 'The record folder name does not follow the encoding.'
        Assert-PluriBotTrue ($location.FolderName -cmatch '\A[A-Za-z0-9-]{1,80}-[0-9a-f]{16}\z') "The record folder name has the wrong form: $($location.FolderName)"
        Assert-PluriBotEqual (Get-PluriBotLocationIdentity -PackagePath ($Case.Package.ToUpperInvariant())).Hash $location.Hash 'A case variant of the path gave another location.'
        Assert-PluriBotEqual (Get-PluriBotLocationIdentity -PackagePath ($Case.Package.ToUpperInvariant())).Path $location.Path 'A case variant of the path did not resolve to the folder''s own spelling.'
        $junction = Join-Path $Case.Root 'Junction'
        New-Item -ItemType Junction -Path $junction -Target $Case.Game | Out-Null
        try {
            $through = Get-PluriBotLocationIdentity -PackagePath (Join-Path $junction 'DLSS5-Bot.cmd')
            Assert-PluriBotTrue ($through.Path -ceq $location.Path -and $through.Hash -ceq $location.Hash) 'A junction to the folder gave another location.'
        }
        finally { Remove-Item -LiteralPath $junction -Force }
        $message = ''
        try { $null = Get-PluriBotLocationIdentity -PackagePath (Join-Path (Join-Path $Case.Root 'Absent') 'DLSS5-Bot.cmd') }
        catch [InvalidOperationException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue $message.StartsWith('the location of ', [StringComparison]::Ordinal) "A folder that cannot be opened did not refuse: $message"
        # Another folder's record under this location's name refuses the session and is left as it is.
        $folder = Write-PluriBotTestLocationRecord -LocationPath 'C:\Elsewhere\Other Game' -FolderName $location.FolderName -Fields @{ game_fingerprint = (Get-GameIdentity -Dir $Case.Game).Fingerprint }
        $before = [IO.File]::ReadAllBytes((Join-Path $folder 'LOCATION.md'))
        $message = ''
        try { $null = Invoke-PluriBotTestLocationStep -Package $Case.Package }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue ($message.Contains('belongs to C:\Elsewhere\Other Game') -and $message.Contains('Nothing was written')) "A collision did not refuse the session: $message"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $folder 'LOCATION.md'))) -Right $before) 'A collision changed the other folder''s record.'
        Assert-PluriBotEqual @(Get-PluriBotLocationFolders).Count 1 'A collision created another record.'
    }
    # A long path keeps only the first 80 characters of its encoding.
    $long = 'C:\' + ('Long Folder Name ' * 8) + 'End'
    $name = Get-PluriBotTestLocationFolderName $long
    Assert-PluriBotEqual $name.Length (80 + 17) 'A long location path was not cut at 80 characters.'
}

Invoke-PluriBotCase 'store case-only rename keeps the same record, with and without a marker, and completes after a crash' {
    # A short game path keeps the case change inside the 80-character encoding, so the folder itself is renamed. The names first differ in
    # their second letter, which follows the encoded parent folder, a hyphen and the first letter.
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('D5S-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force $temp | Out-Null
    try {
        foreach ($marker in @('stage 1: before copy', '')) {
            Invoke-PluriBotStoreCase -Name ('store-case-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)) -GameRoot (Join-Path $temp ([Guid]::NewGuid().ToString('N').Substring(0, 6))) -Body {
                param($Case)
                $first = Invoke-PluriBotTestLocationStep -Package $Case.Package
                $encodedParent = [regex]::Replace((Split-Path -Parent $first.Location.Path), '[^A-Za-z0-9]+', '-')
                Assert-PluriBotTrue ($encodedParent.Length + 3 -le 80) "The path of the temporary folder is too long for this case. Set TEMP and TMP to a folder with a shorter path: $([IO.Path]::GetTempPath())"
                $savedMarker = $marker
                if ($savedMarker.Length -gt 0) { $null = Update-PluriBotLocationRecord -Location $first.Location -Change { param($recordNotes) $recordNotes['transaction_status'] = $savedMarker } }
                $renamed = Join-Path (Split-Path -Parent $Case.Game) 'STORE GAME'
                [IO.Directory]::Move($Case.Game, $renamed)
                $package = Join-Path $renamed 'DLSS5-Bot.cmd'
                $location = Get-PluriBotLocationIdentity -PackagePath $package
                Assert-PluriBotTrue ($location.Hash -ceq $first.Location.Hash -and $location.Path -cne $first.Location.Path -and $location.FolderName -cne $first.Location.FolderName) 'The case-only rename did not change the path and encoding while keeping the hash.'
                $second = Invoke-PluriBotTestLocationStep -Package $package
                Assert-PluriBotTrue (-not $second.Result.Created) 'A case-only rename created a fresh record.'
                $folders = @(Get-PluriBotLocationFolders)
                Assert-PluriBotTrue ($folders.Count -eq 1 -and $folders[0].Name -ceq $location.FolderName) "The record folder was not renamed to the current encoding: $($folders.Name -join ', ')"
                $record = (Get-PluriBotLocationState -Location $location).Record.Notes
                Assert-PluriBotEqual $record['location_path'] $location.Path 'location_path was not updated after the case-only rename.'
                Assert-PluriBotEqual $record['transaction_status'] $savedMarker 'The marker did not survive the case-only rename.'
                # A crash after the folder rename and before the update leaves the old location_path; the next session completes it.
                [IO.Directory]::Move($renamed, $Case.Game)
                $restored = Get-PluriBotLocationIdentity -PackagePath $Case.Package
                [IO.Directory]::Move($folders[0].Path, (Join-Path (Get-PluriBotLocationsDirectory) $restored.FolderName))
                $third = Invoke-PluriBotTestLocationStep -Package $Case.Package
                $record = (Get-PluriBotLocationState -Location $restored).Record.Notes
                Assert-PluriBotTrue (-not $third.Result.Created -and $record['location_path'] -ceq $restored.Path -and $record['transaction_status'] -ceq $savedMarker) 'A crash between the folder rename and the location_path update was not completed.'
            }
        }
    }
    finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
    # Beyond the 80-character encoding a case change leaves the folder name alone, and only location_path follows.
    Invoke-PluriBotStoreCase -Name 'store-case-long' -Body {
        param($Case)
        $first = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Assert-PluriBotTrue ($first.Location.Path.Length -gt 80) 'The scratch path is too short for the long case.'
        $renamed = Join-Path (Split-Path -Parent $Case.Game) 'store game'
        [IO.Directory]::Move($Case.Game, $renamed)
        $location = Get-PluriBotLocationIdentity -PackagePath (Join-Path $renamed 'DLSS5-Bot.cmd')
        Assert-PluriBotEqual $location.FolderName $first.Location.FolderName 'A case change beyond 80 characters changed the encoding.'
        $null = Invoke-PluriBotTestLocationStep -Package (Join-Path $renamed 'DLSS5-Bot.cmd')
        Assert-PluriBotEqual (Get-PluriBotLocationState -Location $location).Record.Notes['location_path'] $location.Path 'A case change beyond 80 characters did not update location_path.'
        Assert-PluriBotEqual @(Get-PluriBotLocationFolders).Count 1 'A case change beyond 80 characters left another record.'
    }
}

Invoke-PluriBotCase 'store unreadable location folder or final path refuses the session with no session write' {
    Invoke-PluriBotStoreCase -Name 'store-final-path' -Body {
        param($Case)
        $saved = @{ Console = $script:PluriBotConsole; Prompt = $script:PluriBotUserPrompt }
        $observed = [pscustomobject]@{ Ran = $false }
        try {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            function Get-PluriBotFolderFinalPath { throw [ComponentModel.Win32Exception]::new(5) }
            function Invoke-PluriBotUpdater { $observed.Ran = $true }
            $code = Invoke-PluriBotGameSession -SelfPath $Case.Package
            $output = $script:PluriBotConsole.Output -join "`n"
        }
        finally { $script:PluriBotConsole = $saved.Console; $script:PluriBotUserPrompt = $saved.Prompt }
        Assert-PluriBotEqual $code $script:PluriBotRefusedExitCode 'A folder whose final path cannot be read did not refuse the session.'
        Assert-PluriBotTrue ($output.Contains('Refused: the location of ' + $Case.Game + ' could not be identified') -and $output.Contains('Nothing was written.')) "The refusal did not name the folder: $output"
        Assert-PluriBotTrue (-not $observed.Ran) 'The session ran without its location identity.'
        Assert-PluriBotEqual (Test-Path -LiteralPath (Get-PluriBotStorePath 'engine')) $false 'A refused session wrote into the engine store.'
        Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $Case.Game 'DLSS5-Bot.md')) $false 'A refused session wrote game notes.'
    }
}

Invoke-PluriBotCase 'store command-line task under the diagnosis condition is a task session' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-diagnosis-task' -StubBody @($script:StorePromptStubLine)
    $null = Get-PluriBotLaunchStatus $fixture
    New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check where git went') -Environment @{ PATH = (Get-PluriBotPathWithoutGit); PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
    Assert-PluriBotEqual $process.ExitCode 0 "The diagnosis task failed: $($process.StandardOutput) $($process.StandardError)"
    $prompt = Read-PluriBotPromptCapture $capture
    Assert-PluriBotTrue ($prompt.Contains('This is a DIAGNOSIS-ONLY session.') -and $prompt.Contains('check where git went')) 'The task did not run as the diagnosis-only session.'
    Assert-PluriBotTrue ([regex]::IsMatch($prompt, '(?m)^legacy_transaction_status: none\r?$')) 'The diagnosis task prompt did not state the leftover marker line.'
    Assert-PluriBotEqual (Test-Path -LiteralPath $fixture.GameNotesPath) $false 'A task session under the diagnosis condition created game notes.'
    $record = Get-PluriBotFixtureLocationRecord $fixture
    Assert-PluriBotEqual $record['session_status'] 'agent_session_ended' 'The diagnosis task did not record its session status.'
    Assert-PluriBotEqual $record['display_check'] '' 'A task session ran the display check.'
}

Invoke-PluriBotCase 'store last_checked advances at launch and at session end' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-last-checked' -StubBody @('copy /b "%PLURI_BOT_TEST_RECORD%" "%PLURI_BOT_TEST_CAPTURE%" >nul')
    $location = Get-PluriBotFixtureLocation $fixture
    $capture = Join-Path $fixture.StubRoot 'record.md'
    $start = [DateTimeOffset]::Now
    $null = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_RECORD = $location.RecordPath; PLURI_BOT_TEST_CAPTURE = $capture }
    Assert-PluriBotTrue (Test-Path -LiteralPath $capture -PathType Leaf) 'The agent stub did not capture the location record.'
    $during = Read-PluriBotNotesFile -Path $capture -BeginMarker $LocationBeginMarker -EndMarker $LocationEndMarker
    $after = Get-PluriBotFixtureLocationRecord $fixture
    Assert-PluriBotEqual $during['session_status'] 'agent_session_started' 'The launch did not record agent_session_started.'
    $launch = [DateTimeOffset]::Parse($during['last_checked'], [Globalization.CultureInfo]::InvariantCulture)
    $end = [DateTimeOffset]::Parse($after['last_checked'], [Globalization.CultureInfo]::InvariantCulture)
    Assert-PluriBotTrue ($launch -ge $start.AddSeconds(-1) -and $end -gt $launch) "last_checked did not advance at launch and again at session end: $start, $launch, $end"
}

Invoke-PluriBotCase 'store lock order, timeouts and abandoned mutexes fail closed' {
    Invoke-PluriBotStoreCase -Name 'store-locks' -Body {
        param($Case)
        Assert-PluriBotThrows { Write-PluriBotEngineFileNotes -Notes (New-PluriBotTrustFixture).Notes -Current (Read-PluriBotEngineFile) } ([InvalidOperationException]) 'An engine file write ran without the bootstrap lock.' 'Engine file writes require the bootstrap lock.'
        $message = ''
        try { Write-PluriBotReleaseTrust $script:CandidateIdentity } catch [InvalidOperationException] { $message = $_.Exception.Message }
        Assert-PluriBotEqual $message 'Trust writes require the bootstrap lock.' 'A release record write ran without the bootstrap lock, or was refused for another reason.'
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        $recordPath = (Get-PluriBotLocationState -Location $step.Location).RecordPath
        $before = [IO.File]::ReadAllBytes($recordPath)
        $mutexName = 'Local\Pluri-Bot-LOCATION-' + $step.Location.Hash
        # The location mutex held by another process times out and writes nothing. The case ends the holder as soon as it has checked that.
        $ready = Join-Path $Case.Root 'mutex-ready'
        $helper = Join-Path $Case.Root 'hold-mutex.ps1'
        [IO.File]::WriteAllText($helper, "param([string]`$MutexName, [string]`$ReadyPath)`r`n`$mutex = [Threading.Mutex]::new(`$false, `$MutexName)`r`n[void]`$mutex.WaitOne()`r`n[IO.File]::WriteAllText(`$ReadyPath, 'ready')`r`nStart-Sleep -Seconds 120`r`n`$mutex.ReleaseMutex()`r`n", [Text.UTF8Encoding]::new($false))
        $info = [Diagnostics.ProcessStartInfo]::new('pwsh')
        foreach ($argument in @('-NoProfile', '-File', $helper, '-MutexName', $mutexName, '-ReadyPath', $ready)) { $info.ArgumentList.Add($argument) }
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $holder = [Diagnostics.Process]::Start($info)
        $savedTimeout = $script:PluriBotLocationMutexTimeout
        try {
            $timer = [Diagnostics.Stopwatch]::StartNew()
            while (-not (Test-Path -LiteralPath $ready) -and $timer.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 25 }
            Assert-PluriBotTrue (Test-Path -LiteralPath $ready) 'The mutex holder did not become ready.'
            $script:PluriBotLocationMutexTimeout = [TimeSpan]::FromMilliseconds(200)
            Assert-PluriBotThrows { $null = Update-PluriBotLocationRecord -Location $step.Location -Change { param($recordNotes) $recordNotes['transaction_status'] = 'late' } } ([TimeoutException]) 'A held location mutex did not time out.' 'Another DLSS5-Bot instance is using the location record.'
        }
        finally {
            $script:PluriBotLocationMutexTimeout = $savedTimeout
            if (-not $holder.HasExited) { $holder.Kill($true) }
            $holder.WaitForExit()
            $holder.Dispose()
        }
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($recordPath)) -Right $before) 'A timed-out write changed the record.'
        # An abandoned location mutex fails closed.
        if ($null -eq ('PluriBotStoreAbandonedMutex' -as [type])) {
            Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Threading;

public static class PluriBotStoreAbandonedMutex
{
    private static readonly List<Mutex> Mutexes = new List<Mutex>();

    public static void Create(string name)
    {
        Thread thread = new Thread(() =>
        {
            Mutex mutex = new Mutex(false, name);
            lock (Mutexes)
            {
                Mutexes.Add(mutex);
            }
            mutex.WaitOne();
        });
        thread.Start();
        thread.Join();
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
        }
        [PluriBotStoreAbandonedMutex]::Create($mutexName)
        try { Assert-PluriBotThrows { $null = Update-PluriBotLocationRecord -Location $step.Location -Change { param($recordNotes) $recordNotes['transaction_status'] = 'late' } } ([IO.InvalidDataException]) 'An abandoned location mutex was accepted.' 'The location record mutex was abandoned. Run DLSS5-Bot.cmd again before changing the location record.' }
        finally { [PluriBotStoreAbandonedMutex]::DisposeAll() }
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($recordPath)) -Right $before) 'An abandoned mutex let a write through.'
        # A removal waits for the bootstrap lock, fails closed when it cannot be taken, and keeps the record.
        $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Locked Game' -Fields @{ game_fingerprint = ('c' * 64); folder_token = ('d' * 48) }
        $listed = @((Get-PluriBotLocationOrphans -Folders @(Get-PluriBotLocationFolders) -ExcludeHash $step.Location.Hash).Orphans | Where-Object { $_.Folder.Path -ceq $orphan })[0]
        $entry = [pscustomobject]@{ Kind = 'orphan'; Folder = $listed.Folder; Record = $listed.Record; Reason = '' }
        $blocker = [IO.File]::Open((Get-PluriBotStorePath '.bootstrap.lock'), [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        try { Assert-PluriBotThrows { Remove-PluriBotListedLocationRecord $entry } ([TimeoutException]) 'A removal did not wait for the bootstrap lock.' 'Another bootstrap instance is reconciling shared state. Run the launcher again shortly.' }
        finally { $blocker.Dispose() }
        Assert-PluriBotTrue (Test-Path -LiteralPath $orphan) 'A removal without the bootstrap lock removed the record.'
        # Every writer that needs both takes the bootstrap lock before any location mutex.
        $realLocked = ${function:Invoke-PluriBotLocationLocked}
        $order = [Collections.Generic.List[bool]]::new()
        function Invoke-PluriBotLocationLocked {
            param([string[]]$Hashes, [scriptblock]$Action)

            if ($Hashes.Count -gt 0) { $order.Add($script:PluriBotHeldLocks.ContainsKey((Get-PluriBotStorePath '.bootstrap.lock'))) }

            return & $realLocked -Hashes $Hashes -Action $Action
        }
        $null = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Remove-PluriBotListedLocationRecord $entry
        Assert-PluriBotTrue ($order.Count -ge 2 -and -not $order.Contains($false)) "A location mutex was taken before the bootstrap lock: $($order -join ',')"
        Assert-PluriBotEqual (Test-Path -LiteralPath $orphan) $false 'The confirmed removal did not remove the record.'
    }
}

Invoke-PluriBotCase 'store unreadable engine file and location record refuse and stay unchanged' {
    Invoke-PluriBotStoreCase -Name 'store-unreadable' -Body {
        param($Case)
        $path = Get-PluriBotEngineFilePath
        New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null
        foreach ($content in @("not an engine file`r`n", "$EngineBeginMarker`r`n### schema_version: 2`r`n$EngineEndMarker`r`n", "$EngineBeginMarker`r`n### schema_version: 1`r`n### engine_trust.9: bad`r`n$EngineEndMarker`r`n")) {
            [IO.File]::WriteAllText($path, $content, [Text.UTF8Encoding]::new($false))
            $message = ''
            try { $null = Read-PluriBotTrustState }
            catch [IO.InvalidDataException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.StartsWith('The engine file ' + $path + ' cannot be used: ', [StringComparison]::Ordinal) "A damaged engine file was not refused naming the file: $message"
            Assert-PluriBotEqual ([IO.File]::ReadAllText($path)) $content 'A refused engine file was changed.'
        }
        Remove-Item -LiteralPath $path
        $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
        $folder = Join-Path (Get-PluriBotLocationsDirectory) $location.FolderName
        New-Item -ItemType Directory -Force $folder | Out-Null
        $record = Join-Path $folder 'LOCATION.md'
        $extra = New-PluriBotLocationNotes
        $extra['location_path'] = $location.Path
        $extra['colour'] = 'blue'
        $extraText = ConvertTo-PluriBotNotesDocument -Notes $extra -BeginMarker $LocationBeginMarker -EndMarker $LocationEndMarker -KnownOrder $LocationRecordOrder
        foreach ($content in @("broken`r`n", $extraText)) {
            [IO.File]::WriteAllText($record, $content, [Text.UTF8Encoding]::new($false))
            $message = ''
            try { $null = Invoke-PluriBotTestLocationStep -Package $Case.Package }
            catch [IO.InvalidDataException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.StartsWith('The location record ' + $record + ' cannot be used: ', [StringComparison]::Ordinal) "A damaged location record was not refused naming it: $message"
            Assert-PluriBotEqual ([IO.File]::ReadAllText($record)) $content 'A refused location record was changed.'
        }
    }
    # A launch on a machine whose engine file is damaged refuses at trust admission.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-unreadable-launch'
    $enginePath = Join-Path (Join-Path $fixture.MachineDirectory 'engine') 'ENGINE.md'
    New-Item -ItemType Directory -Force (Split-Path -Parent $enginePath) | Out-Null
    [IO.File]::WriteAllText($enginePath, "damaged`r`n", [Text.UTF8Encoding]::new($false))
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotEqual $process.ExitCode 4 'A launch with a damaged engine file was not refused.'
    Assert-PluriBotTrue ($process.StandardError.Contains('The engine file ' + $enginePath + ' cannot be used')) "The launch refusal did not name the engine file: $($process.StandardError)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($enginePath)) "damaged`r`n" 'A refused launch replaced the damaged engine file.'
}

Invoke-PluriBotCase 'store a release record is written only for a published DLSS release and only ever added' {
    Invoke-PluriBotStoreCase -Name 'store-trust' -Body {
        param($Case)
        $identity = $script:CandidateIdentity
        $pair = [string]$identity.Version + '-' + [string]$identity.MissionVersion
        $machine = New-PluriBotLegacyMachineNotes
        $machinePath = Write-PluriBotTestStoreNotes -Notes $machine -Machine
        $machineBefore = [IO.File]::ReadAllText($machinePath)
        $lock = Enter-PluriBotBootstrapLock
        try {
            Write-PluriBotReleaseTrust $identity
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotEqual $trust.Releases[$pair] $identity.PublishedSha256 'The release record was not written.'
            Assert-PluriBotEqual $trust.EngineEntries.Count 0 'A release record write also wrote an engine record.'
            $engineBefore = [IO.File]::ReadAllText((Get-PluriBotEngineFilePath))
            # Writing the same release again changes nothing; other bytes under the pair are a collision.
            Write-PluriBotReleaseTrust $identity
            Assert-PluriBotEqual ([IO.File]::ReadAllText((Get-PluriBotEngineFilePath))) $engineBefore 'A repeated release record write changed the engine file.'
            $other = $identity.PSObject.Copy()
            $other.Sha256 = ('f' * 64)
            $other.PublishedSha256 = ('f' * 64)
            $message = ''
            try { Write-PluriBotReleaseTrust $other } catch [IO.InvalidDataException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.StartsWith('Release checksum collision', [StringComparison]::Ordinal) "Other bytes under a recorded pair were recorded, or refused for another reason: $message"
            # An edited copy, another mission and a package without a pair never record a release.
            $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true))
            $plain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPlainPackageBytes)
            $versionless = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'PROJECT.json' = $script:PackageUtf8.GetBytes('{"mission_id":"dlss5","rerun":true}' + $script:PackageNewline) }))
            foreach ($refused in @($edited, $plain, $versionless)) { Assert-PluriBotThrows { Write-PluriBotReleaseTrust $refused } ([InvalidOperationException]) 'A package that is no published DLSS release recorded a release.' 'Only a published DLSS release records a release.' }
            Assert-PluriBotEqual ([IO.File]::ReadAllText((Get-PluriBotEngineFilePath))) $engineBefore 'A refused release record write changed the engine file.'
        }
        finally { Exit-PluriBotBootstrapLock $lock }
        Assert-PluriBotEqual ([IO.File]::ReadAllText($machinePath)) $machineBefore 'A release record write touched the machine notes.'
    }
}

Invoke-PluriBotCase 'store hardware and display migration covers every state and a later v52 rewrite' {
    Invoke-PluriBotStoreCase -Name 'store-hardware-migration' -Body {
        param($Case)
        $legacy = [ordered]@{ gpu = 'Old GPU'; cpu = 'Old CPU'; probe_status = 'verified'; 'display.desk.alias' = 'My Desk'; 'display.desk.observed_name' = 'Old Monitor'; display_topology_status = 'verified' }
        $machine = (New-PluriBotLegacyMachineNotes)
        $machine['hardware_constraints'] = 'user note'
        foreach ($key in $legacy.Keys) { $machine[$key] = $legacy[$key] }
        $null = Write-PluriBotTestStoreNotes -Notes $machine -Machine
        # Nothing copied yet: everything moves in one engine file write, then leaves the machine notes in a second.
        Move-PluriBotLegacyHardwareKeys
        $engine = Read-PluriBotTestStoreNotes
        foreach ($key in $legacy.Keys) { Assert-PluriBotEqual $engine[$key] $legacy[$key] "The engine file did not receive $key." }
        $machine = Read-PluriBotTestStoreNotes -Machine
        Assert-PluriBotTrue (@($machine.Keys | Where-Object { $_ -cin @('gpu', 'cpu', 'probe_status', 'display_topology_status') -or ([string]$_).StartsWith('display.', [StringComparison]::Ordinal) }).Count -eq 0) 'Legacy hardware keys stayed in the machine notes.'
        Assert-PluriBotTrue ($machine['hardware_constraints'] -ceq 'user note' -and $machine['bootstrap_checksum.52'] -ceq ('a' * 64)) 'Migration removed hardware_constraints or trust from the machine notes.'
        # Done: a second run writes nothing.
        $stamps = @((Get-Item -LiteralPath (Get-PluriBotEngineFilePath)).LastWriteTimeUtc, (Get-Item -LiteralPath (Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md')).LastWriteTimeUtc)
        $bytes = @([IO.File]::ReadAllBytes((Get-PluriBotEngineFilePath)), [IO.File]::ReadAllBytes((Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md')))
        Move-PluriBotLegacyHardwareKeys
        Assert-PluriBotTrue ((Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Get-PluriBotEngineFilePath))) -Right $bytes[0]) -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md'))) -Right $bytes[1])) 'A finished migration wrote again.'
        Assert-PluriBotTrue ((Get-Item -LiteralPath (Get-PluriBotEngineFilePath)).LastWriteTimeUtc -eq $stamps[0]) 'A finished migration rewrote the engine file.'
        # Copied but not removed, as a crash between the two writes or a v52 copy writing its keys back leaves it: the engine file keeps its
        # own values, gains only the keys it lacks, and the machine notes are cleaned again.
        $machine = Read-PluriBotTestStoreNotes -Machine
        $machine['gpu'] = 'v52 GPU'
        $machine['display.desk.alias'] = 'v52 Desk'
        $machine['ram_mib'] = '1024'
        $null = Write-PluriBotTestStoreNotes -Notes $machine -Machine
        Move-PluriBotLegacyHardwareKeys
        $engine = Read-PluriBotTestStoreNotes
        Assert-PluriBotTrue ($engine['gpu'] -ceq 'Old GPU' -and $engine['display.desk.alias'] -ceq 'My Desk' -and $engine['ram_mib'] -ceq '1024') 'Re-migration did not keep the engine file''s values and add only missing keys.'
        Assert-PluriBotTrue (-not (Read-PluriBotTestStoreNotes -Machine).Contains('gpu') -and -not (Read-PluriBotTestStoreNotes -Machine).Contains('ram_mib')) 'Re-migration left the rewritten keys in the machine notes.'
    }
    # A machine without display records moves its hardware keys alone.
    Invoke-PluriBotStoreCase -Name 'store-hardware-no-display' -Body {
        param($Case)
        $machine = (New-PluriBotLegacyMachineNotes)
        $machine['gpu'] = 'Old GPU'
        $null = Write-PluriBotTestStoreNotes -Notes $machine -Machine
        Move-PluriBotLegacyHardwareKeys
        $engine = Read-PluriBotTestStoreNotes
        Assert-PluriBotTrue ($engine['gpu'] -ceq 'Old GPU' -and @($engine.Keys | Where-Object { ([string]$_).StartsWith('display.', [StringComparison]::Ordinal) }).Count -eq 0) 'A machine without display records was not migrated.'
        Assert-PluriBotTrue (-not (Read-PluriBotTestStoreNotes -Machine).Contains('gpu')) 'The machine notes kept the moved key.'
    }
}

Invoke-PluriBotCase 'store game notes migration covers every state' {
    Invoke-PluriBotStoreCase -Name 'store-notes-migration' -Body {
        param($Case)
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        $notesPath = Join-Path $Case.Game 'DLSS5-Bot.md'
        $write = {
            param([string]$Marker, [string]$Fingerprint)
            $notes = New-PluriBotGameNotesFixture
            $notes['game_fingerprint'] = $Fingerprint
            $notes['game_name'] = 'Store Game'
            $notes['steam_appid'] = ''
            $notes['main_executables'] = 'game.exe'
            $notes['last_checked'] = '2026-01-01T00:00:00Z'
            $notes['transaction_status'] = $Marker
            $notes['status'] = 'mine'
            $notes['visual_verification'] = 'agent text'
            Write-PluriBotNotesFileAtomically -Path $notesPath -Notes $notes -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker -KnownOrder $GameNotesOrder

            return Read-PluriBotNotesFile -Path $notesPath -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker
        }
        $record = { (Get-PluriBotLocationState -Location $step.Location).Record.Notes }
        $assertMigrated = {
            param([string]$Label)
            $after = Read-PluriBotNotesFile -Path $notesPath -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker
            Assert-PluriBotEqual @($GameNotesMovedKeys | Where-Object { $after.Contains($_) }).Count 0 "$Label left moved keys in the game notes."
            Assert-PluriBotTrue ($after['status'] -ceq 'mine' -and $after['visual_verification'] -ceq 'agent text' -and $after['game_fingerprint'] -ceq $step.Identity.Fingerprint) "$Label changed agent-only keys or the fingerprint."
        }
        # Marker present and not copied: copied into the record, then the moved keys leave the game notes.
        $notes = & $write 'stage A: unpacking' $step.Identity.Fingerprint
        Assert-PluriBotTrue (Invoke-PluriBotGameNotesMigration -GameNotesPath $notesPath -GameNotes $notes -Location $step.Location -Fingerprint $step.Identity.Fingerprint) 'Migration reported no change.'
        Assert-PluriBotEqual (& $record)['transaction_status'] 'stage A: unpacking' 'The marker was not copied into the record.'
        & $assertMigrated 'Copying the marker'
        # Marker copied, keys not removed: the record keeps the marker and the keys are removed.
        $notes = & $write 'stage A: unpacking' $step.Identity.Fingerprint
        $null = Invoke-PluriBotGameNotesMigration -GameNotesPath $notesPath -GameNotes $notes -Location $step.Location -Fingerprint $step.Identity.Fingerprint
        Assert-PluriBotEqual (& $record)['transaction_status'] 'stage A: unpacking' 'An already copied marker was changed.'
        & $assertMigrated 'Removing after a copy'
        # No marker: the record is not written, and the keys are removed.
        $null = Update-PluriBotLocationRecord -Location $step.Location -Change { param($recordNotes) $recordNotes['transaction_status'] = '' }
        $recordBytes = [IO.File]::ReadAllBytes($step.Result.Path)
        $notes = & $write '' $step.Identity.Fingerprint
        $null = Invoke-PluriBotGameNotesMigration -GameNotesPath $notesPath -GameNotes $notes -Location $step.Location -Fingerprint $step.Identity.Fingerprint
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($step.Result.Path)) -Right $recordBytes) 'Migration without a marker wrote the record.'
        & $assertMigrated 'Migration without a marker'
        # Done: nothing to change writes nothing.
        $notes = Read-PluriBotNotesFile -Path $notesPath -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker
        Assert-PluriBotEqual (Invoke-PluriBotGameNotesMigration -GameNotesPath $notesPath -GameNotes $notes -Location $step.Location -Fingerprint $step.Identity.Fingerprint) $false 'Migrated game notes were written again.'
        # A legacy fingerprint, which the guard accepted before migration, is brought to the current one in the same write.
        $notes = & $write '' ('1' * 64)
        $null = Invoke-PluriBotGameNotesMigration -GameNotesPath $notesPath -GameNotes $notes -Location $step.Location -Fingerprint $step.Identity.Fingerprint
        & $assertMigrated 'A legacy fingerprint migration'
    }
}

Invoke-PluriBotCase 'store task session writes the location record without touching game notes and states a leftover marker' {
    $steamApps = Join-Path (Join-Path $script:ScratchRoot 'store-task-notes') 'steamapps'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-task-notes' -GameDirectory (Join-Path (Join-Path $steamApps 'common') 'Fixture Game') -StubBody @($script:StorePromptStubLine)
    [IO.File]::WriteAllBytes((Join-Path $fixture.Game 'game.exe'), [byte[]](1))
    [IO.File]::WriteAllText((Join-Path $steamApps 'appmanifest_123.acf'), "`"AppState`"`r`n{`r`n`"appid`" `"123`"`r`n`"installdir`" `"Fixture Game`"`r`n}`r`n", [Text.UTF8Encoding]::new($false))
    $legacyFingerprint = Get-Sha256Text -Text (@('steam_appid=123 ', 'folder=fixture game', 'executables=game.exe') -join "`n")
    $stableFingerprint = Get-Sha256Text -Text (@('steam_appid=123', 'folder=fixture game', 'executables=game.exe') -join "`n")
    $writeNotes = {
        param([string]$Marker)
        $notes = New-PluriBotGameNotesFixture
        $notes['game_fingerprint'] = $legacyFingerprint
        $notes['game_name'] = 'Fixture Game'
        $notes['last_checked'] = '2026-01-01T00:00:00Z'
        $notes['transaction_status'] = $Marker
        Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $notes -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker -KnownOrder $GameNotesOrder
    }
    & $writeNotes 'stage A: before swap'
    $null = Set-PluriBotFixtureArmed $fixture
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    foreach ($case in @(@('stage A: before swap', 'stage A: before swap'), @('', 'none'))) {
        & $writeNotes $case[0]
        $before = [IO.File]::ReadAllBytes($fixture.GameNotesPath)
        Remove-Item -LiteralPath $capture -ErrorAction SilentlyContinue
        # A one-word task keeps cmd's quote handling intact for a package path with a space in it.
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('describe-the-setup') -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
        Assert-PluriBotEqual $process.ExitCode 0 "The task session failed: $($process.StandardOutput) $($process.StandardError)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.GameNotesPath)) -Right $before) 'A task session changed the game notes.'
        $prompt = Read-PluriBotPromptCapture $capture
        Assert-PluriBotTrue ([regex]::IsMatch($prompt, '(?m)^legacy_transaction_status: ' + [regex]::Escape($case[1]) + '\r?$')) "The task prompt did not state the leftover marker as $($case[1])."
        $record = Get-PluriBotFixtureLocationRecord $fixture
        Assert-PluriBotEqual $record['game_fingerprint'] $stableFingerprint 'A task session did not rewrite a legacy fingerprint in the location record.'
        Assert-PluriBotEqual $record['transaction_status'] '' 'A task session copied a marker out of the game notes.'
    }
    # The next default session migrates the game notes in one sequence.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture
    $notes = Read-PluriBotNotesFile -Path $fixture.GameNotesPath -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker
    Assert-PluriBotTrue ($notes['game_fingerprint'] -ceq $stableFingerprint -and -not $notes.Contains('game_name') -and -not $notes.Contains('last_checked') -and -not $notes.Contains('transaction_status')) "The default session did not migrate the game notes (exit $($process.ExitCode)): $($process.StandardError)"
}

Invoke-PluriBotCase 'store transaction conflict refuses, including a pair arriving through a moved directory' {
    Invoke-PluriBotStoreCase -Name 'store-conflict' -Body {
        param($Case)
        $notesPath = Join-Path $Case.Game 'DLSS5-Bot.md'
        $identity = Get-GameIdentity -Dir $Case.Game
        $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
        $notes = New-PluriBotGameNotesFixture
        $notes['game_fingerprint'] = $identity.Fingerprint
        $notes['transaction_status'] = 'stage B'
        # Through a moved directory: no record here yet, and the orphan a takeover would select holds another marker.
        $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Moved Game' -Fields @{ folder_token = $location.Token; game_fingerprint = $identity.Fingerprint; transaction_status = 'stage A' }
        $message = ''
        try { $null = Get-PluriBotSessionLocationPlan -Location $location -GameIdentity $identity -GameNotes $notes -GameNotesPath $notesPath }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue ($message.Contains('(stage B)') -and $message.Contains('(stage A)') -and $message.Contains($notesPath) -and $message.Contains((Join-Path $orphan 'LOCATION.md'))) "A conflict through a moved directory did not refuse naming both values and files: $message"
        # At this location's own record.
        Remove-PluriBotLocationFolder $orphan
        $null = Invoke-PluriBotTestLocationStep -Package $Case.Package
        $null = Update-PluriBotLocationRecord -Location $location -Change { param($recordNotes) $recordNotes['transaction_status'] = 'stage A' }
        $message = ''
        try { $null = Get-PluriBotSessionLocationPlan -Location $location -GameIdentity $identity -GameNotes $notes -GameNotesPath $notesPath }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue ($message.Contains('(stage B)') -and $message.Contains('(stage A)') -and $message.Contains($location.RecordPath)) "A conflict with this location's record did not refuse: $message"
        # Equal markers, or a marker on one side only, are no conflict.
        $notes['transaction_status'] = 'stage A'
        $null = Get-PluriBotSessionLocationPlan -Location $location -GameIdentity $identity -GameNotes $notes -GameNotesPath $notesPath
        $notes['transaction_status'] = ''
        $null = Get-PluriBotSessionLocationPlan -Location $location -GameIdentity $identity -GameNotes $notes -GameNotesPath $notesPath
    }
}

Invoke-PluriBotCase 'store location folder without a readable record counts as unreadable' {
    Invoke-PluriBotStoreCase -Name 'store-creation-crash' -Body {
        param($Case)
        $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
        $own = Join-Path (Get-PluriBotLocationsDirectory) $location.FolderName
        New-Item -ItemType Directory -Force $own | Out-Null
        $message = ''
        try { $null = Invoke-PluriBotTestLocationStep -Package $Case.Package }
        catch [IO.InvalidDataException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue $message.Contains('The folder holds no LOCATION.md.') "A record folder without its record did not refuse the session at its location: $message"
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $own -Force).Count 0 'A refused session wrote into the empty record folder.'
        # At another location it is listed as unreadable and never taken over.
        $elsewhere = Join-Path (Get-PluriBotLocationsDirectory) ((Get-PluriBotTestLocationFolderName 'C:\Gone\Crashed Game'))
        New-Item -ItemType Directory -Force $elsewhere | Out-Null
        # A folder without the hash suffix is not a record at all, so it is neither unreadable nor an orphan.
        New-Item -ItemType Directory -Force (Join-Path (Get-PluriBotLocationsDirectory) 'stray-folder') | Out-Null
        Remove-Item -LiteralPath $own
        $scan = Get-PluriBotLocationOrphans -Folders @(Get-PluriBotLocationFolders) -ExcludeHash $location.Hash
        Assert-PluriBotTrue ($scan.Unreadable.Count -eq 1 -and $scan.Unreadable[0].Folder.Path -ceq $elsewhere -and $scan.Orphans.Count -eq 0) 'A folder without a record was not counted as unreadable.'
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Assert-PluriBotTrue ($step.Result.Created -and (Test-Path -LiteralPath $elsewhere)) 'A folder without a record was taken over or removed.'
    }
}

Invoke-PluriBotCase 'store engine file writes keep existing trust entries' {
    Invoke-PluriBotStoreCase -Name 'store-trust-kept' -Body {
        param($Case)
        $trust = New-PluriBotTrustFixture -Whole @{ '52-1' = ('a' * 64); $script:CandidateVersion = $script:CandidateIdentity.PublishedSha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $null = Write-PluriBotTestStoreNotes -Notes $trust.Notes
        $lock = Enter-PluriBotBootstrapLock
        try {
            $current = Read-PluriBotEngineFile
            $dropped = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
            foreach ($key in $current.Notes.Keys) { if ($key -cne 'release_trust.52-1') { $dropped[$key] = $current.Notes[$key] } }
            Assert-PluriBotThrows { Write-PluriBotEngineFileNotes -Notes $dropped -Current $current } ([IO.InvalidDataException]) 'An engine file write dropped a trust entry.' 'Engine file update would change a release trust record.'
            $changed = Read-PluriBotTestStoreNotes
            $changed['engine_trust.' + $script:CandidateVersion] = ('9' * 64)
            Assert-PluriBotThrows { Write-PluriBotEngineFileNotes -Notes $changed -Current $current } ([IO.InvalidDataException]) 'An engine file write changed a trust entry.' 'Engine file update would change an engine trust record.'
        }
        finally { Exit-PluriBotBootstrapLock $lock }
        $hardware = Get-PluriBotHardwareSnapshot -GpuProbe { [pscustomobject]@{ Status = 'not-found'; Path = ''; Evidence = 'none'; Gpu = $null } }
        $null = Update-PluriBotEngineHardware -Identity $script:CandidateIdentity -Hardware $hardware
        $engine = Read-PluriBotTestStoreNotes
        Assert-PluriBotTrue ($engine['release_trust.52-1'] -ceq ('a' * 64) -and $engine['engine_trust.' + $script:CandidateVersion] -ceq $script:CandidateIdentity.EngineSha256 -and $engine['gpu_probe_status'] -ceq 'not-found') 'The hardware snapshot write did not keep every trust entry.'
    }
}

Invoke-PluriBotCase 'store first session and first hardware probe on a v52 machine move a customized display alias' {
    # live-input: asserts on what this machine's hardware and display probes returned, not a fixture.
    foreach ($kind in @('session', 'probe')) {
        $fixture = New-PluriBotIsolatedLaunchFixture -Name ('store-v52-machine-' + $kind)
        # The trust is in the engine file; the machine notes hold the v52 hardware keys beside a legacy trust record.
        Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $notes = New-PluriBotLegacyMachineNotes
        foreach ($pair in @(@('last_checked', '2026-01-01T00:00:00Z'), @('gpu', 'Old GPU'), @('hardware_constraints', 'user note'), @('display_topology_status', 'verified'), @('display.desk.alias', 'My Desk'), @('display.desk.observed_name', 'Old Monitor'), @('display.desk.connection', 'HDMI'), @('display.desk.resolution', '1920x1080'), @('display.desk.availability', 'active'))) { $notes[$pair[0]] = $pair[1] }
        New-Item -ItemType Directory -Force $fixture.MachineDirectory | Out-Null
        $machinePath = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
        [IO.File]::WriteAllText($machinePath, (ConvertTo-PluriBotNotesDocument -Notes $notes -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker -KnownOrder $MachineNotesOrder), [Text.UTF8Encoding]::new($false))
        if ($kind -ceq 'session') { $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture }
        else { $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--internal-hardware-probe', $fixture.Updater) -WorkingDirectory $fixture.Game -Environment @{ LOCALAPPDATA = $fixture.LocalAppData } }
        Assert-PluriBotTrue ($process.ExitCode -in @(0, 4)) "The first $kind on a v52 machine failed: $($process.ExitCode) $($process.StandardError)"
        $engine = Read-PluriBotFixtureEngineFile $fixture
        Assert-PluriBotEqual $engine['display.desk.alias'] 'My Desk' "The first $kind did not land the customized display alias in the engine file."
        $machine = Read-PluriBotNotesFile -Path $machinePath -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker
        Assert-PluriBotTrue (@($machine.Keys | Where-Object { ([string]$_).StartsWith('display.', [StringComparison]::Ordinal) -or $_ -cin @('gpu', 'last_checked', 'display_topology_status') }).Count -eq 0) "The first $kind left hardware or display keys in the machine notes."
        Assert-PluriBotEqual $machine['hardware_constraints'] 'user note' "The first $kind removed hardware_constraints from the machine notes."
    }
}

Invoke-PluriBotCase 'store marker set through the channel during a session survives its status and display writes' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-channel-session' -StubBody @(
        'call "%PLURI_BOT_TEST_UPDATER%" --internal-location-set transaction_status "stage 2: copy (dlls) to C:/Games/x" > "%PLURI_BOT_TEST_CHANNEL_OUT%" 2>&1',
        '>"%PLURI_BOT_TEST_CHANNEL_CODE%" echo %ERRORLEVEL%'
    )
    $out = Join-Path $fixture.StubRoot 'channel.txt'
    $code = Join-Path $fixture.StubRoot 'code.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_UPDATER = $fixture.Updater; PLURI_BOT_TEST_CHANNEL_OUT = $out; PLURI_BOT_TEST_CHANNEL_CODE = $code }
    Assert-PluriBotEqual ([IO.File]::ReadAllText($code).Trim()) '0' "The channel failed inside the session: $([IO.File]::ReadAllText($out))"
    Assert-PluriBotTrue ([IO.File]::ReadAllText($out).Contains('transaction_status: stage 2: copy (dlls) to C:/Games/x')) 'The channel did not print the written value.'
    Assert-PluriBotEqual $process.ExitCode 4 'The session without a target display did not end pending.'
    $record = Get-PluriBotFixtureLocationRecord $fixture
    Assert-PluriBotEqual $record['transaction_status'] 'stage 2: copy (dlls) to C:/Games/x' 'The session''s own writes lost the marker the agent set.'
    Assert-PluriBotTrue ($record['session_status'] -ceq 'display_selection_pending' -and ([string]$record['display_check']).StartsWith('pending: ', [StringComparison]::Ordinal)) 'The session status and display finding were not written.'
}

Invoke-PluriBotCase 'store refused sessions write nothing, project knowledge included' {
    # Each launch follows a status launch, so trust is already reconciled and the refused session is the only thing that could write.
    $prepare = {
        param([string]$Name)
        $fixture = New-PluriBotIsolatedLaunchFixture -Name $Name -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
        $null = Get-PluriBotLaunchStatus $fixture
        $null = Set-PluriBotFixtureArmed $fixture

        return $fixture
    }
    $refuse = {
        param($Fixture, [string[]]$Expected)
        $before = Get-PluriBotFixtureStoreState $Fixture
        $started = Join-Path $Fixture.StubRoot 'started.txt'
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $Fixture -Environment @{ PLURI_BOT_TEST_STARTED_PATH = $started }
        $output = $process.StandardOutput + $process.StandardError
        Assert-PluriBotEqual $process.ExitCode 4 "The session was not refused: $output"
        foreach ($text in $Expected) { Assert-PluriBotTrue $output.Contains($text) "The refusal did not say [$text]: $output" }
        Assert-PluriBotEqual (Get-PluriBotFixtureStoreState $Fixture) $before 'A refused session wrote into the store or the game notes.'
        Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $Fixture.MachineDirectory 'DLSS5_PROJECT_KNOWLEDGE.md')) $false 'A refused session wrote project knowledge.'
        Assert-PluriBotEqual (Test-Path -LiteralPath $started) $false 'A refused session started its agent.'
    }
    # The game notes belong to another game.
    $fixture = & $prepare 'store-refused-notes'
    $notes = New-PluriBotGameNotesFixture
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $notes -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker -KnownOrder $GameNotesOrder
    & $refuse $fixture @(($fixture.GameNotesPath + ' belongs to a different game'))
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'engine\locations')) $false 'A refused session created a location record.'
    # The location record belongs to another game.
    $fixture = & $prepare 'store-refused-record'
    $location = Get-PluriBotFixtureLocation $fixture
    $null = Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action { Write-PluriBotTestLocationRecord -LocationPath $location.Path -Fields @{ folder_token = $location.Token; game_fingerprint = ('f' * 64) } }
    & $refuse $fixture @(($location.RecordPath + ' belongs to a different game'))
    # The game notes and the location record hold different transaction markers.
    $fixture = & $prepare 'store-refused-conflict'
    $location = Get-PluriBotFixtureLocation $fixture
    $fingerprint = (Get-GameIdentity -Dir $fixture.Game).Fingerprint
    $null = Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action { Write-PluriBotTestLocationRecord -LocationPath $location.Path -Fields @{ folder_token = $location.Token; game_fingerprint = $fingerprint; transaction_status = 'stage A' } }
    $notes = New-PluriBotGameNotesFixture
    $notes['game_fingerprint'] = $fingerprint
    $notes['transaction_status'] = 'stage B'
    Write-PluriBotNotesFileAtomically -Path $fixture.GameNotesPath -Notes $notes -BeginMarker $GameNotesBeginMarker -EndMarker $GameNotesEndMarker -KnownOrder $GameNotesOrder
    & $refuse $fixture @('(stage B) differs from the one in', '(stage A)')
}

Invoke-PluriBotCase 'store session-end readback of the engine file and the location record exits 5 on damage' {
    foreach ($target in @('engine', 'record')) {
        $fixture = New-PluriBotIsolatedLaunchFixture -Name ('store-damage-' + $target) -StubBody @('echo broken>"%PLURI_BOT_TEST_DAMAGE%"')
        $path = if ($target -ceq 'engine') { Join-Path (Join-Path $fixture.MachineDirectory 'engine') 'ENGINE.md' } else { (Get-PluriBotFixtureLocation $fixture).RecordPath }
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_DAMAGE = $path }
        Assert-PluriBotProcessRefused $process 5 "Damage to the $target did not exit 5." "$path cannot be used: Notes markers are missing, duplicated, or reversed."
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path).Trim()) 'broken' "The damaged $target was rewritten."
    }
}

Invoke-PluriBotCase 'store session-end readback exits 5 when the machine notes disappear during the session' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-machine-deleted' -StubBody @('del "%PLURI_BOT_TEST_DAMAGE%"')
    $path = Join-Path $fixture.MachineDirectory 'DLSS5_MACHINE_NOTES.md'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_DAMAGE = $path }
    Assert-PluriBotProcessRefused $process 5 'Machine notes deleted during the session did not exit 5.' 'Could not validate shared notes after the agent session: Required guarded path is absent.'
}

Invoke-PluriBotCase 'store write channel accepts, clears and refuses values, keys and copies, and takes no guard' {
    Assert-PluriBotTrue (Test-PluriBotLocationValue 'stage 2: copy C:/Games/x (part 1)') 'A value with spaces, colons, slashes and parentheses was refused.'
    Assert-PluriBotTrue (Test-PluriBotLocationValue '') 'The empty value was refused.'
    foreach ($bad in @('say "hi"', 'at 50%', "two`r`nlines", "tab`there", ('x' * 1025), ('caf' + [char]233))) { Assert-PluriBotTrue (-not (Test-PluriBotLocationValue $bad)) "A value that cannot be carried was accepted: [$bad]" }
    Assert-PluriBotTrue (Test-PluriBotLocationValue ('x' * 1024)) 'A value of 1024 characters was refused.'
    # An untrusted copy is refused before anything is read or written.
    $untrusted = New-PluriBotIsolatedLaunchFixture -Name 'store-channel-untrusted' -NoReleaseRecord
    $process = Invoke-PluriBotLocationChannel $untrusted @('transaction_status', 'stage 1')
    Assert-PluriBotTrue ($process.ExitCode -eq 4 -and $process.StandardError.Contains('This copy''s engine is not trusted on this machine, so the marker was not recorded.')) "An untrusted copy was not refused: $($process.ExitCode) $($process.StandardError)"
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $untrusted.MachineDirectory 'engine')) $false 'An untrusted copy wrote into the engine store.'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-channel'
    $null = Get-PluriBotLaunchStatus $fixture
    $location = Get-PluriBotFixtureLocation $fixture
    # Without a record the channel refuses, naming the record's path, and never creates one.
    $process = Invoke-PluriBotLocationChannel $fixture @('transaction_status', 'stage 1')
    Assert-PluriBotProcessRefused $process 4 'A missing record was not refused naming its path.' "No location record exists for this folder at $($location.RecordPath)."
    Assert-PluriBotEqual (Test-Path -LiteralPath $location.FolderPath) $false 'The channel created a location record.'
    $fingerprint = (Get-GameIdentity -Dir $fixture.Game).Fingerprint
    $null = Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action { Write-PluriBotTestLocationRecord -LocationPath $location.Path -Fields @{ folder_token = $location.Token; game_fingerprint = $fingerprint; session_status = 'agent_session_ended' } }
    $value = 'stage 2: copy C:/Games/x (part 1)'
    $process = Invoke-PluriBotLocationChannel $fixture @('transaction_status', $value)
    Assert-PluriBotTrue ($process.ExitCode -eq 0 -and $process.StandardOutput.Contains('transaction_status: ' + $value)) "An accepted value was not written and printed: $($process.ExitCode) $($process.StandardOutput) $($process.StandardError)"
    $record = Get-PluriBotFixtureLocationRecord $fixture
    Assert-PluriBotTrue ($record['transaction_status'] -ceq $value -and $record['session_status'] -ceq 'agent_session_ended') 'The channel did not write only the marker.'
    $recordBytes = [IO.File]::ReadAllBytes($location.RecordPath)
    foreach ($arguments in @(@('session_status', 'x'), @('transaction_status', 'say "hi"'), @('transaction_status', 'at 50%b'), @('transaction_status', ('x' * 1025)), @('transaction_status', 'a', 'b'), @('transaction_status'))) {
        $process = Invoke-PluriBotLocationChannel $fixture $arguments
        # An argument beyond the key and the value is refused without text, before the channel reads any of them.
        if ($arguments.Count -gt 2) { Assert-PluriBotProcessRefusedSilently $process "The channel accepted [$($arguments -join '] [')]." }
        else { Assert-PluriBotProcessRefused $process 2 "The channel accepted [$($arguments -join '] [')]." 'Usage: DLSS5-Bot.cmd --internal-location-set transaction_status "value"' }
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($location.RecordPath)) -Right $recordBytes) "A refused value [$($arguments -join '] [')] changed the record."
    }
    # A session holding the folder guard does not block the channel, which never takes it.
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
    try {
        $process = Invoke-PluriBotLocationChannel $fixture @('transaction_status', '')
        Assert-PluriBotEqual $process.ExitCode 0 "The channel was blocked by a held guard: $($process.StandardError)"
    }
    finally { Stop-PluriBotGuardHolder $holder }
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['transaction_status'] '' 'The empty value did not clear the marker.'
    # An unreadable record refuses and stays as it is.
    [IO.File]::WriteAllText($location.RecordPath, "broken`r`n", [Text.UTF8Encoding]::new($false))
    $process = Invoke-PluriBotLocationChannel $fixture @('transaction_status', 'stage 3')
    Assert-PluriBotProcessRefused $process 4 'An unreadable record was not refused.' "The location record $($location.RecordPath) cannot be used: Notes markers are missing, duplicated, or reversed."
    Assert-PluriBotEqual ([IO.File]::ReadAllText($location.RecordPath)) "broken`r`n" 'The channel replaced an unreadable record.'
}

Invoke-PluriBotCase 'store moved-location takeover, its crash state, ambiguous orphans, a changed token and a fingerprint mismatch' {
    Invoke-PluriBotStoreCase -Name 'store-takeover' -Body {
        param($Case)
        $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
        $identity = Get-GameIdentity -Dir $Case.Game
        $fields = @{ folder_token = $location.Token; game_fingerprint = $identity.Fingerprint; transaction_status = 'stage 3: swapping'; session_status = 'agent_session_ended'; game_name = 'Store Game' }
        $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Moved Game' -Fields $fields
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        $record = (Get-PluriBotLocationState -Location $location).Record.Notes
        Assert-PluriBotTrue (-not $step.Result.Created -and $record['transaction_status'] -ceq 'stage 3: swapping' -and $record['location_path'] -ceq $location.Path) 'The moved location was not taken over with its marker.'
        Assert-PluriBotEqual (Test-Path -LiteralPath $orphan) $false 'The superseded orphan was not removed after the takeover.'
        # The crash state between the two writes: the new record exists and the orphan is still there; the next session removes it.
        $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Moved Game' -Fields $fields
        $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
        Assert-PluriBotTrue ($null -ne $step.Plan.Superseded -and -not (Test-Path -LiteralPath $orphan)) 'An interrupted takeover was not completed.'
        Assert-PluriBotEqual (Get-PluriBotLocationState -Location $location).Record.Notes['transaction_status'] 'stage 3: swapping' 'Completing the takeover changed the record.'
    }
    $cases = [ordered]@{
        'two orphans with the same token and fingerprint' = { param($Location, $Identity) @(@('C:\Gone\First Copy', $Location.Token, $Identity.Fingerprint, 'stage 4'), @('C:\Gone\Second Copy', $Location.Token, $Identity.Fingerprint, 'stage 5')) }
        'a changed folder token' = { param($Location, $Identity) @(, @('C:\Gone\Other Volume', ('P' + ('1' * 64)), $Identity.Fingerprint, 'stage 6')) }
        'a fingerprint mismatch' = { param($Location, $Identity) @(, @('C:\Gone\Other Game', $Location.Token, ('f' * 64), 'stage 7')) }
    }
    foreach ($caseName in $cases.Keys) {
        $build = $cases[$caseName]
        Invoke-PluriBotStoreCase -Name ('store-fresh-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)) -Body {
            param($Case)
            $location = Get-PluriBotLocationIdentity -PackagePath $Case.Package
            $identity = Get-GameIdentity -Dir $Case.Game
            $orphans = @(foreach ($spec in @(& $build $location $identity)) { [pscustomobject]@{ Path = $spec[0]; Folder = (Write-PluriBotTestLocationRecord -LocationPath $spec[0] -Fields @{ folder_token = $spec[1]; game_fingerprint = $spec[2]; transaction_status = $spec[3] }); Marker = $spec[3]; Matches = $spec[2] -ceq $identity.Fingerprint } })
            $step = Invoke-PluriBotTestLocationStep -Package $Case.Package
            Assert-PluriBotTrue ($step.Result.Created -and (Get-PluriBotLocationState -Location $location).Record.Notes['transaction_status'] -ceq '') "$caseName did not give a fresh record."
            foreach ($orphan in $orphans) { Assert-PluriBotTrue (Test-Path -LiteralPath $orphan.Folder) "$caseName removed an orphan." }
            $named = Format-PluriBotAbandonedMarkers -Abandoned $step.Plan.Abandoned
            foreach ($orphan in $orphans) {
                $text = $orphan.Path + ' (record ' + (Join-Path $orphan.Folder 'LOCATION.md') + '): ' + $orphan.Marker
                Assert-PluriBotEqual $named.Contains($text) $orphan.Matches "$caseName did not name exactly the abandoned markers of this game: $named"
            }
        }
    }
    # The prompt names the abandoned marker.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-abandoned-prompt' -StubBody @($script:StorePromptStubLine)
    $fingerprint = (Get-GameIdentity -Dir $fixture.Game).Fingerprint
    $folder = Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action { New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null; Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Old Copy' -Fields @{ folder_token = ('P' + ('2' * 64)); game_fingerprint = $fingerprint; transaction_status = 'stage 9: half copied' } }
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    $null = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
    $prompt = Read-PluriBotPromptCapture $capture
    Assert-PluriBotTrue $prompt.Contains('orphaned_transaction_markers: C:\Gone\Old Copy (record ' + (Join-Path $folder 'LOCATION.md') + '): stage 9: half copied') 'The prompt did not name the abandoned marker.'
    Assert-PluriBotTrue ([regex]::IsMatch($prompt, '(?m)^transaction_status: \r?$')) 'A fresh record did not start without a marker.'
}

Invoke-PluriBotCase 'store session status is written before a malformed display record exits 5' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'store-status-before-display' -StubBody @('pwsh -NoProfile -File "%PLURI_BOT_TEST_AGENT_SCRIPT%" -GameNotesPath "%PLURI_BOT_TEST_GAME_NOTES_PATH%"')
    $agentScript = Join-Path $fixture.StubRoot 'write-invalid-target.ps1'
    [IO.File]::WriteAllText($agentScript, "param([string]`$GameNotesPath)`r`n`$end = '### === DLSS5_GAME_NOTES_' + 'END ==='`r`n`$text = [IO.File]::ReadAllText(`$GameNotesPath)`r`n[IO.File]::WriteAllText(`$GameNotesPath, `$text.Replace(`$end, '### target_display.tv.runtime_status: unverified' + [char]13 + [char]10 + `$end), [Text.UTF8Encoding]::new(`$false))`r`n", [Text.UTF8Encoding]::new($false))
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_AGENT_SCRIPT = $agentScript; PLURI_BOT_TEST_GAME_NOTES_PATH = $fixture.GameNotesPath }
    Assert-PluriBotProcessRefused $process 5 'A malformed target record did not exit 5.' 'Could not finalize game notes: Target display record is incomplete: target_display.tv.alias'
    Assert-PluriBotEqual (Get-PluriBotFixtureLocationRecord $fixture)['session_status'] 'agent_session_ended' 'The session status was lost to the malformed target record.'
}

Invoke-PluriBotCase 'store menu lists the engine store and removes orphaned, unreadable, mismatched and collision records on confirmation' {
    $opened = [Collections.Generic.List[string]]::new()
    $savedOpen = $script:PluriBotOpenFile
    $script:PluriBotOpenFile = { param($FilePath) $opened.Add($FilePath) }
    try {
        $bytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines)
        Invoke-PluriBotPackageInteraction -Name 'store-menu-game' -Bytes $bytes -Action {
            param($PackagePath, $Game)
            $location = Get-PluriBotLocationIdentity -PackagePath $PackagePath
            # Neither file exists yet: both are shown as not created, with nothing to open, and the menu offers the view.
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('n', 'Enter', 'Escape', 'Escape')
            $null = Invoke-PluriBotMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($output.Contains('[n] Stores') -and $output.Contains('  Engine file: ' + (Get-PluriBotEngineFilePath) + ' (not created)') -and $output.Contains('  This location''s record: ' + $location.RecordPath + ' (not created)')) "The view did not list both files as not created: $output"
            Assert-PluriBotTrue (-not $output.Contains('Open the engine file')) 'The view offered to open a file that does not exist.'
            # Both files present: each opens, and neither can be cleared.
            $lock = Enter-PluriBotBootstrapLock
            try { Write-PluriBotEngineFileNotes -Notes (New-PluriBotTrustFixture).Notes -Current (Read-PluriBotEngineFile) }
            finally { Exit-PluriBotBootstrapLock $lock }
            $null = Invoke-PluriBotTestLocationStep -Package $PackagePath
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('e', 'Enter', 'l', 'Enter', 'Escape')
            Invoke-PluriBotStoreMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($opened.Contains((Get-PluriBotEngineFilePath)) -and $opened.Contains($location.RecordPath)) "The view did not open both files: $($opened -join ', ')"
            Assert-PluriBotTrue ($output.Contains('(present)') -and -not $output.Contains('Clear the engine') -and -not $output.Contains('Clear this location')) "The view offered to clear a file, or did not show it present: $output"
            # An orphan with a pending marker and an unreadable folder are listed; a cancelled removal keeps the record.
            $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Listed Game' -Fields @{ folder_token = ('e' * 48); game_fingerprint = ('c' * 64); transaction_status = 'stage 8: pending' }
            $unreadable = Join-Path (Get-PluriBotLocationsDirectory) (Get-PluriBotTestLocationFolderName 'C:\Gone\Broken Game')
            New-Item -ItemType Directory -Force $unreadable | Out-Null
            [IO.File]::WriteAllText((Join-Path $unreadable 'LOCATION.md'), "broken`r`n")
            $view = Get-PluriBotStoreView -Path $PackagePath
            $orphanIndex = [array]::IndexOf(@($view.Removable | ForEach-Object { $_.Folder.Path }), $orphan) + 1
            $unreadableIndex = [array]::IndexOf(@($view.Removable | ForEach-Object { $_.Folder.Path }), $unreadable) + 1
            Assert-PluriBotTrue ($orphanIndex -gt 0 -and $unreadableIndex -gt 0) 'The orphan and the unreadable folder were not both listed.'
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @([string]$orphanIndex, 'Enter', 'Enter', 'Escape')
            Invoke-PluriBotStoreMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($output.Contains('the record of C:\Gone\Listed Game, a folder that no longer exists, with the pending transaction marker: stage 8: pending') -and $output.Contains('the record folder ' + (Split-Path -Leaf $unreadable) + ', whose contents cannot be read')) "The listing did not show the orphan's path and marker and the unreadable folder's name: $output"
            Assert-PluriBotTrue ($output.Contains('Remove the record of C:\Gone\Listed Game, a folder that no longer exists, with the pending transaction marker: stage 8: pending') -and $output.Contains('Kept; nothing was removed.')) "The confirmation did not show the marker, or a cancel removed the record: $output"
            Assert-PluriBotTrue (Test-Path -LiteralPath $orphan) 'A cancelled removal removed the orphan.'
            foreach ($target in @($orphan, $unreadable)) {
                $index = [array]::IndexOf(@((Get-PluriBotStoreView -Path $PackagePath).Removable | ForEach-Object { $_.Folder.Path }), $target) + 1
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @([string]$index, 'Enter', 'y', 'Enter', 'Escape')
                Invoke-PluriBotStoreMenu -Path $PackagePath
                Assert-PluriBotEqual (Test-Path -LiteralPath $target) $false "A confirmed removal did not remove $target"
            }
            # This location's record for another game, then a collision record in its place, are listed and removable.
            $own = (Get-PluriBotLocationState -Location $location).FolderPath
            foreach ($fieldsSet in @(@{ location_path = $location.Path; game_fingerprint = ('f' * 64); folder_token = $location.Token }, @{ location_path = 'C:\Elsewhere\Collided'; game_fingerprint = ('f' * 64); folder_token = $location.Token })) {
                $null = Write-PluriBotTestLocationRecord -LocationPath $fieldsSet['location_path'] -FolderName (Split-Path -Leaf $own) -Fields $fieldsSet
                $view = Get-PluriBotStoreView -Path $PackagePath
                Assert-PluriBotTrue (@($view.Removable | Where-Object { $_.Folder.Path -ceq $own -and $_.Kind -cin @('mismatch', 'collision') }).Count -eq 1) "This location's refused record was not listed: $($view.OwnStatus)"
                $index = [array]::IndexOf(@($view.Removable | ForEach-Object { $_.Folder.Path }), $own) + 1
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @([string]$index, 'Enter', 'y', 'Enter', 'Escape')
                Invoke-PluriBotStoreMenu -Path $PackagePath
                Assert-PluriBotEqual (Test-Path -LiteralPath $own) $false "This location's refused record was not removed: $($view.OwnStatus)"
            }
        }
        # The shared AppData copy lists the engine file and the removable records, but no record of its own. Pluri-Bot checks the same for the hello-world base.
        foreach ($variant in @(,@('slot', $script:CandidateBytes))) {
            Invoke-PluriBotPackageInteraction -Name ('store-menu-' + $variant[0]) -Bytes ([byte[]]$variant[1]) -Action {
                param($PackagePath, $Game)
                $path = $PackagePath
                if ($variant[0] -ceq 'slot') { $path = Get-PluriBotStorePath 'DLSS5-Bot.cmd'; [IO.File]::WriteAllBytes($path, [byte[]]$variant[1]) }
                $orphan = Write-PluriBotTestLocationRecord -LocationPath 'C:\Gone\Slot Game' -Fields @{ folder_token = ('e' * 48); game_fingerprint = ('c' * 64); transaction_status = 'stage 1' }
                $unreadable = Join-Path (Get-PluriBotLocationsDirectory) (Get-PluriBotTestLocationFolderName 'C:\Gone\Slot Broken')
                New-Item -ItemType Directory -Force $unreadable | Out-Null
                $view = Get-PluriBotStoreView -Path $path
                Assert-PluriBotTrue ($null -eq $view.OwnStatus -and $view.Removable.Count -eq 2) "The $($variant[0]) view did not list the records without one of its own: $($view.OwnStatus) $($view.Removable.Count)"
                foreach ($target in @($orphan, $unreadable)) {
                    $index = [array]::IndexOf(@((Get-PluriBotStoreView -Path $path).Removable | ForEach-Object { $_.Folder.Path }), $target) + 1
                    $script:PluriBotConsole = New-PluriBotSubstitutedConsole @([string]$index, 'Enter', 'y', 'Enter', 'Escape')
                    Invoke-PluriBotStoreMenu -Path $path
                    $output = $script:PluriBotConsole.Output -join "`n"
                    Assert-PluriBotEqual (Test-Path -LiteralPath $target) $false "The $($variant[0]) view did not remove $target"
                    Assert-PluriBotTrue (-not $output.Contains('This location''s record')) "The $($variant[0]) view showed a record of its own."
                }
            }
        }
    }
    finally { $script:PluriBotOpenFile = $savedOpen }
}
