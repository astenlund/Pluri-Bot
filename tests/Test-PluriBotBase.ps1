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
# but no record of its own; and the base beside DLSS packages built from a fixture mission that declares dlss5, in one store. Most helper
# functions, the case runner and its filter included, are copies of DLSS5-Bot's release-suite helpers, which this file keeps until the
# engine cases and their harness move here. The copies make the DLSS names neutral, name the hello-world base's file name and display name
# where DLSS5-Bot's helpers name the DLSS package, and leave the launch fixture without a release record for its copy. They also predate
# later changes to DLSS5-Bot's helpers: the trust fixtures take no local engine and the armed state carries no own release. The helpers
# that approve a fixture engine, build the fixture's packages and record a release (Approve-PluriBotFixtureEngine through
# Write-PluriBotRecordedRelease) are this file's own, and so are the helpers that run the release tools against a stub gh
# (New-PluriBotReleaseToolsFixture through New-PluriBotReleaseListingAnswer), which follow DLSS5-Bot's. The launches use isolated stores and a stub host; run this file only through
# tools/Invoke-SuiteOffscreen.ps1.
$UpdaterPath = [IO.Path]::GetFullPath($UpdaterPath)
if ($EnginePath.Length -eq 0) { $EnginePath = Join-Path (Split-Path -Parent $UpdaterPath) 'engine.cmd' }
$EnginePath = [IO.Path]::GetFullPath($EnginePath)
$MissionPath = [IO.Path]::GetFullPath($MissionPath)
$script:Passed = 0
$script:Failures = [System.Collections.Generic.List[string]]::new()
$script:CasesRun = 0
$script:CaseTimes = [System.Collections.Generic.List[object]]::new()
$script:ScratchBase = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'Pluri-Bot/test-runs'))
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

function ConvertTo-PluriBotUnmarkedBytes {
    param([Parameter(Mandatory=$true)][byte[]]$Bytes)

    # The package without its build mark, as a release build carries none.
    $newline = [string][char]13 + [char]10
    $lines = [Text.Encoding]::UTF8.GetString($Bytes).Split($newline, [StringSplitOptions]::None)
    $kept = @($lines | Where-Object { -not $_.StartsWith('rem PLURI_BOT_' + 'BUILD=', [StringComparison]::Ordinal) })

    return ,([Text.UTF8Encoding]::new($false).GetBytes([string]::Join($newline, $kept)))
}

function New-PluriBotHelloPackageBytes {
    param([Parameter(Mandatory=$true)][int]$EngineVersion)

    $text = [Text.Encoding]::UTF8.GetString($script:CandidateBytes)
    $wrapper = 'rem PLURI_BOT_' + 'ENGINE_VERSION='
    $payload = '$script:PluriBotEngineVersion = '
    $text = $text.Replace($wrapper + $script:CandidateVersion + [char]13, $wrapper + $EngineVersion + [char]13)
    $text = $text.Replace($payload + $script:CandidateVersion + [char]13, $payload + $EngineVersion + [char]13)

    return ,([Text.UTF8Encoding]::new($false).GetBytes($text))
}

function New-PluriBotDlssPackageBytes {
    param([int]$MissionVersion = 1, [switch]$Unmarked, [string]$MissionNote)

    # The base's engine carrying the fixture mission that declares dlss5, at the given mission version. A mission note appends a line to
    # MISSION.md, which gives a package other published bytes at the same pair whether or not the base carries a build mark.
    $mission = [IO.File]::ReadAllBytes((Join-Path $script:DlssFixturePath 'MISSION.md'))
    if ($MissionNote) { $mission = [byte[]]($mission + [Text.Encoding]::ASCII.GetBytes($MissionNote + [char]13 + [char]10)) }
    $files = [ordered]@{ 'MISSION.md' = $mission }
    $project = [IO.File]::ReadAllText((Join-Path $script:DlssFixturePath 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
    $project['mission_version'] = $MissionVersion
    $files['PROJECT.json'] = [Text.Encoding]::ASCII.GetBytes(($project | ConvertTo-Json -Compress -Depth 8) + [char]13 + [char]10)
    $bytes = Set-PluriBotPackageSections -Bytes $script:CandidateBytes -Bodies ([ordered]@{ MISSION = (ConvertTo-PluriBotMissionBody $files) })
    if ($Unmarked) { $bytes = ConvertTo-PluriBotUnmarkedBytes $bytes }

    return ,$bytes
}

function Write-PluriBotRecordedRelease {
    param([Parameter(Mandatory=$true)][string]$Folder, [Parameter(Mandatory=$true)][byte[]]$Package)

    # The DLSS5-Bot repository's latest release as recorded responses, which only a store holding the test-store marker reads: its
    # metadata and its two assets behind GitHub's asset redirect.
    New-Item -ItemType Directory -Force $Folder | Out-Null
    $identity = Get-PluriBotBootstrapIdentity -Bytes $Package
    $hash = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($Package))
    $sum = [Text.Encoding]::ASCII.GetBytes($hash + '  DLSS5-Bot.cmd' + "`n")
    [IO.File]::WriteAllBytes((Join-Path $Folder 'package.bin'), $Package)
    [IO.File]::WriteAllBytes((Join-Path $Folder 'sum.bin'), $sum)
    $assets = @([ordered]@{ id = 11; name = 'DLSS5-Bot.cmd'; size = $Package.Length; state = 'uploaded'; digest = ('sha256:' + $hash) }, [ordered]@{ id = 12; name = 'DLSS5-Bot.cmd.sha256'; size = $sum.Length; state = 'uploaded'; digest = $null })
    $latest = [ordered]@{ tag_name = ('v' + (Get-PluriBotPairKey $identity)); draft = $false; prerelease = $false; assets = $assets }
    [IO.File]::WriteAllText((Join-Path $Folder 'latest.json'), ($latest | ConvertTo-Json -Depth 5 -Compress), [Text.UTF8Encoding]::new($false))
    $api = 'https://api.github.com/repos/astenlund/DLSS5-Bot'
    $assetHost = 'https://release-assets.githubusercontent.com/github-production-release-asset/1/'
    $responses = [ordered]@{}
    $responses[$api + '/releases/latest'] = @{ status = 200; body = 'latest.json' }
    $responses[$api + '/releases/assets/11'] = @{ status = 302; location = ($assetHost + 'package') }
    $responses[$api + '/releases/assets/12'] = @{ status = 302; location = ($assetHost + 'sum') }
    $responses[$assetHost + 'package'] = @{ status = 200; body = 'package.bin' }
    $responses[$assetHost + 'sum'] = @{ status = 200; body = 'sum.bin' }
    [IO.File]::WriteAllText((Join-Path $Folder 'index.json'), ($responses | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}

function New-PluriBotReleaseToolsFixture {
    param([Parameter(Mandatory=$true)][string]$Name)

    # A copy of the release tools in a folder laid out as this repository, with an engine file, a base and their checksum files in build\,
    # and tests\Stub-PluriBotGh.ps1 as gh first on the child's PATH, so a case runs a tool as the release workflow does without reaching
    # GitHub through Invoke-PluriBotReleaseTool.
    $root = Join-Path $script:ScratchRoot $Name
    $stub = Join-Path $root 'stub'
    $build = Join-Path $root 'build'
    $null = New-Item -ItemType Directory -Force $build, $stub
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\tools') -Destination $root -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Stub-PluriBotGh.ps1') -Destination (Join-Path $stub 'gh.ps1')
    foreach ($file in @('engine.cmd', 'Pluri-Bot.cmd')) {
        $bytes = [Text.Encoding]::ASCII.GetBytes("fixture $file`r`n")
        $hash = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($bytes))
        [IO.File]::WriteAllBytes((Join-Path $build $file), $bytes)
        [IO.File]::WriteAllText((Join-Path $build ($file + '.sha256')), $hash + '  ' + $file + "`r`n", [Text.ASCIIEncoding]::new())
    }

    return [pscustomobject]@{ Root = $root; Stub = $stub; Build = $build }
}

function New-PluriBotReleaseRecordText {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][string]$Tag, [hashtable]$Change = @{})

    # The release record of $Tag that the author commits before tagging, as records/releases/README.md describes it, naming the hashes of
    # the fixture's engine file and base, with each field of $Change put in place of its value.
    $hash = { param($Name) [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes((Join-Path $Fixture.Build $Name)))) }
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

function Invoke-PluriBotReleaseTool {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][string]$Tool, [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$Arguments, [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Rules)

    # Runs the fixture's copy of a tool against a plan of the stub's answers and returns its exit code, its output with the lines of the
    # error view joined back without its color codes and gutter, and the gh calls it made, each as its arguments joined with single spaces.
    # The error view is colored when the tool runs under the off-screen runner, and a color code before the gutter would keep it.
    $plan = Join-Path $Fixture.Root ('plan-' + [Guid]::NewGuid().ToString('N') + '.json')
    $log = $plan + '.log'
    [IO.File]::WriteAllText($plan, (ConvertTo-Json -InputObject ([ordered]@{ log = $log; rules = @($Rules) }) -Depth 6), [Text.UTF8Encoding]::new($false))
    $environment = @{ PATH = ($Fixture.Stub + ';' + $env:PATH); PLURI_BOT_TEST_GH_PLAN = $plan }
    $process = Invoke-PluriBotProcessWithInput -FilePath 'pwsh' -Arguments (@('-NoProfile', '-File', (Join-Path $Fixture.Root ('tools\' + $Tool))) + $Arguments) -InputLines @() -WorkingDirectory $Fixture.Root -Environment $environment
    $calls = if (Test-Path -LiteralPath $log) { @([IO.File]::ReadAllLines($log) | ForEach-Object { @($_ | ConvertFrom-Json) -join ' ' }) } else { @() }
    $plain = ($process.StandardError + $process.StandardOutput) -replace ('[' + [char]27 + '][[][0-9;]*m'), ''
    $text = ($plain -split "`n" | ForEach-Object { $_.Trim().TrimStart('|').Trim() }) -join ' '

    return [pscustomobject]@{ ExitCode = $process.ExitCode; Text = $text; Calls = $calls }
}

function New-PluriBotReleaseListingAnswer {
    param([Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Releases)

    # The stub's answer to `gh api --paginate --slurp` over the release listing: one page holding the releases, each {tag, draft, assets}.
    # With an array as its input object, -AsArray wraps the page in the outer array of pages.
    $page = @($Releases | ForEach-Object { [ordered]@{ tag_name = $_.tag; draft = $_.draft; assets = @($_.assets | ForEach-Object { [ordered]@{ name = $_ } }) } })

    return ConvertTo-Json -InputObject $page -Depth 5 -Compress -AsArray
}

New-Item -ItemType Directory -Force $script:ScratchRoot | Out-Null
$script:Library = $null
$script:DlssFixturePath = Join-Path $PSScriptRoot 'fixtures\dlss5-mission'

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

    Invoke-PluriBotCase 'package a hello-world base and a DLSS package sharing a pair launch in either order on a fresh store' {
        $dlss = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion $script:CandidateIdentity.MissionVersion -Unmarked) -Strict
        Assert-PluriBotTrue ($dlss.Version -eq $script:CandidateIdentity.Version -and $dlss.MissionVersion -eq $script:CandidateIdentity.MissionVersion) 'The DLSS package does not share the base''s pair.'
        foreach ($order in @('hello-first', 'dlss-first')) {
            $hello = New-PluriBotIsolatedLaunchFixture -Name ('shared-pair-' + $order + '-hello')
            $game = New-PluriBotIsolatedLaunchFixture -Name ('shared-pair-' + $order + '-dlss')
            $game.Updater = Join-Path $game.Game 'DLSS5-Bot.cmd'
            [IO.File]::WriteAllBytes($game.Updater, $dlss.Bytes)
            $game.LocalAppData = $hello.LocalAppData
            $game.MachineDirectory = $hello.MachineDirectory
            $copies = if ($order -ceq 'hello-first') { @($hello, $game) } else { @($game, $hello) }

            $unanswered = Invoke-PluriBotIsolatedLaunch -Fixture $copies[0] -Arguments @('--internal-status')
            Assert-PluriBotTrue ($unanswered.ExitCode -eq 4 -and $unanswered.StandardError.Contains('Trusting this package''s engine was declined')) "The first launch did not reach the engine trust question ($order): $($unanswered.StandardError)"
            Approve-PluriBotFixtureEngine $copies[0]
            $expected = if ($order -ceq 'hello-first') { @('hello-world', 'dlss5') } else { @('dlss5', 'hello-world') }
            for ($index = 0; $index -lt $copies.Count; $index++) {
                Assert-PluriBotEqual (Get-PluriBotLaunchStatus $copies[$index]).mission_id $expected[$index] "The launch did not keep its mission ($order)."
                Invoke-PluriBotWithLocalAppData -Path $hello.LocalAppData -Action {
                    $trust = (Read-PluriBotTrustState).Trust
                    Assert-PluriBotTrue ($trust.Releases.Count -eq 0 -and $trust.EngineEntries[[int]$script:CandidateVersion] -ceq $script:CandidateIdentity.EngineSha256) "The launch recorded a release or lost the shared engine record ($order)."
                }
            }
        }
    }

    Invoke-PluriBotCase 'package a hello-world launch beside a newer DLSS release leaves its mission and the shared AppData copy unchanged' {
        $fixture = New-PluriBotIsolatedLaunchFixture -Name 'base-beside-dlss' -StubBody @('exit /b 0')
        $newer = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -MissionVersion ([int]$script:CandidateIdentity.MissionVersion + 1) -Unmarked) -Strict
        $slot = Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'
        [IO.File]::WriteAllBytes($slot, $newer.Bytes)
        Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Whole @{ (Get-PluriBotPairKey $newer) = $newer.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 } -History @{ 'hello-world' = @([int]$script:CandidateVersion); 'dlss5' = @([int]$script:CandidateVersion) }
        # A status launch and a run of the base, each through its own startup.
        $status = Get-PluriBotLaunchStatus $fixture
        Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)).ExitCode 0 'The base''s new-package box could not be accepted.'
        $base = [IO.File]::ReadAllBytes($fixture.Updater)
        $run = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', (Get-PluriBotLaunchStatus $fixture).expect)
        Assert-PluriBotEqual $run.ExitCode 0 "The base did not run beside a newer DLSS release: $($run.StandardOutput) $($run.StandardError)"
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
        Assert-PluriBotTrue ($after.MissionId -ceq 'hello-world' -and $after.MissionSha256 -ceq (Get-PluriBotBootstrapIdentity -Bytes $base).MissionSha256) "The base's launches changed its mission: $($run.StandardOutput)"
        Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($slot), [byte[]]$newer.Bytes)) 'The base''s launches changed the shared AppData copy.'
    }

    Invoke-PluriBotCase 'package an older unrecorded DLSS engine is admitted after a newer hello-world engine' {
        $hello = New-PluriBotIsolatedLaunchFixture -Name 'newer-hello-first'
        $game = New-PluriBotIsolatedLaunchFixture -Name 'older-dlss-second'
        $game.Updater = Join-Path $game.Game 'DLSS5-Bot.cmd'
        $game.LocalAppData = $hello.LocalAppData
        $game.MachineDirectory = $hello.MachineDirectory
        $older = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssPackageBytes -Unmarked) -Strict
        $newerVersion = [int]$older.Version + 1
        $newer = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotHelloPackageBytes -EngineVersion $newerVersion) -Strict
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
        [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotHelloPackageBytes -EngineVersion $newerVersion))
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
                [Environment]::SetEnvironmentVariable('PLURI_BOT_TEST_RECORDED_RESPONSES', $responses, 'Process')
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
                [Environment]::SetEnvironmentVariable('PLURI_BOT_TEST_RECORDED_RESPONSES', $saved.Responses, 'Process')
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
            Assert-PluriBotTrue ($updated.PublishedSha256 -ceq $release.PublishedSha256 -and -not $updated.State.MissionEdited -and -not $updated.State.Update.ReplacedEdit -and $updated.State.Update.FromMissionHash -ceq $release.MissionSha256) "The $name copy did not take the release whole as an unedited copy."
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
            $replaced = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotHelloPackageBytes -EngineVersion ($script:CandidateVersion + 1))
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
        [IO.File]::WriteAllText($stub, "param([string]`$UpdaterPath)`r`n""stub ran with `$UpdaterPath""`r`nexit 3`r`n")
        $wrapper = Join-Path $PSScriptRoot '..\tools\Invoke-SuiteToFile.ps1'
        $missing = Join-Path $folder 'missing\output.txt'
        $null = & pwsh -NoProfile -File $wrapper -UpdaterPath 'base.cmd' -OutputPath $missing -Suite $stub 2>&1
        Assert-PluriBotTrue ($LASTEXITCODE -ne 0) "The wrapper exited $LASTEXITCODE although it could not open $missing."
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $missing)) 'The wrapper wrote an output file into a folder that does not exist.'
        $output = Join-Path $folder 'output.txt'
        $null = & pwsh -NoProfile -File $wrapper -UpdaterPath 'base.cmd' -OutputPath $output -Suite $stub 2>&1
        Assert-PluriBotEqual $LASTEXITCODE 3 'The wrapper did not pass on the suite''s exit code.'
        Assert-PluriBotTrue ((Get-Content -LiteralPath $output -Raw).Contains('stub ran with base.cmd')) 'The wrapper did not write the suite''s output to its output file.'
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
            'an ignored file in the engine folder' = @({ & $git @('checkout', '--quiet', '--', 'engine'); [IO.File]::WriteAllText((Join-Path $tree 'engine\scratch.ignored'), "x`r`n") }, 'HEAD', 'the sources are dirty')
        }
        foreach ($name in $cases.Keys) {
            $null = & $cases[$name][0]
            $result = & $build $cases[$name][1]
            Assert-PluriBotTrue ($result.ExitCode -ne 0 -and $result.Text.Contains($cases[$name][2])) "The build did not refuse $name for its reason: $($result.Text)"
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath $output)) "The build refused $name but wrote its output folder."
        }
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
        # A draft holding another base stops with the advice to remove it.
        $foreignFiles = @{}
        foreach ($name in $names) { $foreignFiles[$name] = $built[$name] }
        $foreignFiles['Pluri-Bot.cmd'] = $other
        $foreign = & $run @((& $listed @([pscustomobject]@{ tag = $tag; draft = $true; assets = $names })), @{ match = '^release download '; files = $foreignFiles })
        Assert-PluriBotTrue ($foreign.ExitCode -ne 0 -and $foreign.Text.Contains("The draft $tag holds another Pluri-Bot.cmd than this build; remove the draft")) "The rerun did not stop over another base: $($foreign.Text)"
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
        & $passes (& $check -Extra @() -Rules @(& $listed @((& $published 'v6' $false), (& $published $tag $true), (& $published 'v9' $true)))) 'a version above every published release'
        foreach ($version in @('v7', 'v8')) {
            & $refuses (& $check -Extra @() -Rules @(& $listed @((& $published 'v6' $false), (& $published $version $false)))) "Engine version 7 is not higher than every published engine release." "a published $version"
        }
        & $refuses (& $check -Extra @() -Rules @(@{ match = $listing; exit = 1 })) "Pluri-Bot's release listing could not be read." 'an unreadable listing'
    }

    Invoke-PluriBotCase 'publication publishes only a draft that passes the release checks and reads back through a scratch folder, keeping a passing or failing readback over a failed retry' {
        # Each run is the author's publication step, first or retry, with the stub answering the record at the tag, whether the release is a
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
        # A draft whose files the release checks refuse is never published.
        $records = Join-Path $fixture.Root 'records-refused'
        $refused = & $run $records @($record, (& $view $true), $listing, (& $draftFiles $foreign), $edit, (& $readbackFiles $built))
        Assert-PluriBotTrue ($refused.ExitCode -ne 0 -and $refused.Text.Contains("The release checks refused the draft $tag.")) "The publication did not stop over a draft the checks refuse: $($refused.Text)"
        Assert-PluriBotEqual ((& $edits $refused) -join ' | ') '' 'The publication published a draft the checks refused.'
        Assert-PluriBotEqual (& $outcomeOf $records) 'none' 'The publication recorded a readback of a draft it did not publish.'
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
