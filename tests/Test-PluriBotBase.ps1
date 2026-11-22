param(
    [string]$UpdaterPath = (Join-Path $PSScriptRoot '..\build\Pluri-Bot.cmd'),
    # The engine file the base was assembled from; by default the one built beside it.
    [string]$EnginePath = '',
    [string]$MissionPath = (Join-Path $PSScriptRoot '..\missions\hello-world')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The release-suite cases that read the hello-world base, which Pluri-Bot owns: the base carries the engine it was assembled from and
# runs as a plain mission, the single-instance guard holds its folder, and its store view lists the engine file and the removable records
# but no record of its own. The helper functions, the case runner and its filter included, are copied unchanged from the DLSS5-Bot release
# suite, until the engine cases and their harness move here. The launches use isolated stores and a stub host; run this file only through
# tools/Invoke-SuiteOffscreen.ps1.
$UpdaterPath = [IO.Path]::GetFullPath($UpdaterPath)
if ($EnginePath.Length -eq 0) { $EnginePath = Join-Path (Split-Path -Parent $UpdaterPath) 'engine.cmd' }
$EnginePath = [IO.Path]::GetFullPath($EnginePath)
$MissionPath = [IO.Path]::GetFullPath($MissionPath)
$script:Passed = 0
$script:Failures = [System.Collections.Generic.List[string]]::new()
$script:CasesRun = 0
$script:CaseTimes = [System.Collections.Generic.List[object]]::new()
$script:ScratchBase = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'DLSS5-ADDER/test-runs'))
[IO.Directory]::CreateDirectory($script:ScratchBase) | Out-Null
$script:ScratchRoot = Join-Path $script:ScratchBase ('pluri-bot-base-' + [Guid]::NewGuid().ToString('N'))

function Invoke-PluriBotCase {
    param(
        [string]$Name,
        [scriptblock]$Action
    )

    # PLURI_BOT_TEST_CASE_FILTER, a regular expression over case names, and PLURI_BOT_TEST_FILE_FILTER, semicolon-separated test file names, run only the cases both select.
    # In a filtered run, a selected case is named as it starts, for finding a hang.
    $caseFilter = [Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_CASE_FILTER')
    $fileFilter = [Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_FILE_FILTER')
    $file = [IO.Path]::GetFileName($Action.File)
    if (-not [string]::IsNullOrEmpty($caseFilter) -and $Name -notmatch $caseFilter) { return }
    if (-not [string]::IsNullOrEmpty($fileFilter) -and $file -notin $fileFilter.Split(';')) { return }
    if (Test-PluriBotSuiteFiltered) { Write-Host "RUN $Name" }
    $script:CasesRun++
    $outcome = 'PASS'
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        & $Action
        $script:Passed++
        Write-Host "PASS $Name"
    }
    catch {
        $outcome = 'FAIL'
        $script:Failures.Add("FAIL ${Name}: $($_.Exception.Message)")
    }
    $script:CaseTimes.Add([pscustomobject]@{ Milliseconds = $clock.ElapsedMilliseconds; Name = $Name })
    Write-Host "TIME $($clock.ElapsedMilliseconds) $outcome $file $Name"
}

function Test-PluriBotSuiteFiltered {
    return -not ([string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_CASE_FILTER')) -and [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('PLURI_BOT_TEST_FILE_FILTER')))
}

function Assert-PluriBotEqual {
    param(
        [object]$Actual,
        [object]$Expected,
        [string]$Message
    )

    if (-not [object]::Equals($Actual, $Expected)) {
        throw "$Message Expected=[$Expected] Actual=[$Actual]"
    }
}

function Assert-PluriBotTrue {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

function New-PluriBotCandidateLibrary {
    param([string]$Path)

    $resolvedPath = (Resolve-Path $Path).Path
    $text = Get-Content -LiteralPath $resolvedPath -Raw
    $begin = '### === POWERSHELL_PAYLOAD_BEGIN ==='
    $main = '# Load and normalize persistent state'
    $start = $text.IndexOf($begin, [StringComparison]::Ordinal)
    $stop = $text.IndexOf($main, [StringComparison]::Ordinal)
    if ($start -lt 0 -or $stop -le $start) {
        throw 'Candidate library anchors are missing or reversed.'
    }

    $library = $text.Substring($start + $begin.Length, $stop - ($start + $begin.Length))
    $scratch = Join-Path $script:ScratchRoot ('library-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    [IO.File]::WriteAllText($scratch, $library, [Text.UTF8Encoding]::new($false))

    return [pscustomobject]@{ Path = $scratch; SelfPath = $resolvedPath }
}

function New-PluriBotTestStore {
    param([Parameter(Mandatory=$true)][string]$LocalAppData)

    # An isolated store carries the test-store marker at its root, the only kind of store where the marked candidate writes trust.
    $store = Join-Path $LocalAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force $store | Out-Null
    [IO.File]::WriteAllText((Join-Path $store 'test-store.marker'), "isolated test store`r`n", [Text.ASCIIEncoding]::new())

    return $store
}

function Invoke-PluriBotWithLocalAppData {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][scriptblock]$Action
    )

    $null = New-PluriBotTestStore $Path
    $prior = $env:LOCALAPPDATA
    try {
        $env:LOCALAPPDATA = $Path

        return & $Action
    }
    finally {
        $env:LOCALAPPDATA = $prior
    }
}

function New-PluriBotTargetExecutable {
    param([Parameter(Mandatory=$true)][string]$GameDirectory)

    $bin = Join-Path $GameDirectory 'bin'
    New-Item -ItemType Directory -Force $bin | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $bin 'game.exe'), [byte[]](1))
}

function New-PluriBotIsolatedLaunchFixture {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [string]$GameDirectory = '',
        [string[]]$StubBody = @()
    )

    # Agent selection accepts only a claude or codex command name; an explicit Claude model pins the launch arguments independent of the updater default.
    $root = Join-Path $script:ScratchRoot $Name
    $game = if ($GameDirectory.Length -gt 0) { $GameDirectory } else { Join-Path $root 'game' }
    $localAppData = Join-Path $root 'localappdata'
    $stubRoot = Join-Path $root 'agent'
    New-Item -ItemType Directory -Force $game, $localAppData, $stubRoot | Out-Null
    $null = New-PluriBotTestStore $localAppData
    # The DLSS mission's target asks for a game executable within two folder levels; one in a subfolder leaves the top-level fingerprint unchanged.
    if ($GameDirectory.Length -eq 0) { New-PluriBotTargetExecutable $game }
    $updater = Join-Path $game 'Pluri-Bot.cmd'
    Copy-Item -LiteralPath $UpdaterPath -Destination $updater
    $stub = Join-Path $stubRoot 'claude.cmd'
    $body = @('@echo off') + $StubBody + @('exit /b %ERRORLEVEL%')
    [IO.File]::WriteAllText($stub, ($body -join "`r`n") + "`r`n", [Text.ASCIIEncoding]::new())

    return [pscustomobject]@{
        Root = $root
        Game = $game
        Updater = $updater
        GameNotesPath = Join-Path $game 'DLSS5-Bot.md'
        LocalAppData = $localAppData
        MachineDirectory = Join-Path $localAppData 'Pluri-Bot'
        StubRoot = $stubRoot
        Stub = $stub
    }
}

function Invoke-PluriBotProcessWithInput {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Arguments,
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$InputLines,
        [string]$WorkingDirectory = '',
        [hashtable]$Environment = @{}
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FilePath
    if ($WorkingDirectory.Length -gt 0) { $startInfo.WorkingDirectory = $WorkingDirectory }
    # A null value removes the variable from the child's environment, as an unset variable rather than an empty one.
    foreach ($key in $Environment.Keys) {
        if ($null -eq $Environment[$key]) { [void]$startInfo.Environment.Remove($key) }
        else { $startInfo.Environment[$key] = [string]$Environment[$key] }
    }
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in $Arguments) {
        $startInfo.ArgumentList.Add($argument)
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) {
            throw "Process did not start: $FilePath"
        }
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        foreach ($line in $InputLines) {
            $process.StandardInput.WriteLine($line)
        }
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(300000)) {
            $process.Kill($true)
            throw [TimeoutException]::new("Process did not exit within five minutes: $FilePath $($Arguments -join ' ')")
        }
        # A grandchild such as the update worker inherits the output pipes and can hold them open after the process exits.
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdoutTask, $stderrTask), 60000)) {
            throw [TimeoutException]::new("Process output stayed open for a minute after exit: $FilePath $($Arguments -join ' ')")
        }

        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            StandardOutput = $stdoutTask.GetAwaiter().GetResult()
            StandardError = $stderrTask.GetAwaiter().GetResult()
        }
    }
    finally {
        $process.Dispose()
    }
}

function New-PluriBotTrustFixture {
    param([hashtable]$Whole = @{}, [hashtable]$Engine = @{}, [hashtable]$History = $null, $Notes = $null)

    # Engine-file trust records. A release record's key is a pair, or an engine version that stands for that version with the candidate's
    # mission version. Without -History, each engine record joins the DLSS mission's history, as a verified DLSS copy's admission adds it.
    if ($null -eq $Notes) {
        $Notes = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        $Notes['schema_version'] = '1'
    }
    foreach ($key in $Whole.Keys) {
        $pair = if ([string]$key -match '-') { [string]$key } else { [string]$key + '-' + [string]$script:CandidateIdentity.MissionVersion }
        $Notes["release_trust.$pair"] = $Whole[$key]
    }
    foreach ($version in $Engine.Keys) { $Notes["engine_trust.$version"] = $Engine[$version] }
    if ($null -eq $History) { $History = $(if ($Engine.Count -gt 0) { @{ 'dlss5' = @($Engine.Keys) } } else { @{} }) }
    foreach ($mission in $History.Keys) {
        $versions = @($History[$mission])
        if ($Notes.Contains("mission_engines.$mission")) { $versions += @(([string]$Notes["mission_engines.$mission"]).Split(',')) }
        $Notes["mission_engines.$mission"] = [string]::Join(',', @($versions | ForEach-Object { [int]$_ } | Sort-Object -Unique))
    }

    return [pscustomobject]@{ Notes = $Notes; Trust = Get-PluriBotTrustMap $Notes }
}

function Write-PluriBotMachineTrustFixture {
    param([Parameter(Mandatory=$true)][string]$MachineDirectory, [hashtable]$Whole = @{}, [hashtable]$Engine = @{}, [hashtable]$History = $null)

    # Adds the records to the store's engine file, keeping what it already holds, in a store that carries the test-store marker.
    New-Item -ItemType Directory -Force (Join-Path $MachineDirectory 'engine') | Out-Null
    [IO.File]::WriteAllText((Join-Path $MachineDirectory 'test-store.marker'), "isolated test store`r`n", [Text.ASCIIEncoding]::new())
    $path = Join-Path $MachineDirectory 'engine\ENGINE.md'
    $existing = if (Test-Path -LiteralPath $path) { Read-PluriBotNotesFile -Path $path -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker } else { $null }
    $fixture = New-PluriBotTrustFixture -Whole $Whole -Engine $Engine -History $History -Notes $existing
    $text = ConvertTo-PluriBotNotesDocument -Notes $fixture.Notes -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker -KnownOrder $EngineFileOrder
    [IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($false))
}

function New-PluriBotSubstitutedConsole {
    param([object[]]$Keys)

    # Each entry is a key name or a single character, optionally with the milliseconds that pass before it arrives.
    $queue = [Collections.Generic.List[object]]::new()
    foreach ($entry in $Keys) {
        if ($entry -is [hashtable]) { $queue.Add([pscustomobject]@{ Key = $entry.Key; Char = [char]$entry.Char; Delay = $entry.Delay }); continue }
        $text = [string]$entry
        if ($text.Length -eq 1) { $queue.Add([pscustomobject]@{ Key = [string][char]::ToUpperInvariant($text[0]); Char = $text[0]; Delay = 1000 }) }
        else { $queue.Add([pscustomobject]@{ Key = $text; Char = [char]0; Delay = 1000 }) }
    }

    return [pscustomobject]@{ Queue = $queue; Output = [Collections.Generic.List[string]]::new() }
}

# Runs an in-process package interaction against a game-local copy under an isolated store, with the given keys on a substituted console.
function Invoke-PluriBotPackageInteraction {
    param([Parameter(Mandatory=$true)][string]$Name, [Parameter(Mandatory=$true)][byte[]]$Bytes, [Parameter(Mandatory=$true)][scriptblock]$Action, $Diagnosis = $null)

    $root = Join-Path $script:ScratchRoot $Name
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'Pluri-Bot.cmd'
    [IO.File]::WriteAllBytes($packagePath, $Bytes)
    $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Console = $script:PluriBotConsole; Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    # Invoke-PluriBotWithLocalAppData has its own Action parameter, which would shadow this one inside the block below.
    $interaction = $Action
    try {
        return Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
            New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes $Bytes -Strict
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $Diagnosis }

            return & $interaction $packagePath $game
        }
    }
    finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotStartup = $saved.Startup; $script:PluriBotConsole = $saved.Console; $script:PluriBotExecutingEngineSha256 = $saved.Engine }
}

function Start-PluriBotGuardHolder {
    param(
        [Parameter(Mandatory=$true)][string]$Package,
        [Parameter(Mandatory=$true)][string]$LocalAppData,
        [string]$Operation = 'execute',
        [string]$HostKind = 'claude',
        [switch]$NoRecord,
        [string]$ChildArguments = ''
    )

    # Holds the package folder's guard from a separate process until Stop-PluriBotGuardHolder, as a running session would.
    $id = [Guid]::NewGuid().ToString('N').Substring(0, 12)
    $base = Join-Path (Split-Path -Parent $Package) ('..\holder-' + $id)
    $holder = [pscustomobject]@{ Ready = [IO.Path]::GetFullPath($base + '.ready'); Release = [IO.Path]::GetFullPath($base + '.release'); Result = [IO.Path]::GetFullPath($base + '.json'); Process = $null; ProcessId = 0 }
    $info = [Diagnostics.ProcessStartInfo]::new('pwsh')
    foreach ($argument in @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'Hold-PluriBotGuard.ps1'), '-Library', $script:Library.Path, '-SelfPath', $script:Library.SelfPath, '-Package', $Package, '-LocalAppData', $LocalAppData, '-ReadyPath', $holder.Ready, '-ReleasePath', $holder.Release, '-Operation', $Operation)) { $info.ArgumentList.Add($argument) }
    if ($HostKind.Length -gt 0) { $info.ArgumentList.Add('-HostKind'); $info.ArgumentList.Add($HostKind) }
    if ($NoRecord) { $info.ArgumentList.Add('-NoRecord') }
    if ($ChildArguments.Length -gt 0) { foreach ($argument in @('-ChildArguments', $ChildArguments, '-ChildResultPath', $holder.Result)) { $info.ArgumentList.Add($argument) } }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $holder.Process = [Diagnostics.Process]::Start($info)
    $holder.ProcessId = $holder.Process.Id
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-Path -LiteralPath $holder.Ready)) {
        if ($holder.Process.HasExited) { throw "The guard holder exited with code $($holder.Process.ExitCode) before it was ready." }
        if ($timer.Elapsed.TotalSeconds -gt 120) { $holder.Process.Kill($true); throw 'The guard holder did not become ready within two minutes.' }
        Start-Sleep -Milliseconds 50
    }

    return $holder
}

function Stop-PluriBotGuardHolder {
    param([Parameter(Mandatory=$true)]$Holder, [switch]$Kill)

    if ($Kill) { $Holder.Process.Kill($true) }
    else { [IO.File]::WriteAllText($Holder.Release, 'release') }
    if (-not $Holder.Process.WaitForExit(60000)) { $Holder.Process.Kill($true); throw 'The guard holder did not exit.' }
    $Holder.Process.Dispose()
}

function Get-PluriBotHolderText {
    param([Parameter(Mandatory=$true)]$Holder, [string]$Label = 'session', [string]$HostKind = 'claude')

    # The refusal names the holder's process and, for a session whose agent was selected, its host.
    $start = [Diagnostics.Process]::GetProcessById($Holder.ProcessId).StartTime.ToUniversalTime()
    $local = [datetime]::new($start.Ticks - ($start.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    $hostPart = if ($HostKind.Length -gt 0) { ', host ' + $HostKind } else { '' }

    return "another Pluri-Bot $Label is running for this folder (process $($Holder.ProcessId), started $local$hostPart)."
}

function Get-PluriBotTestLocationFolderName {
    param([Parameter(Mandatory=$true)][string]$Path)

    # The record folder name the design gives a location path: every run of characters outside [A-Za-z0-9] as one hyphen, at most 80
    # characters, then a hyphen and the first 16 hex characters of the SHA-256 of the upper-cased path.
    $hash = (Get-Sha256Text -Text $Path.ToUpperInvariant()).Substring(0, 16)
    $encoded = [regex]::Replace($Path, '[^A-Za-z0-9]+', '-')
    if ($encoded.Length -gt 80) { $encoded = $encoded.Substring(0, 80) }

    return $encoded + '-' + $hash
}

function Write-PluriBotTestLocationRecord {
    param([Parameter(Mandatory=$true)][string]$LocationPath, [hashtable]$Fields = @{}, [string]$FolderName = '')

    # Writes a record straight into the current store, as an earlier session at that location would have, and returns its folder.
    if ($FolderName.Length -eq 0) { $FolderName = Get-PluriBotTestLocationFolderName $LocationPath }
    $folder = Join-Path (Get-PluriBotLocationsDirectory) $FolderName
    New-Item -ItemType Directory -Force $folder | Out-Null
    $notes = New-PluriBotLocationNotes
    $notes['location_path'] = $LocationPath
    foreach ($key in $Fields.Keys) { $notes[$key] = [string]$Fields[$key] }
    Write-PluriBotLocationNotes -Path (Join-Path $folder 'LOCATION.md') -Notes $notes

    return $folder
}

function Set-PluriBotFixtureArmed {
    param([Parameter(Mandatory=$true)]$Fixture)

    # Writes an armed state into the fixture copy, as Arm would, and returns its identity.
    $bytes = [IO.File]::ReadAllBytes($Fixture.Updater)
    $identity = Get-PluriBotBootstrapIdentity -Bytes $bytes
    if (-not $identity.State.Armed) {
        $state = [pscustomobject]@{ Empty = $false; Armed = $true; MissionEdited = $identity.State.MissionEdited; ReplacedMissionHash = $identity.State.ReplacedMissionHash; Update = $null }
        $bytes = Set-PluriBotPackageSections -Bytes $bytes -Bodies ([ordered]@{ STATE = (ConvertTo-PluriBotStateBody $state) })
        [IO.File]::WriteAllBytes($Fixture.Updater, $bytes)
        $identity = Get-PluriBotBootstrapIdentity -Bytes $bytes
    }

    return $identity
}

function Invoke-PluriBotIsolatedLaunch {
    param(
        [Parameter(Mandatory=$true)]$Fixture,
        [hashtable]$Environment = @{},
        [AllowEmptyCollection()][string[]]$Arguments,
        [string]$WorkingDirectory = ''
    )

    if ($WorkingDirectory.Length -eq 0) { $WorkingDirectory = $Fixture.Game }
    # A package opens a menu on a plain launch, so without explicit arguments the fixture copy is armed and Execute runs headless,
    # which is what a no-argument launch did before packages. Updaters without packages keep the no-argument launch.
    if (-not $PSBoundParameters.ContainsKey('Arguments')) {
        $identity = Set-PluriBotFixtureArmed $Fixture
        # An if-expression yielding @() collapses to $null, which a [string[]] variable turns into one empty argument.
        $Arguments = [string[]]@()
        if ($null -ne $identity) { $Arguments = [string[]]@('--internal-execute', (Get-PluriBotExpectationToken $identity)) }
    }

    # The dead proxy makes the background update check fail fast offline instead of querying or staging the published release.
    $variables = @{
        PLURI_BOT_AGENT_HOST = $Fixture.Stub
        DLSS5_AGENT = $Fixture.Stub
        PLURI_BOT_CLAUDE_MODEL = 'opus'
        LOCALAPPDATA = $Fixture.LocalAppData
        HTTPS_PROXY = 'http://127.0.0.1:9'
        HTTP_PROXY = 'http://127.0.0.1:9'
        NO_PROXY = ''
    }
    foreach ($key in $Environment.Keys) { $variables[$key] = $Environment[$key] }

    return Invoke-PluriBotProcessWithInput -FilePath 'cmd.exe' -Arguments (@('/d', '/c', $Fixture.Updater) + $Arguments) -InputLines @() -WorkingDirectory $WorkingDirectory -Environment $variables
}

function Get-PluriBotLaunchStatus {
    param([Parameter(Mandatory=$true)]$Fixture, [hashtable]$Environment = @{})

    $process = Invoke-PluriBotIsolatedLaunch -Fixture $Fixture -Arguments @('--internal-status') -Environment $Environment
    Assert-PluriBotEqual $process.ExitCode 0 "Status launch failed: $($process.StandardError) $($process.StandardOutput)"
    $line = @($process.StandardOutput.Split([char[]]@([char]13, [char]10), [StringSplitOptions]::RemoveEmptyEntries) | Where-Object { $_.StartsWith('{', [StringComparison]::Ordinal) })[-1]

    return $line | ConvertFrom-Json
}
New-Item -ItemType Directory -Force $script:ScratchRoot | Out-Null
$script:Library = $null

try {
    $script:Library = New-PluriBotCandidateLibrary -Path $UpdaterPath
    . $script:Library.Path -SelfPath $script:Library.SelfPath
    # Normal launcher mode initializes this before any agent launch; strict mode rejects reading it unset.
    $script:PluriBotChannel = $null
    $script:CandidateBytes = [IO.File]::ReadAllBytes($UpdaterPath)
    $script:CandidateIdentity = Get-PluriBotBootstrapIdentity -Bytes $script:CandidateBytes -Strict
    $script:CandidateVersion = $script:CandidateIdentity.Version
    $script:EngineSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($EnginePath)))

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

    Invoke-PluriBotCase 'build release refuses a release candidate its tree does not hold, before writing anything' {
        # A throwaway repository holding the build script and an engine folder; every refusal comes before the engine is joined.
        $tree = Join-Path $script:ScratchRoot 'release-candidate-tree'
        $null = New-Item -ItemType Directory -Force (Join-Path $tree 'tools'), (Join-Path $tree 'engine')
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

            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = $text }
        }
        $cases = [ordered]@{
            'a candidate that names no commit' = @({ }, 'no-such-commit', 'does not name a commit')
            'a candidate other than HEAD' = @({ }, $first, 'the sources are clean.')
            'a changed engine file' = @({ [IO.File]::WriteAllText((Join-Path $tree 'engine\source.txt'), "changed`r`n") }, 'HEAD', 'the sources are dirty')
            'an ignored file in the engine folder' = @({ & $git @('checkout', '--quiet', '--', 'engine'); [IO.File]::WriteAllText((Join-Path $tree 'engine\scratch.ignored'), "x`r`n") }, 'HEAD', 'the sources are dirty')
        }
        foreach ($name in $cases.Keys) {
            $null = & $cases[$name][0]
            $result = & $build $cases[$name][1]
            Assert-PluriBotTrue ($result.ExitCode -ne 0 -and $result.Text.Contains($cases[$name][2])) "The build did not refuse $name for its reason: $($result.Text)"
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath $output)) "The build refused $name but wrote its output folder."
        }
    }
}
finally {
    if ($null -ne $script:Library -and (Test-Path -LiteralPath $script:Library.Path)) { Remove-Item -LiteralPath $script:Library.Path -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $script:ScratchRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# A run that selected nothing has checked nothing, so it must not read as a pass.
if ($script:CasesRun -eq 0) {
    Write-Host 'NO CASES RAN: the run selected nothing.'
    exit 1
}

if ($script:Failures.Count -gt 0) {
    foreach ($failure in $script:Failures) { Write-Host $failure }
    Write-Host "$($script:Failures.Count) FAILED, $script:Passed PASSED"
    exit 1
}

Write-Host "ALL TESTS PASSED ($script:Passed)"
exit 0
