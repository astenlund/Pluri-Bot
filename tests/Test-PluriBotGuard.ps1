# Loaded by Test-PluriBotEngine.ps1: the cases of the single-instance guard.

function Write-PluriBotTestGuardRecord {
    param([Parameter(Mandatory=$true)][string]$Token, [Parameter(Mandatory=$true)][Collections.IDictionary]$Fields)

    $path = Get-PluriBotGuardRecordPath $Token
    New-Item -ItemType Directory -Force (Split-Path -Parent $path) | Out-Null
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $Fields -Compress) + "`r`n", [Text.UTF8Encoding]::new($false))
}

function New-PluriBotTestGuardFields {
    param([Parameter(Mandatory=$true)][string]$Token, [int]$ProcessId = $PID, [string]$Started = '', [string]$Operation = 'execute', [string]$HostKind = '')

    if ($Started.Length -eq 0) { $Started = Get-PluriBotProcessStartStamp ([Diagnostics.Process]::GetProcessById($ProcessId)) }

    return [ordered]@{ schema_version = 1; token = $Token; pid = $ProcessId; started_utc = $Started; operation = $Operation; host = $HostKind; folder = 'C:\Games\Fixture' }
}

$script:GuardUnavailable = 'another DLSS5-Bot operation is running for this folder, and its details are unavailable. Close the other DLSS5-Bot windows for this folder, then try again.'

Invoke-PluriBotCase 'guard folder identity follows the folder, not its spelling' {
    $root = Join-Path $script:ScratchRoot 'guard-identity'
    $first = Join-Path $root 'A folder with a long name'
    $second = Join-Path $root 'second'
    $junction = Join-Path $root 'junction'
    New-Item -ItemType Directory -Force $first, $second | Out-Null
    New-Item -ItemType Junction -Path $junction -Target $first | Out-Null
    try {
        $token = Get-PluriBotGuardToken (Join-Path $first 'DLSS5-Bot.cmd')
        Assert-PluriBotTrue ($token -cmatch '\A[0-9a-f]{48}\z') "The file-ID token has the wrong form: $token"
        Assert-PluriBotEqual (Get-PluriBotGuardToken (Join-Path $junction 'DLSS5-Bot.cmd')) $token 'A junction to the folder gave another guard.'
        Assert-PluriBotEqual (Get-PluriBotGuardToken ((Join-Path $first 'DLSS5-Bot.cmd').ToUpperInvariant())) $token 'A case variant of the path gave another guard.'
        Assert-PluriBotEqual (Get-PluriBotGuardToken ($first + '\\DLSS5-Bot.cmd')) $token 'A doubled separator gave another guard.'
        Assert-PluriBotTrue ((Get-PluriBotGuardToken (Join-Path $second 'DLSS5-Bot.cmd')) -cne $token) 'Two folders shared one guard.'
        $short = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($first).ShortPath
        Assert-PluriBotTrue ($short -cne $first) "The volume that holds $root gives folders no short names, which this case needs."
        Assert-PluriBotEqual (Get-PluriBotGuardToken (Join-Path $short 'DLSS5-Bot.cmd')) $token 'The folder''s short name gave another guard.'
        $script:PluriBotGuardForcePathToken = $true
        try {
            $pathToken = Get-PluriBotGuardToken (Join-Path $first 'DLSS5-Bot.cmd')
            Assert-PluriBotTrue ($pathToken -cmatch '\AP[0-9a-f]{64}\z') "The path token has the wrong form: $pathToken"
            Assert-PluriBotEqual (Get-PluriBotGuardToken (Join-Path $junction 'DLSS5-Bot.cmd')) $pathToken 'The path token differs through a junction.'
            Assert-PluriBotEqual (Get-PluriBotGuardToken ((Join-Path $first 'DLSS5-Bot.cmd').ToLowerInvariant())) $pathToken 'The path token differs by case.'
            Assert-PluriBotEqual (Get-PluriBotGuardToken (Join-Path $short 'DLSS5-Bot.cmd')) $pathToken 'The path token differs for the folder''s short name.'
        }
        finally { $script:PluriBotGuardForcePathToken = $false }
        $message = ''
        try { $null = Get-PluriBotGuardToken (Join-Path $root 'absent\DLSS5-Bot.cmd') }
        catch [InvalidOperationException] { $message = $_.Exception.Message }
        Assert-PluriBotTrue $message.StartsWith('the single-instance guard could not identify this folder: ') "A missing folder did not refuse: $message"
    }
    finally { Remove-Item -LiteralPath $junction -Force }
}

Invoke-PluriBotCase 'guard holds, re-enters, releases and records its holder' {
    $root = Join-Path $script:ScratchRoot 'guard-lifecycle'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $package = Join-Path $game 'DLSS5-Bot.cmd'
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $token = Get-PluriBotGuardToken $package
        $recordPath = Get-PluriBotGuardRecordPath $token
        # A probe writes no record and leaves no hold.
        Assert-PluriBotFolderGuardFree $package
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $recordPath)) 'A probe wrote a holder record.'
        Assert-PluriBotEqual $script:PluriBotGuardHolds.Count 0 'A probe left a hold.'
        Assert-PluriBotThrows { Assert-PluriBotFolderGuardHeld $package } ([IO.InvalidDataException]) 'The backstop passed without a hold.' 'Internal error: a package copy write was attempted without the single-instance guard.'
        $outer = Enter-PluriBotFolderGuard -Path $package -Operation 'task'
        try {
            $fields = ConvertFrom-PluriBotJsonObject -Bytes ([IO.File]::ReadAllBytes($recordPath)) -Limit 4096
            Assert-PluriBotEqual ([string]::Join(',', @($fields.Keys))) 'schema_version,token,pid,started_utc,operation,host,folder' 'The record does not have exactly its fields in order.'
            Assert-PluriBotTrue ($fields['token'].GetString() -ceq $token -and $fields['pid'].GetInt32() -eq $PID -and $fields['operation'].GetString() -ceq 'task' -and $fields['host'].GetString() -ceq '' -and $fields['folder'].GetString() -ceq $game) 'The record does not describe this holder.'
            Assert-PluriBotEqual $fields['started_utc'].GetString() (Get-PluriBotProcessStartStamp ([Diagnostics.Process]::GetCurrentProcess())) 'The record does not carry this process start time.'
            Update-PluriBotFolderGuardHost 'codex'
            Assert-PluriBotEqual (ConvertFrom-PluriBotJsonObject -Bytes ([IO.File]::ReadAllBytes($recordPath)) -Limit 4096)['host'].GetString() 'codex' 'The host refresh did not land.'
            Assert-PluriBotFolderGuardHeld $package
            Assert-PluriBotFolderGuardFree $package
            $inner = Enter-PluriBotFolderGuard -Path $package -Operation 'package-write'
            Assert-PluriBotEqual $script:PluriBotGuardHolds[$token].Count 2 'Re-entry did not count.'
            Exit-PluriBotFolderGuard $inner
            Assert-PluriBotTrue (Test-Path -LiteralPath $recordPath) 'An inner release removed the record.'
            Assert-PluriBotEqual (ConvertFrom-PluriBotJsonObject -Bytes ([IO.File]::ReadAllBytes($recordPath)) -Limit 4096)['operation'].GetString() 'task' 'Re-entry rewrote the record.'
        }
        finally { Exit-PluriBotFolderGuard $outer }
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $recordPath)) 'The last release left the record.'
        Assert-PluriBotEqual $script:PluriBotGuardHolds.Count 0 'The last release left a hold.'
        # A record that cannot be written is reported, and the operation still holds the guard.
        Remove-Item -LiteralPath (Get-PluriBotStorePath 'guards') -Recurse -Force
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'guards'), 'not a directory')
        $saved = $script:PluriBotConsole
        try {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $held = Enter-PluriBotFolderGuard -Path $package -Operation 'execute'
            Assert-PluriBotTrue ($script:PluriBotGuardHolds.ContainsKey($token)) 'A record write failure dropped the hold.'
            Exit-PluriBotFolderGuard $held
            Assert-PluriBotTrue (($script:PluriBotConsole.Output -join "`n").Contains('The guard''s holder details could not be recorded: ')) 'A record write failure was not reported.'
        }
        finally { $script:PluriBotConsole = $saved; Remove-Item -LiteralPath (Get-PluriBotStorePath 'guards') -Force }
    }
}

Invoke-PluriBotCase 'guard refusal names a usable holder and reports the details unavailable otherwise' {
    $root = Join-Path $script:ScratchRoot 'guard-records'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $package = Join-Path $game 'DLSS5-Bot.cmd'
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $token = Get-PluriBotGuardToken $package
        Assert-PluriBotEqual (Get-PluriBotGuardRefusal $token) $script:GuardUnavailable 'A missing record did not report the details unavailable.'
        $start = [Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime()
        $local = [datetime]::new($start.Ticks - ($start.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        foreach ($case in @(@('execute', 'session'), @('task', 'session'), @('diagnose', 'session'), @('update', 'update'), @('adopt', 'bootstrap adoption'), @('package-write', 'package change'))) {
            Write-PluriBotTestGuardRecord $token (New-PluriBotTestGuardFields -Token $token -Operation $case[0])
            Assert-PluriBotEqual (Get-PluriBotGuardRefusal $token) "another DLSS5-Bot $($case[1]) is running for this folder (process $PID, started $local). Switch to that window and let it finish, or end process $PID in Task Manager, then try again." "The refusal for operation $($case[0]) is wrong."
        }
        Write-PluriBotTestGuardRecord $token (New-PluriBotTestGuardFields -Token $token -HostKind 'claude')
        Assert-PluriBotTrue (Get-PluriBotGuardRefusal $token).Contains("started $local, host claude).") 'The refusal did not name the host.'
        $endedInfo = [Diagnostics.ProcessStartInfo]::new('cmd.exe', '/d /c exit 0')
        $endedInfo.UseShellExecute = $false
        $endedInfo.CreateNoWindow = $true
        $ended = [Diagnostics.Process]::Start($endedInfo)
        $ended.WaitForExit()
        $endedStamp = $ended.StartTime.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
        $unusable = [ordered]@{
            'a malformed record' = $null
            'another token' = (New-PluriBotTestGuardFields -Token ('0' * 48))
            'an ended process' = (New-PluriBotTestGuardFields -Token $token -ProcessId $ended.Id -Started $endedStamp)
            'a reused process id' = (New-PluriBotTestGuardFields -Token $token -Started '2000-01-01T00:00:00Z')
            'an unknown operation' = (New-PluriBotTestGuardFields -Token $token -Operation 'arm')
            'an unknown host' = (New-PluriBotTestGuardFields -Token $token -HostKind 'vibe')
        }
        $ended.Dispose()
        foreach ($name in $unusable.Keys) {
            if ($null -eq $unusable[$name]) { [IO.File]::WriteAllText((Get-PluriBotGuardRecordPath $token), '{"schema_version":1') }
            else { Write-PluriBotTestGuardRecord $token $unusable[$name] }
            Assert-PluriBotEqual (Get-PluriBotGuardRefusal $token) $script:GuardUnavailable "A record with $name was used."
        }
        $extra = New-PluriBotTestGuardFields -Token $token
        $extra['more'] = 1
        Write-PluriBotTestGuardRecord $token $extra
        Assert-PluriBotEqual (Get-PluriBotGuardRefusal $token) $script:GuardUnavailable 'A record with an extra field was used.'
    }
}

Invoke-PluriBotCase 'guard ancestor check follows parent processes and fails closed' {
    $root = Join-Path $script:ScratchRoot 'guard-ancestor'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $package = Join-Path $game 'DLSS5-Bot.cmd'
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $token = Get-PluriBotGuardToken $package
        $parent = [int](Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $PID").ParentProcessId
        Write-PluriBotTestGuardRecord $token (New-PluriBotTestGuardFields -Token $token -ProcessId $parent)
        Assert-PluriBotTrue (Test-PluriBotGuardHolderAncestor $token) 'The parent process was not recognized as an ancestor.'
        # The listing is replaced in a child scope only, so the real one is back once the block ends.
        & {
            function Get-PluriBotProcessTable { throw [InvalidOperationException]::new('listing unavailable') }
            Assert-PluriBotTrue (-not (Test-PluriBotGuardHolderAncestor $token)) 'An ancestor walk that could not run passed.'
        }
        Write-PluriBotTestGuardRecord $token (New-PluriBotTestGuardFields -Token $token)
        Assert-PluriBotTrue (-not (Test-PluriBotGuardHolderAncestor $token)) 'The process itself passed as its own ancestor.'
        Remove-Item -LiteralPath (Get-PluriBotGuardRecordPath $token)
        Assert-PluriBotTrue (-not (Test-PluriBotGuardHolderAncestor $token)) 'A missing record passed as an ancestor.'
    }
}

Invoke-PluriBotCase 'guard refuses every guarded operation while another process holds the folder' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'guard-held' -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
    $started = Join-Path $fixture.StubRoot 'started.txt'
    $environment = @{ PLURI_BOT_TEST_STARTED_PATH = $started }
    $status = Get-PluriBotLaunchStatus $fixture
    $launch = { param([string[]]$Arguments) Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments $Arguments -Environment $environment }
    $request = { param([string]$Json) $path = Join-Path $fixture.Root ('request-' + [Guid]::NewGuid().ToString('N') + '.json'); [IO.File]::WriteAllText($path, $Json); $path }
    # The new-package box is due, so both of its choices are refused first, then accepted once the holder is gone.
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
    try {
        $before = [IO.File]::ReadAllBytes($fixture.Updater)
        $text = Get-PluriBotHolderText $holder
        foreach ($item in @('--internal-accept', '--internal-keep-disarmed')) {
            $process = & $launch @($item, $status.expect)
            Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains('Refused: ' + $text)) "$item was not refused naming the holder (exit $($process.ExitCode)): $($process.StandardOutput)"
        }
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $before) 'A refused box choice changed the copy.'
    }
    finally { Stop-PluriBotGuardHolder $holder }
    Assert-PluriBotEqual (& $launch @('--internal-accept', $status.expect)).ExitCode 0 'Accept did not run once the guard was free.'
    $status = Get-PluriBotLaunchStatus $fixture
    $folder = Join-Path $fixture.Root 'absorb'
    New-Item -ItemType Directory -Force $folder | Out-Null
    [IO.File]::WriteAllText((Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md'), "## Edited`r`n")
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
    try {
        $before = [IO.File]::ReadAllBytes($fixture.Updater)
        $text = Get-PluriBotHolderText $holder
        $refusals = [ordered]@{
            'Disarm' = @(@('--internal-disarm', $status.expect), ('Refused: ' + $text))
            'Arm' = @(@('--internal-arm', $status.expect), ('Refused: ' + $text))
            'Execute' = @(@('--internal-execute', $status.expect), ('Execute refused: ' + $text))
            'a command-line task' = @(@('a task'), ('Execute refused: ' + $text))
            'absorb' = @(@('--internal-absorb', $status.expect, $folder), ('Absorb failed; the package and the files are unchanged: ' + $text))
            'a project config write' = @(@('--internal-configure', $status.expect, (& $request '{"action":"set-project","rerun":false}')), ('Refused: ' + $text))
        }
        foreach ($name in $refusals.Keys) {
            $process = & $launch $refusals[$name][0]
            Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains($refusals[$name][1])) "$name was not refused naming the holder (exit $($process.ExitCode)): $($process.StandardOutput) $($process.StandardError)"
        }
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'An agent started while another process held the folder.'
        Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md')) 'A refused absorb removed its file.'
        # Machine config writes, Explode and the status view stay available.
        Assert-PluriBotEqual (& $launch @('--internal-configure', $status.expect, (& $request '{"action":"set-machine","field":"claude.model","value":"opus"}'))).ExitCode 0 'A machine config write was refused while the folder was held.'
        $process = & $launch @('--internal-configure', $status.expect, (& $request '{"action":"bake-seed","fields":["claude.model"]}'))
        Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains('Refused: ' + $text)) "A seed bake was not refused naming the holder: $($process.StandardOutput)"
        Assert-PluriBotEqual (& $launch @('--internal-explode')).ExitCode 0 'Explode was refused while the folder was held.'
        Assert-PluriBotEqual (& $launch @('--internal-status')).ExitCode 0 'The status view was refused while the folder was held.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $before) 'A refused operation changed the copy.'
        # A session in another folder still runs.
        $other = New-PluriBotIsolatedLaunchFixture -Name 'guard-other-folder' -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
        $otherStarted = Join-Path $other.StubRoot 'started.txt'
        $null = Invoke-PluriBotIsolatedLaunch -Fixture $other -Environment @{ PLURI_BOT_TEST_STARTED_PATH = $otherStarted }
        Assert-PluriBotTrue (Test-Path -LiteralPath $otherStarted) 'A session in another folder did not start while this one was held.'
        # Diagnose is guarded too: an empty .git directory is Git metadata git cannot inspect.
        New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null
        $process = & $launch @('--internal-diagnose')
        Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains('Diagnose refused: ' + $text)) "Diagnose was not refused naming the holder: $($process.StandardOutput)"
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'A diagnosis-only agent started while another process held the folder.'
    }
    finally { Stop-PluriBotGuardHolder $holder }
    $process = & $launch @('--internal-diagnose')
    Assert-PluriBotTrue (Test-Path -LiteralPath $started) "Diagnose did not start once the guard was free (exit $($process.ExitCode)): $($process.StandardOutput)"
}

Invoke-PluriBotCase 'guard counts an abandoned holder as ended and refuses when the mutex cannot be taken' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'guard-abandoned'
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
    Stop-PluriBotGuardHolder $holder -Kill
    Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
        $token = Enter-PluriBotFolderGuard -Path $fixture.Updater -Operation 'execute'
        try {
            $fields = ConvertFrom-PluriBotJsonObject -Bytes ([IO.File]::ReadAllBytes((Get-PluriBotGuardRecordPath $token))) -Limit 4096
            Assert-PluriBotEqual $fields['pid'].GetInt32() $PID 'The abandoned holder''s record was not overwritten.'
        }
        finally { Exit-PluriBotFolderGuard $token }
        # Another kind of object under the guard's name makes the mutex impossible to create.
        $squatter = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::ManualReset, 'Local\Pluri-Bot-GUARD-' + $token)
        try {
            $message = ''
            try { $null = Enter-PluriBotFolderGuard -Path $fixture.Updater -Operation 'package-write' }
            catch [InvalidOperationException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.StartsWith('the single-instance guard could not be taken: ') "A mutex that could not be created did not refuse: $message"
            Assert-PluriBotEqual $script:PluriBotGuardHolds.Count 0 'A failed acquisition left a hold.'
        }
        finally { $squatter.Dispose() }
    }
}

Invoke-PluriBotCase 'guard Execute holds the folder through the session and releases it on every branch' {
    $variants = [ordered]@{
        'a failed run' = @('{"mission_id":"dlss5","rerun":false}', 3, $false, 3)
        'a rerunnable mission''s run' = @('{"mission_id":"dlss5","rerun":true}', 0, $false, 0)
        'a run followed by the post-run disarm' = @('{"mission_id":"dlss5","rerun":false}', 0, $false, 0)
        'a run whose post-run disarm fails' = @('{"mission_id":"dlss5","rerun":false}', 0, $true, 4)
    }
    foreach ($name in $variants.Keys) {
        $variant = $variants[$name]
        $bytes = New-PluriBotPackageVariant -Bytes (New-PluriBotProjectJsonBytes -ProjectJson $variant[0]) -State (New-PluriBotStateLines -Armed $true)
        $result = Invoke-PluriBotPackageInteraction -Name ('guard-execute-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)) -Bytes $bytes -Action {
            param($PackagePath)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $savedMissionId = Get-Variable -Name PluriBotStartupMissionId -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            $script:PluriBotStartupMissionId = 'dlss5'
            try {
                # The session and its preflight are replaced in this scope, which the call below resolves them from.
                $observed = [pscustomobject]@{ Held = $false }
                $sessionCode = $variant[1]
                function Get-PluriBotLaunchPreflightRefusal { return '' }
                function Invoke-PluriBotGameSession { $observed.Held = $script:PluriBotGuardHolds.Count -eq 1; return $sessionCode }
                if ($variant[2]) { function Set-PluriBotDisarmed { throw [IO.IOException]::new('disarm failed') } }
                $code = Invoke-PluriBotExecute -Path $PackagePath

                return [pscustomobject]@{ Code = $code; Held = $observed.Held; Left = $script:PluriBotGuardHolds.Count; Armed = (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath))).State.Armed }
            }
            finally { $script:PluriBotStartupMissionId = $savedMissionId }
        }
        Assert-PluriBotTrue $result.Held "Execute did not hold the guard during the session for $name."
        Assert-PluriBotEqual $result.Code $variant[3] "Execute returned the wrong code for $name."
        Assert-PluriBotEqual $result.Left 0 "Execute left the guard held after $name."
        if ($name -ceq 'a run followed by the post-run disarm') { Assert-PluriBotTrue (-not $result.Armed) 'The post-run disarm did not run under the session''s own hold.' }
    }
}

Invoke-PluriBotCase 'guard menu and Configure questions and absorb are refused before anything is asked' {
    $root = Join-Path $script:ScratchRoot 'guard-menu'
    $bytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines)
    Invoke-PluriBotPackageInteraction -Name 'guard-menu' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $holder = Start-PluriBotGuardHolder -Package $PackagePath -LocalAppData (Join-Path $root 'localappdata')
        try {
            $text = Get-PluriBotHolderText $holder
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('a', 'Enter', 'Escape')
            $null = Invoke-PluriBotMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($output.Contains($text) -and -not $output.Contains('Arm it?')) "Arm was not refused before its question: $output"
            foreach ($keys in @(@('r'), @('u'), @('t'))) {
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole (@('c', 'Enter') + $keys + @('Enter', 'b', 'Enter', 'Escape'))
                $null = Invoke-PluriBotMenu -Path $PackagePath
                $output = $script:PluriBotConsole.Output -join "`n"
                Assert-PluriBotTrue ($output.Contains('Not changed: ' + $text) -and -not $output.Contains('Approval mode (manual refuses on Codex):') -and -not $output.Contains('Rerun:')) "Configure item $keys was not refused before its question: $output"
            }
            $dropped = Join-Path (Split-Path -Parent $Game) 'dropped'
            New-Item -ItemType Directory -Force $dropped | Out-Null
            $file = Join-Path $dropped 'INSTRUCTIONS.cleanup-boundary.md'
            [IO.File]::WriteAllText($file, "## Edited`r`n")
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Enter')
            $code = Invoke-PluriBotAbsorb -Path $PackagePath -Files @($file)
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($code -eq 8 -and $output.Contains('Absorb refused: ' + $text) -and -not $output.Contains('Absorb these files')) "A dropped file was not refused before its question: $output"
            Assert-PluriBotTrue (Test-Path -LiteralPath $file) 'A refused drop removed the dropped file.'
            # Disarm and the box choices ask nothing, so the package write refuses them directly.
            Assert-PluriBotThrows { $null = Set-PluriBotDisarmed -Path $PackagePath } ([InvalidOperationException]) 'A package write ran while another process held the folder.' 'another DLSS5-Bot session is running for this folder (process '
        }
        finally { Stop-PluriBotGuardHolder $holder }
    }
}

Invoke-PluriBotCase 'guard skips a startup update while the folder is held and applies it once free' {
    $root = Join-Path $script:ScratchRoot 'guard-startup-update'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
    [IO.File]::WriteAllBytes($packagePath, $script:CandidateBytes)
    $localAppData = Join-Path $root 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force $store | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $script:CandidateBytes)
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $stage = Write-PluriBotStageFixture -MachineDirectory $store -Bytes (New-PluriBotLaterVersionBytes)
    $reconcile = {
        $priorOut = [Console]::Out
        $output = [IO.StringWriter]::new()
        try {
            [Console]::SetOut($output)
            # Startup reads the running engine's hash, which only a launch sets; the copy runs the candidate's engine.
            $priorEngine = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $result = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { Invoke-PluriBotStartupReconciliation -Path $packagePath -Executing (Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath) }
        }
        finally { [Console]::SetOut($priorOut); $script:PluriBotExecutingEngineSha256 = $priorEngine }

        return [pscustomobject]@{ Result = $result; Output = $output.ToString() }
    }
    $holder = Start-PluriBotGuardHolder -Package $packagePath -LocalAppData $localAppData
    try {
        $text = Get-PluriBotHolderText $holder
        $skipped = & $reconcile
        Assert-PluriBotTrue ($skipped.Output.Contains('The update was not applied: ' + $text) -and $skipped.Output.Contains('The update is applied at a later launch, once that has ended.') -and -not $skipped.Result.Reexecute) "The update was not skipped while the folder was held: $($skipped.Output)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($packagePath)) -Right $script:CandidateBytes) 'The held game copy was changed.'
    }
    finally { Stop-PluriBotGuardHolder $holder }
    # A guard that cannot be taken skips the update the same way.
    $token = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { Get-PluriBotGuardToken $packagePath }
    $squatter = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::ManualReset, 'Local\Pluri-Bot-GUARD-' + $token)
    try {
        $failed = & $reconcile
        Assert-PluriBotTrue ($failed.Output.Contains('The update was not applied: the single-instance guard could not be taken: ') -and -not $failed.Result.Reexecute) "A guard failure did not skip the update: $($failed.Output)"
    }
    finally { $squatter.Dispose() }
    $applied = & $reconcile
    Assert-PluriBotTrue $applied.Result.Reexecute "The update was not applied once the folder was free: $($applied.Output)"
    # The update line names the copy's own verified release and the staged release it takes, each as its pair.
    $expectedLine = 'DLSS5-Bot update: v' + (Get-PluriBotPairKey $script:CandidateIdentity) + ' to v' + (Get-PluriBotPairKey $stage) + ', SHA-256 '
    Assert-PluriBotTrue $applied.Output.Contains($expectedLine) "The update line does not name the releases as pairs ($expectedLine): $($applied.Output)"
    Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath))).Version $script:LaterVersion 'The game copy was not updated.'
    Assert-PluriBotEqual $script:PluriBotGuardHolds.Count 0 'The startup update left the guard held.'
}

Invoke-PluriBotCase 'guard adoption refuses another holder and runs under its ancestor session''s hold' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'guard-adoption'
    $null = Get-PluriBotLaunchStatus $fixture
    # Adoption takes a local engine at the copy's own release, so the candidate is a local build of a changed engine.
    $later = New-PluriBotLocalEngineBytes ([IO.File]::ReadAllBytes($fixture.Updater))
    $laterIdentity = Get-PluriBotBootstrapIdentity -Bytes $later
    $candidateDirectory = Join-Path $fixture.MachineDirectory 'local-builds'
    New-Item -ItemType Directory -Force $candidateDirectory | Out-Null
    $candidate = Join-Path $candidateDirectory 'DLSS5-Bot.candidate.cmd'
    [IO.File]::WriteAllBytes($candidate, $later)
    $arguments = '/d /c ""' + $candidate + '" --internal-adopt-bootstrap "' + $fixture.Updater + '" ' + $laterIdentity.Sha256 + '"'
    $adopt = {
        $info = [Diagnostics.ProcessStartInfo]::new('cmd.exe', $arguments)
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.WorkingDirectory = $fixture.Game
        $info.Environment['LOCALAPPDATA'] = $fixture.LocalAppData
        $process = [Diagnostics.Process]::Start($info)
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) { $process.Kill($true); throw 'Adoption did not exit.' }

        return [pscustomobject]@{ Code = $process.ExitCode; Out = $out.GetAwaiter().GetResult(); Err = $err.GetAwaiter().GetResult() }
    }
    $before = [IO.File]::ReadAllBytes($fixture.Updater)
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData
    try {
        $result = & $adopt
        Assert-PluriBotTrue ($result.Code -eq 6 -and $result.Err.Contains('Refused: ' + (Get-PluriBotHolderText $holder))) "Adoption under another holder was not refused with exit 6: $($result.Code) $($result.Err)"
        Assert-PluriBotTrue (-not $result.Err.Contains('run it again after that session ends')) 'A usable holder record still got the run-again remedy.'
    }
    finally { Stop-PluriBotGuardHolder $holder }
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData -NoRecord
    try {
        $result = & $adopt
        Assert-PluriBotTrue ($result.Code -eq 6 -and $result.Err.Contains('Refused: ' + $script:GuardUnavailable + ' If this adoption was approved inside the session that holds this folder, run it again after that session ends.')) "Adoption under a holder without a record did not refuse with the remedy: $($result.Code) $($result.Err)"
    }
    finally { Stop-PluriBotGuardHolder $holder }
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $before) 'A refused adoption changed the copy.'
    $holder = Start-PluriBotGuardHolder -Package $fixture.Updater -LocalAppData $fixture.LocalAppData -ChildArguments $arguments
    try {
        $child = ConvertFrom-Json ([IO.File]::ReadAllText($holder.Result))
        Assert-PluriBotEqual ([int]$child.code) 0 "Adoption inside the holding session failed: $($child.out) $($child.err)"
        Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))).EngineSha256 $laterIdentity.EngineSha256 'Adoption inside the holding session did not adopt the local engine.'
        $record = Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action { ConvertFrom-PluriBotJsonObject -Bytes ([IO.File]::ReadAllBytes((Get-PluriBotGuardRecordPath (Get-PluriBotGuardToken $fixture.Updater)))) -Limit 4096 }
        Assert-PluriBotEqual $record['pid'].GetInt32() $holder.ProcessId 'Adoption under its ancestor''s hold changed the ancestor''s record.'
    }
    finally { Stop-PluriBotGuardHolder $holder }
}

Invoke-PluriBotCase 'guard menu Execute, Diagnose and the seed items are refused while another process holds the folder' {
    $seed = [Text.UTF8Encoding]::new($false).GetBytes('{"schema_version":1,"claude":{"model":"opus"}}' + "`r`n")
    $bytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'SEED.json' = $seed }) -State (New-PluriBotStateLines -Armed $true)
    $root = Join-Path $script:ScratchRoot 'guard-menu-session'
    Invoke-PluriBotPackageInteraction -Name 'guard-menu-session' -Bytes $bytes -Action {
        param($PackagePath)
        $holder = Start-PluriBotGuardHolder -Package $PackagePath -LocalAppData (Join-Path $root 'localappdata')
        try {
            $text = Get-PluriBotHolderText $holder
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('e', 'Enter')
            $code = Invoke-PluriBotMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($code -eq 8 -and $output.Contains('Execute refused: ' + $text)) "The menu's Execute was not refused naming the holder (exit $code): $output"
            # A machine config field gives the seed bake something to offer, so only the probe can stop it.
            $null = Set-PluriBotMachineField -Field 'claude.model' -Value 'opus'
            foreach ($item in @(@('s', 'Fields to bake into the seed'), @('d', 'Remove the seed from this package?'))) {
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('c', 'Enter', $item[0], 'Enter', 'b', 'Enter', 'Escape')
                $null = Invoke-PluriBotMenu -Path $PackagePath
                $output = $script:PluriBotConsole.Output -join "`n"
                Assert-PluriBotTrue ($output.Contains('Not changed: ' + $text) -and -not $output.Contains($item[1])) "Configure seed item $($item[0]) was not refused before its question: $output"
            }
            $request = Join-Path $root 'remove-seed.json'
            [IO.File]::WriteAllText($request, '{"action":"remove-seed"}')
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $identity = $script:PluriBotExecutingIdentity
            $code = Invoke-PluriBotPackageItem -Path $PackagePath -Request ([pscustomobject]@{ Item = '--internal-configure'; Expect = (ConvertFrom-PluriBotExpectationToken (Get-PluriBotExpectationToken $identity)); Folder = $request })
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($code -eq 8 -and $output.Contains('Refused: ' + $text)) "A headless seed removal was not refused naming the holder (exit $code): $output"
            Assert-PluriBotTrue (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath))).MissionFiles.Contains('SEED.json') 'A refused seed removal removed the seed.'
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('d', 'Enter')
            $code = Invoke-PluriBotMenu -Path $PackagePath
            $output = $script:PluriBotConsole.Output -join "`n"
            Assert-PluriBotTrue ($code -eq 8 -and $output.Contains('Diagnose refused: ' + $text)) "The menu's Diagnose was not refused naming the holder (exit $code): $output"
        }
        finally { Stop-PluriBotGuardHolder $holder }
    }
}
