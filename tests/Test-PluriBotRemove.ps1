# Loaded by Test-PluriBotEngine.ps1: the cases of the removal of mission files.

function New-PluriBotRemovablePackageBytes {
    param([Collections.IDictionary]$Files = $null, [switch]$Seed, [switch]$NamedInstruction, [AllowNull()][string[]]$State = $null, [switch]$Updatable)

    # A plain package with a required test unit, an optional test other and an instruction file extra; -NamedInstruction makes MISSION.md
    # name a second instruction file, guide, and -Seed adds a seed. The state is not empty unless given, so no new-package box comes first.
    $tests = @((New-PluriBotTestDeclaration 'unit' -Role 'dev'), (New-PluriBotTestDeclaration 'other' -Required $false -Role 'dev'))
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Updatable:$Updatable -State $(if ($null -ne $State) { $State } else { New-PluriBotRecordStateLines -Records @() })
    $added = [ordered]@{ 'INSTRUCTIONS.extra.md' = $script:PackageUtf8.GetBytes('Extra.' + $script:PackageNewline) }
    if ($Seed) { $added['SEED.json'] = $script:PackageUtf8.GetBytes('{"schema_version":1,"host":"claude"}' + $script:PackageNewline) }
    if ($NamedInstruction) {
        $mission = $script:PackageUtf8.GetString([byte[]](Get-PluriBotBootstrapIdentity -Bytes $bytes).MissionFiles['MISSION.md'])
        $added['MISSION.md'] = $script:PackageUtf8.GetBytes($mission.Replace('Hello from {{package_dir}}.', 'Hello from {{package_dir}}. Read {{instruction:guide}}.'))
        $added['INSTRUCTIONS.guide.md'] = $script:PackageUtf8.GetBytes('Guide.' + $script:PackageNewline)
    }
    if ($null -ne $Files) { foreach ($name in $Files.Keys) { $added[$name] = $Files[$name] } }

    return ,(New-PluriBotPackageVariant -Bytes $bytes -Files $added)
}

function New-PluriBotRemoveRequest {
    param([Parameter(Mandatory=$true)]$Identity, [Parameter(Mandatory=$true)][string]$Names, [string]$MissionSha256 = '')

    $mission = if ($MissionSha256.Length -gt 0) { $MissionSha256 } else { $Identity.MissionSha256 }

    return [pscustomobject]@{ Item = '--internal-remove'; Expect = [pscustomobject]@{ Version = $Identity.Version; EngineSha256 = $Identity.EngineSha256; MissionSha256 = $mission }; Folder = $Names }
}

Invoke-PluriBotCase 'remove offers only instruction and test files and parses its headless item' {
    $dlss = Get-PluriBotRemovableMissionFiles $script:CandidateIdentity.MissionFiles
    Assert-PluriBotEqual ($dlss -join ',') 'INSTRUCTIONS.bootstrap-changes.md,INSTRUCTIONS.cleanup-boundary.md,INSTRUCTIONS.local-runtime-build.md,INSTRUCTIONS.settings-optimization.md' 'The DLSS mission offered the wrong files.'
    $plain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotRemovablePackageBytes -Seed) -Strict
    Assert-PluriBotEqual ((Get-PluriBotRemovableMissionFiles $plain.MissionFiles) -join ',') 'INSTRUCTIONS.extra.md,TEST.other.ps1,TEST.unit.ps1' 'MISSION.md, PROJECT.json or SEED.json was offered, or a removable file was not.'
    $token = Get-PluriBotExpectationToken $script:CandidateIdentity
    $parse = { param([string]$Names) Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('--internal-remove', $token, $Names)) -Tokens @('--internal-remove', $token, $Names) }
    $request = & $parse 'TEST.unit.ps1+INSTRUCTIONS.extra.md'
    Assert-PluriBotTrue ($request.Kind -ceq 'item' -and $request.Item -ceq '--internal-remove' -and $request.Folder -ceq 'TEST.unit.ps1+INSTRUCTIONS.extra.md') 'The headless item did not carry its names.'
    foreach ($bad in @('', 'TEST.unit.ps1,INSTRUCTIONS.extra.md', 'TEST.unit.ps1+', '+TEST.unit.ps1', 'notes.txt', 'C:\x\TEST.unit.ps1')) {
        Assert-PluriBotThrows { $null = & $parse $bad } ([ArgumentException]) "The headless item accepted the names '$bad'." '--internal-remove needs one or more mission file names, joined by +.'
    }
    Assert-PluriBotThrows { $null = Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('--internal-remove', 'TEST.unit.ps1')) -Tokens @('--internal-remove', 'TEST.unit.ps1') } ([ArgumentException]) 'The headless item ran without its expectation token.' 'A state-changing internal argument needs the expected version:engine:mission token.'
}

Invoke-PluriBotCase 'remove takes a test with its declaration and an instruction file in one write that disarms and drops the records' {
    $plainMission = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotRemovablePackageBytes) -Strict).MissionSha256
    $state = New-PluriBotRecordStateLines -Records @((New-PluriBotTestRecordFixture -Name 'unit' -Mission $plainMission)) -Armed $true
    Invoke-PluriBotPackageInteraction -Name 'remove-headless' -Bytes (New-PluriBotRemovablePackageBytes -State $state) -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $identity = $script:PluriBotExecutingIdentity
        Assert-PluriBotTrue ($identity.State.Armed -and (Get-PluriBotStateRecords $identity.State).Count -eq 1) 'The fixture is not armed with a record.'
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (New-PluriBotRemoveRequest $identity 'TEST.other.ps1+INSTRUCTIONS.extra.md')) 0 "The headless removal failed: $(Get-PluriBotConsoleText)"
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('The declarations of the removed tests are removed from PROJECT.json too.') -and $text.Contains('Removed: TEST.other.ps1, INSTRUCTIONS.extra.md') -and $text.Contains('The package is disarmed.')) "The removal was not reported: $text"
        $after = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue (-not $after.MissionFiles.Contains('TEST.other.ps1') -and -not $after.MissionFiles.Contains('INSTRUCTIONS.extra.md') -and $after.MissionFiles.Contains('TEST.unit.ps1')) 'The wrong files were removed.'
        Assert-PluriBotEqual (@($after.Project.Tests | ForEach-Object { $_.Name }) -join ',') 'unit' 'The removed test kept its declaration, or another declaration went.'
        Assert-PluriBotTrue ($after.Project.Tests[0].Required -and $after.Project.Tests[0].Role -ceq 'dev' -and -not $after.Project.Rerun) 'The rewritten PROJECT.json changed the remaining project.'
        Assert-PluriBotTrue (-not $after.State.Armed -and (Get-PluriBotStateRecords $after.State).Count -eq 0 -and $after.State.MissionEdited) 'The removal did not disarm, drop the records and mark the mission edited.'
        # Removing only an instruction file leaves PROJECT.json byte for byte.
        $project = [byte[]]$after.MissionFiles['PROJECT.json']
        $script:PluriBotExecutingIdentity = $after
        $null = Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('TEST.unit.ps1') -Headless
        $last = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue (-not $last.MissionFiles.Contains('TEST.unit.ps1') -and (Get-PluriBotProjectTests $last.Project).Count -eq 0) "The last test did not go with its declaration: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (-not (Test-PluriBotByteEquality -Left ([byte[]]$last.MissionFiles['PROJECT.json']) -Right $project)) 'The last declaration stayed in PROJECT.json.'
    }
    Invoke-PluriBotPackageInteraction -Name 'remove-instruction-only' -Bytes (New-PluriBotRemovablePackageBytes) -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $project = [byte[]]$script:PluriBotExecutingIdentity.MissionFiles['PROJECT.json']
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md') -Headless) 0 "The instruction file was not removed: $(Get-PluriBotConsoleText)"
        $after = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue (-not $after.MissionFiles.Contains('INSTRUCTIONS.extra.md') -and (Test-PluriBotByteEquality -Left ([byte[]]$after.MissionFiles['PROJECT.json']) -Right $project)) 'Removing an instruction file rewrote PROJECT.json.'
        Assert-PluriBotTrue (-not (Get-PluriBotConsoleText).Contains('declarations of the removed tests')) 'A removal without tests spoke of declarations.'
    }
}

Invoke-PluriBotCase 'remove refuses the mission itself, the seed, a missing or repeated file, a still-named instruction file and a stale or blocked package, writing nothing' {
    $bytes = New-PluriBotRemovablePackageBytes -Seed -NamedInstruction
    Invoke-PluriBotPackageInteraction -Name 'remove-refusals' -Bytes $bytes -Action {
        param($PackagePath)
        $identity = $script:PluriBotExecutingIdentity
        $refusals = [ordered]@{
            'MISSION.md' = 'MISSION.md is the mission itself and cannot be removed.'
            'PROJECT.json' = 'PROJECT.json is the mission itself and cannot be removed.'
            'SEED.json' = 'the seed is removed through Configure''s Remove seed.'
            'INSTRUCTIONS.none.md' = 'the mission has no INSTRUCTIONS.none.md.'
            'TEST.unit.ps1+TEST.unit.ps1' = 'TEST.unit.ps1 is named twice.'
            # A file that is removable on its own is still refused in the company of one that is not.
            'INSTRUCTIONS.extra.md+MISSION.md' = 'MISSION.md is the mission itself and cannot be removed.'
            'INSTRUCTIONS.guide.md' = 'MISSION.md would no longer be valid without them: The template names a missing instruction file: instruction:guide. Absorb a MISSION.md that no longer names them first.'
        }
        foreach ($names in $refusals.Keys) {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (New-PluriBotRemoveRequest $identity $names)) $script:PluriBotRefusedExitCode "Removing $names was not refused."
            $text = Get-PluriBotConsoleText
            Assert-PluriBotTrue ($text.Contains('Remove refused: ' + $refusals[$names] + ' Nothing was removed.') -and -not $text.Contains('Mission files to remove:')) "Removing $names was refused without its reason: $text"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $bytes) "A refused removal of $names changed the package."
        }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (New-PluriBotRemoveRequest $identity 'INSTRUCTIONS.extra.md' -MissionSha256 ('0' * 64))) $script:PluriBotRefusedExitCode 'A stale expectation removed a file.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('not the one this command expected') 'The stale expectation was not reported.'
        # A window opened before the mission changed refuses inside the write.
        $changed = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'INSTRUCTIONS.extra.md' = $script:PackageUtf8.GetBytes('Changed.' + $script:PackageNewline) })
        [IO.File]::WriteAllBytes($PackagePath, $changed)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md') -Headless) $script:PluriBotRefusedExitCode 'A stale window removed a file.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Remove failed; the package is unchanged: The mission changed in another window.') "The stale window did not say why: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $changed) 'A stale window changed the package.'
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @() -Headless) 0 'An empty choice was refused.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('No file was chosen, so nothing was removed.') 'An empty choice was not explained.'
    }
    # A pending update, the diagnosis condition and the shared AppData copy each refuse before anything is listed.
    $pending = New-PluriBotPendingUpdateBytes (New-PluriBotRemovablePackageBytes -Updatable)
    Invoke-PluriBotPackageInteraction -Name 'remove-pending' -Bytes $pending -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md') -Headless) $script:PluriBotRefusedExitCode 'A pending update did not refuse the removal.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Remove refused: acknowledge the what''s-changed box first.') "The pending update was not named: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $pending) 'A refused removal changed a pending package.'
    }
    $removable = New-PluriBotRemovablePackageBytes -Updatable
    $diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' }
    Invoke-PluriBotPackageInteraction -Name 'remove-diagnosis' -Bytes $removable -Diagnosis $diagnosis -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md') -Headless) $script:PluriBotRefusedExitCode 'The diagnosis condition did not refuse the removal.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Remove refused: A startup check failed') "The diagnosis condition was not named: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $removable) 'A refused removal changed a package under the diagnosis condition.'
    }
    Invoke-PluriBotPackageInteraction -Name 'remove-slot' -Bytes $removable -Action {
        param($PackagePath)
        $slot = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        $slotBytes = [byte[]]$script:PluriBotExecutingIdentity.PublishedBytes
        [IO.File]::WriteAllBytes($slot, $slotBytes)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $slot -Names @('INSTRUCTIONS.extra.md') -Headless) $script:PluriBotRefusedExitCode 'The shared copy allowed a removal.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Remove refused: This is the shared AppData copy') "The shared copy was not named: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($slot)) -Right $slotBytes) 'A refused removal changed the shared copy.'
    }
}

Invoke-PluriBotCase 'remove menu ticks and unticks files, asks before writing and is hidden when nothing is removable' {
    $bytes = New-PluriBotRemovablePackageBytes -Seed
    Invoke-PluriBotPackageInteraction -Name 'remove-menu' -Bytes $bytes -Action {
        param($PackagePath)
        # The files are listed in order: INSTRUCTIONS.extra.md, TEST.other.ps1, TEST.unit.ps1. Tick the first two, untick and tick the
        # second again, remove, confirm, then leave the menu.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('r', 'Enter', '1', 'Enter', '2', 'Enter', '2', 'Enter', '2', 'Enter', 'r', 'Enter', 'y', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('[r] Remove mission files') -and $text.Contains('INSTRUCTIONS.extra.md (ticked)') -and $text.Contains('The seed is removed through Configure''s Remove seed, so it is not listed here.')) "The removal menu was not shown as expected: $text"
        Assert-PluriBotTrue ($text.Contains('Remove these files from Pluri-Bot.cmd? The package will be disarmed and its test records removed.') -and $text.Contains('Removed: INSTRUCTIONS.extra.md, TEST.other.ps1')) "The removal was not confirmed and reported: $text"
        $after = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue (-not $after.MissionFiles.Contains('INSTRUCTIONS.extra.md') -and -not $after.MissionFiles.Contains('TEST.other.ps1') -and $after.MissionFiles.Contains('TEST.unit.ps1') -and $after.MissionFiles.Contains('SEED.json')) 'The menu removed the wrong files.'
    }
    Invoke-PluriBotPackageInteraction -Name 'remove-menu-cancel' -Bytes $bytes -Action {
        param($PackagePath)
        # Tick a file and decline the question; then open the list again, untick it, ask to remove nothing, and cancel.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('r', 'Enter', '1', 'Enter', 'r', 'Enter', 'n', 'Enter', 'r', 'Enter', '1', 'Enter', '1', 'Enter', 'r', 'Enter', 'c', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Tick at least one file first.') -and ([regex]::Matches($text, 'Remove cancelled; the package is unchanged\.')).Count -eq 2) "Declining and cancelling were not reported: $text"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $bytes) 'A declined or cancelled removal changed the package.'
    }
    # A mission without instruction or test files, a seed only, offers no removal.
    $seed = $script:PackageUtf8.GetBytes('{"schema_version":1,"host":"claude"}' + $script:PackageNewline)
    $bare = New-PluriBotPackageVariant -Bytes (New-PluriBotPlainPackageBytes) -Files ([ordered]@{ 'SEED.json' = $seed }) -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'remove-menu-hidden' -Bytes $bare -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        Assert-PluriBotTrue (-not (Get-PluriBotConsoleText).Contains('Remove mission files')) "The removal item was offered with nothing to remove: $(Get-PluriBotConsoleText)"
    }
}

Invoke-PluriBotCase 'remove is refused before its question while another process holds the folder' {
    $root = Join-Path $script:ScratchRoot 'remove-guard'
    $bytes = New-PluriBotRemovablePackageBytes
    Invoke-PluriBotPackageInteraction -Name 'remove-guard' -Bytes $bytes -Action {
        param($PackagePath)
        $holder = Start-PluriBotGuardHolder -Package $PackagePath -LocalAppData (Join-Path $root 'localappdata')
        try {
            $text = Get-PluriBotHolderText $holder
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Enter')
            Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md')) $script:PluriBotRefusedExitCode 'The removal was not refused while the folder was held.'
            $output = Get-PluriBotConsoleText
            Assert-PluriBotTrue ($output.Contains('Remove refused: ' + $text) -and -not $output.Contains('Remove these files')) "The removal was not refused before its question: $output"
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Assert-PluriBotEqual (Invoke-PluriBotRemoveMissionFiles -Path $PackagePath -Names @('INSTRUCTIONS.extra.md') -Headless) $script:PluriBotRefusedExitCode 'The headless removal was not refused while the folder was held.'
            Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Remove failed; the package is unchanged: ' + $text) "The headless removal did not name the holder: $(Get-PluriBotConsoleText)"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $bytes) 'A refused removal changed the package.'
        }
        finally { Stop-PluriBotGuardHolder $holder }
    }
}

Invoke-PluriBotCase 'remove through a real launch carries several names and refuses a still-named instruction file' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'remove-launch'
    $status = Get-PluriBotLaunchStatus $fixture
    $before = [IO.File]::ReadAllBytes($fixture.Updater)
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-remove', $status.expect, 'INSTRUCTIONS.bootstrap-changes.md+INSTRUCTIONS.cleanup-boundary.md')
    Assert-PluriBotTrue ($process.ExitCode -eq 8 -and $process.StandardOutput.Contains('Remove refused: MISSION.md would no longer be valid without them') -and $process.StandardOutput.Contains('Nothing was removed.')) "The launch did not refuse the still-named instruction files (exit $($process.ExitCode)): $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $before) 'A refused launch changed the copy.'
}
