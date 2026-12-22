# Loaded by Test-PluriBotEngine.ps1: the cases of mission tests and the Arm gate.

$script:PlainMission = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit'))) -Strict).MissionSha256

Invoke-PluriBotCase 'mission tests declarations parse, refuse every illegal form and survive the project writer' {
    $parse = { param($Tests) ConvertFrom-PluriBotProjectConfig -Bytes $script:PackageUtf8.GetBytes('{"mission_id":"m","rerun":false,"tests":' + $Tests + '}') -Strict }
    $project = & $parse '[{"name":"unit","required":true,"role":"dev","here_only":false},{"name":"live","required":false,"role":"target","here_only":true}]'
    Assert-PluriBotEqual $project.Tests.Count 2 'The declarations were not read.'
    Assert-PluriBotTrue ($project.Tests[1].HereOnly -and $project.Tests[1].Role -ceq 'target' -and -not $project.Tests[1].Required) 'The second declaration was misread.'
    Assert-PluriBotEqual (& $parse '[]').Tests.Count 0 'An empty array did not mean no tests.'
    $illegal = [ordered]@{
        '{}' = 'PROJECT.json tests must be a JSON array.'
        '[{"name":"unit","required":true,"role":"dev"}]' = 'A PROJECT.json test needs here_only.'
        '[{"name":"unit","required":true,"role":"dev","here_only":false,"extra":1}]' = 'A PROJECT.json test has an unknown field: extra'
        '[{"name":"unit","required":true,"role":"dev","here_only":false},{"name":"unit","required":false,"role":"dev","here_only":false}]' = 'PROJECT.json declares the test unit twice.'
        '[{"name":"unit","required":true,"role":"dev","here_only":true}]' = 'The test unit can be here_only only with the target role.'
        '[{"name":"Unit","required":true,"role":"dev","here_only":false}]' = 'Invalid JSON field: name'
        '[{"name":"unit","required":"yes","role":"dev","here_only":false}]' = 'The required of the test unit must be true or false.'
        '[{"name":"unit","required":true,"role":"lab","here_only":false}]' = 'Invalid JSON field: role'
    }
    foreach ($tests in $illegal.Keys) { Assert-PluriBotThrows { $null = & $parse $tests } ([FormatException]) "An illegal declaration was accepted: $tests" $illegal[$tests] }
    $many = '[' + [string]::Join(',', @(1..33 | ForEach-Object { '{"name":"t' + $_ + '","required":false,"role":"dev","here_only":false}' })) + ']'
    Assert-PluriBotThrows { $null = & $parse $many } ([FormatException]) 'More than 32 declarations were accepted.' 'PROJECT.json declares more than 32 tests.'
    # The writer keeps the declarations, so Configure's project edits keep them.
    $project.ApprovalMode = 'manual'
    $written = ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotProjectConfigBytes $project) -Strict
    Assert-PluriBotTrue ($written.Tests.Count -eq 2 -and $written.Tests[0].Name -ceq 'unit' -and $written.Tests[1].HereOnly) 'The project writer dropped or changed the declarations.'
    # The framing reading ignores the field.
    Assert-PluriBotEqual (ConvertFrom-PluriBotProjectConfig -Bytes $script:PackageUtf8.GetBytes('{"mission_id":"m","rerun":false,"tests":"anything"}')).Tests.Count 0 'The framing reading read the tests field.'
}

Invoke-PluriBotCase 'mission tests a package whose test files and declarations disagree is refused at load' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit'))
    $undeclared = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'TEST.extra.ps1' = $script:PackageUtf8.GetBytes('exit 0') })
    Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $undeclared -Strict } ([FormatException]) 'An undeclared test file was accepted.' 'The mission''s tests are inconsistent: PROJECT.json does not declare TEST.extra.ps1.'
    $missing = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'TEST.unit.ps1' = $null })
    Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $missing -Strict } ([FormatException]) 'A declaration without its file was accepted.' 'The mission''s tests are inconsistent: the mission has no TEST.unit.ps1 for its declared tests.'
    Assert-PluriBotTrue (Test-PluriBotMissionFileRole 'TEST.unit.ps1') 'A test file is not a mission file.'
    Assert-PluriBotTrue (-not (Test-PluriBotMissionFileRole 'TEST.Unit.ps1') -and -not (Test-PluriBotMissionFileRole 'TEST.unit.txt')) 'A misnamed test file was taken as a mission file.'
}

Invoke-PluriBotCase 'mission tests STATE carries records under schema 2 and refuses every malformed record layout' {
    $records = @((New-PluriBotTestRecordFixture -Name 'b' -Mission $script:PlainMission), (New-PluriBotTestRecordFixture -Name 'a' -Mission $script:PlainMission -Label ('HOST|C:\' + [char]0x00e5 + 'ngest')))
    $lines = New-PluriBotRecordStateLines -Records $records
    Assert-PluriBotEqual $lines[0] 'state_schema: 2' 'A STATE with records did not use schema 2.'
    Assert-PluriBotTrue ($lines[-2].StartsWith('test_record: a ', [StringComparison]::Ordinal) -and $lines[-1].StartsWith('test_record: b ', [StringComparison]::Ordinal)) 'The records were not sorted.'
    $read = ConvertFrom-PluriBotStateBody $lines
    Assert-PluriBotEqual $read.Records.Count 2 'The records did not round-trip.'
    Assert-PluriBotEqual $read.Records[0].Label ('HOST|C:\' + [char]0x00e5 + 'ngest') 'A non-ASCII label did not round-trip.'
    Assert-PluriBotEqual (New-PluriBotRecordStateLines -Records @())[0] 'state_schema: 1' 'A STATE without records did not keep schema 1.'
    # A state built without a Records property, as callers before v55 built it, still renders.
    Assert-PluriBotEqual (New-PluriBotStateLines -Armed $true)[0] 'state_schema: 1' 'A state without the records property did not render.'
    $record = $lines[-1]
    $malformed = @(
        @('State schema 2 is used exactly when test records are present.', @('state_schema: 1', 'armed: false', 'mission_edited: false', $record)),
        @('State schema 2 is used exactly when test records are present.', @('state_schema: 2', 'armed: false', 'mission_edited: false')),
        @('Test records are repeated or out of order.', @('state_schema: 2', 'armed: false', 'mission_edited: false', $lines[-1], $lines[-2])),
        @('Test records are repeated or out of order.', @('state_schema: 2', 'armed: false', 'mission_edited: false', $record, $record)),
        @('State keys must come before the test records.', @('state_schema: 2', 'armed: false', $record, 'mission_edited: false')),
        @('A test record is invalid.', @('state_schema: 2', 'armed: false', 'mission_edited: false', $record.Replace(' pass ', ' maybe ')))
    )
    foreach ($layout in $malformed) {
        $expected, $body = $layout
        Assert-PluriBotThrows { $null = ConvertFrom-PluriBotStateBody ([string[]]$body) } ([FormatException]) ('A malformed record layout was accepted: ' + ($body -join ' / ')) $expected
    }
    $tooMany = @(1..257 | ForEach-Object { New-PluriBotTestRecordFixture -Name ('t' + $_) -Mission $script:PlainMission })
    Assert-PluriBotThrows { $null = New-PluriBotRecordStateLines -Records $tooMany } ([FormatException]) 'More than 256 records were accepted.' 'State holds more than 256 test records.'
    Assert-PluriBotThrows { $null = ConvertFrom-PluriBotStateBody @('state_schema: 3', 'armed: false', 'mission_edited: false') } ([NotSupportedException]) 'An unknown schema was not refused as unsupported.' 'Unknown state schema: 3'
}

Invoke-PluriBotCase 'mission tests a headless run records pass and fail with their fields and no output, and removes its folder' {
    $tests = @((New-PluriBotTestDeclaration 'good' -Role 'target'), (New-PluriBotTestDeclaration 'bad' -Required $false -Role 'target'), (New-PluriBotTestDeclaration 'empty' -Required $false -Role 'target'))
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Scripts @{ 'good' = 'Write-Output "secret-output"; exit 0'; 'bad' = 'exit 3' }
    $bytes = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'TEST.empty.ps1' = [byte[]]@() })
    Invoke-PluriBotPackageInteraction -Name 'tests-headless-run' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('good')) 0 "A passing test did not return 0: $(Get-PluriBotConsoleText)"
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('bad')) 1 "A failing test did not return 1: $(Get-PluriBotConsoleText)"
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        $location = Get-PluriBotLocationIdentity -PackagePath $PackagePath
        $good = @($identity.State.Records | Where-Object { $_.Name -ceq 'good' })
        $bad = @($identity.State.Records | Where-Object { $_.Name -ceq 'bad' })
        Assert-PluriBotTrue ($good.Count -eq 1 -and $good[0].Verdict -ceq 'pass' -and $bad.Count -eq 1 -and $bad[0].Verdict -ceq 'fail') 'The verdicts were not recorded.'
        Assert-PluriBotTrue ($good[0].Role -ceq 'target' -and $good[0].Mission -ceq $identity.MissionSha256 -and $good[0].Location -ceq $location.Hash -and $good[0].Machine -ceq (Get-PluriBotMachineId)) 'The record fields are wrong.'
        Assert-PluriBotEqual $good[0].Label ($env:COMPUTERNAME + '|' + $location.Path) 'The record label is wrong.'
        Assert-PluriBotTrue (-not ([IO.File]::ReadAllText($PackagePath)).Contains('secret-output')) 'Test output reached the package.'
        $folder = Get-PluriBotStorePath 'mission-tests'
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $folder) -or @(Get-ChildItem -LiteralPath $folder -Force).Count -eq 0) 'A test run folder was left behind.'
        # An empty test script is a valid mission file, and it passes.
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('empty')) 0 "An empty test did not run and pass: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (@((Get-PluriBotPackageIdentityAt $PackagePath).State.Records | Where-Object { $_.Name -ceq 'empty' -and $_.Verdict -ceq 'pass' }).Count -eq 1) 'The empty test was not recorded as a pass.'
        # A rerun replaces the record for the same test, machine and location.
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('good')
        Assert-PluriBotEqual @((Get-PluriBotPackageIdentityAt $PackagePath).State.Records | Where-Object { $_.Name -ceq 'good' }).Count 1 'A rerun added a second record for the same location.'
    }
}

Invoke-PluriBotCase 'mission tests a run is refused for a role mismatch, an undeclared test, a pending update and an unreadable machine id' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -Target
    Invoke-PluriBotPackageInteraction -Name 'tests-run-refusals' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        # Without game.exe the folder is a dev location, so the target test is refused.
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode 'A target test ran at a dev location.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('runs at a target location, and this location is dev') 'The role refusal did not say why.'
        [IO.File]::WriteAllBytes((Join-Path $Game 'game.exe'), [byte[]](1))
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('other')) $script:PluriBotRefusedExitCode 'An undeclared test ran.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Run tests refused: the mission declares no test named other.') "The undeclared test was refused for another reason: $(Get-PluriBotConsoleText)"
        $saved = $script:PluriBotReadMachineGuid
        try {
            $script:PluriBotReadMachineGuid = { $null }
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode 'A run without a machine id was not refused.'
            Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('MachineGuid') 'The machine id refusal did not name the MachineGuid.'
        }
        finally { $script:PluriBotReadMachineGuid = $saved }
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 0 'A refused run wrote a record.'
    }
    $pending = New-PluriBotPendingUpdateBytes (New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -Updatable)
    Invoke-PluriBotPackageInteraction -Name 'tests-run-pending' -Bytes $pending -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $before = [IO.File]::ReadAllBytes($PackagePath)
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode 'A run was not refused while an update awaited acknowledgement.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Run tests refused: acknowledge the what''s-changed box first.') "The run was refused for another reason than the pending update: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $before) 'A run refused for a pending update changed the package.'
    }
}

Invoke-PluriBotCase 'mission tests a test that runs too long is stopped and recorded as a fail' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'slow' -Role 'target')) -Scripts @{ 'slow' = 'Start-Sleep -Seconds 60; exit 0' }
    Invoke-PluriBotPackageInteraction -Name 'tests-timeout' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $saved = $script:PluriBotTestTimeout
        try {
            $script:PluriBotTestTimeout = [TimeSpan]::FromSeconds(3)
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('slow')) 1 "The timed-out test did not count as a fail: $(Get-PluriBotConsoleText)"
        }
        finally { $script:PluriBotTestTimeout = $saved }
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('was stopped') 'The timeout was not reported.'
        Assert-PluriBotEqual @((Get-PluriBotPackageIdentityAt $PackagePath).State.Records)[0].Verdict 'fail' 'The timed-out test was not recorded as a fail.'
    }
}

Invoke-PluriBotCase 'mission tests a test that cannot start records nothing and says why' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target'))
    Invoke-PluriBotPackageInteraction -Name 'tests-cannot-start' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $saved = $script:PluriBotTestShell
        try {
            $script:PluriBotTestShell = 'dlss5-no-such-shell.exe'
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode 'A test that could not start was not refused.'
        }
        finally { $script:PluriBotTestShell = $saved }
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Not recorded: the test unit could not be started') "The start failure was not reported: $(Get-PluriBotConsoleText)"
        $folder = Get-PluriBotStorePath 'mission-tests'
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $folder) -or @(Get-ChildItem -LiteralPath $folder -Force).Count -eq 0) 'A test that could not start left its folder behind.'
        # A run folder that cannot be created is reported the same way: a file stands where the scratch folder belongs.
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
        [IO.File]::WriteAllText($folder, 'occupied')
        try { Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode 'A test without its folder was not refused.' }
        finally { Remove-Item -LiteralPath $folder -Force }
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('since its folder could not be created') "The folder failure was not reported: $(Get-PluriBotConsoleText)"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 0 'A test that could not start was recorded.'
    }
}

Invoke-PluriBotCase 'mission tests a record beyond the limit drops the oldest, ties broken by line order' {
    # 256 records at distinct locations; the two oldest share a time, and the one earlier in line order goes.
    $records = @(1..256 | ForEach-Object {
        $time = if ($_ -le 2) { '20200101T000000Z' } else { [DateTime]::new(2026, 1, 1).AddDays($_).ToString('yyyyMMddTHHmmssZ', [Globalization.CultureInfo]::InvariantCulture) }
        New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $script:PlainMission -Time $time -Location ('{0:x16}' -f $_)
    })
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -State (New-PluriBotRecordStateLines -Records $records)
    Invoke-PluriBotPackageInteraction -Name 'tests-record-limit' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) 0 "The run beyond the limit failed: $(Get-PluriBotConsoleText)"
        $kept = Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State
        $locations = @($kept | ForEach-Object { $_.Location })
        $here = (Get-PluriBotLocationIdentity -PackagePath $PackagePath).Hash
        Assert-PluriBotEqual $kept.Count 256 'The record limit was not kept.'
        Assert-PluriBotTrue ((('{0:x16}' -f 1) -cnotin $locations) -and (('{0:x16}' -f 2) -cin $locations) -and ($here -cin $locations)) 'The wrong record was dropped.'
    }
}

Invoke-PluriBotCase 'mission tests a new record is kept at the limit even when a skewed clock makes it the oldest' {
    $records = @(1..256 | ForEach-Object { New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $script:PlainMission -Time ([DateTime]::new(2026, 1, 1).AddDays($_).ToString('yyyyMMddTHHmmssZ', [Globalization.CultureInfo]::InvariantCulture)) -Location ('{0:x16}' -f $_) })
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -State (New-PluriBotRecordStateLines -Records $records)
    Invoke-PluriBotPackageInteraction -Name 'tests-record-limit-skew' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $skewed = New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission (Get-PluriBotPackageIdentityAt $PackagePath).MissionSha256 -Time '20200101T000000Z' -Location 'ffffffffffffffff'
        $location = [pscustomobject]@{ Machine = $skewed.Machine; Location = $skewed.Location; Path = 'C:\Here'; Error = '' }
        $null = Add-PluriBotTestRecord -Path $PackagePath -Record $skewed -Location $location
        $kept = Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State
        $locations = @($kept | ForEach-Object { $_.Location })
        Assert-PluriBotEqual $kept.Count 256 'The record limit was not kept.'
        Assert-PluriBotTrue (('ffffffffffffffff' -cin $locations) -and (('{0:x16}' -f 1) -cnotin $locations)) 'The new record was dropped, or the oldest other record was kept.'
    }
}

Invoke-PluriBotCase 'mission tests the headless run item refuses a stale expectation and runs on the current one' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target'))
    Invoke-PluriBotPackageInteraction -Name 'tests-run-item' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $identity = $script:PluriBotExecutingIdentity
        $request = { param($MissionSha256, $Name) [pscustomobject]@{ Item = '--internal-run-test'; Expect = [pscustomobject]@{ Version = $identity.Version; EngineSha256 = $identity.EngineSha256; MissionSha256 = $MissionSha256 }; Folder = $Name } }
        $before = [IO.File]::ReadAllBytes($PackagePath)
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (& $request ('0' * 64) 'unit')) $script:PluriBotRefusedExitCode 'A stale expectation ran the test.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('not the one this command expected') 'The stale expectation was not reported.'
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (& $request $identity.MissionSha256 'other')) $script:PluriBotRefusedExitCode 'An undeclared test ran headless.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Run tests refused: the mission declares no test named other.') "The undeclared test was refused for another reason: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $before) 'A refused run item changed the package.'
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (& $request $identity.MissionSha256 'unit')) 0 "The run item did not run on the current expectation: $(Get-PluriBotConsoleText)"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 1 'The run item did not record.'
    }
}

Invoke-PluriBotCase 'mission tests a test that cannot be stopped records nothing and stops the run' {
    $tests = @((New-PluriBotTestDeclaration 'stuck' -Role 'target'), (New-PluriBotTestDeclaration 'after' -Required $false -Role 'target'))
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Scripts @{ 'stuck' = 'Start-Sleep -Seconds 6; exit 0' }
    Invoke-PluriBotPackageInteraction -Name 'tests-cannot-stop' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $saved = @{ Timeout = $script:PluriBotTestTimeout; Stop = $script:PluriBotStopTestProcess }
        try {
            $script:PluriBotTestTimeout = [TimeSpan]::FromSeconds(2)
            $script:PluriBotStopTestProcess = { param($Process) throw [ComponentModel.Win32Exception]::new(5) }
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('stuck', 'after')) $script:PluriBotRefusedExitCode 'A test that could not be stopped was not refused.'
        }
        finally { $script:PluriBotTestTimeout = $saved.Timeout; $script:PluriBotStopTestProcess = $saved.Stop }
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Not recorded: the test stuck ran longer than 2 seconds and could not be stopped') -and -not $text.Contains('and was stopped')) "The failed stop was not reported: $text"
        Assert-PluriBotTrue ($text.Contains('The remaining 1 test was not run.') -and -not $text.Contains('Running test after')) "The run went on after a test that could not be stopped: $text"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 0 'A test that could not be stopped was recorded.'
    }
}

Invoke-PluriBotCase 'mission tests a window opened before the package changed runs nothing' {
    # The test leaves a marker, so a run that started it would show.
    $marker = 'New-Item -ItemType File -Force -Path (Join-Path $env:PLURI_BOT_TEST_PACKAGE_DIR "ran.txt") | Out-Null; exit 0'
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -Scripts @{ 'unit' = $marker } -Target -Updatable
    $changed = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'TEST.unit.ps1' = $script:PackageUtf8.GetBytes('exit 1' + $script:PackageNewline) })
    $pending = New-PluriBotPendingUpdateBytes $bytes
    foreach ($later in @(@{ Name = 'mission'; Bytes = $changed; Text = 'the mission changed in another window' }, @{ Name = 'update'; Bytes = $pending; Text = 'acknowledge the what''s-changed box first' })) {
        Invoke-PluriBotPackageInteraction -Name ('tests-stale-window-' + $later.Name) -Bytes $bytes -Action {
            param($PackagePath, $Game)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            [IO.File]::WriteAllBytes((Join-Path $Game 'game.exe'), [byte[]](1))
            [IO.File]::WriteAllBytes($PackagePath, $later.Bytes)
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) $script:PluriBotRefusedExitCode "A stale window ran its test after the $($later.Name) changed."
            Assert-PluriBotTrue ((Get-PluriBotConsoleText).Contains($later.Text) -and (Get-PluriBotConsoleText).Contains('Nothing was run.')) "The stale window did not say why: $(Get-PluriBotConsoleText)"
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath (Join-Path $Game 'ran.txt'))) "A stale window started its test after the $($later.Name) changed."
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $later.Bytes) 'A refused stale run changed the package.'
        }
    }
}

Invoke-PluriBotCase 'mission tests a record that cannot be written stops the run' {
    # The test makes the package read-only, so the record write fails below the package write's own refusals.
    $tests = @((New-PluriBotTestDeclaration 'lock' -Role 'target'), (New-PluriBotTestDeclaration 'after' -Required $false -Role 'target'))
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Scripts @{ 'lock' = '(Get-Item -LiteralPath $env:PLURI_BOT_TEST_PACKAGE_PATH).IsReadOnly = $true; exit 0' }
    Invoke-PluriBotPackageInteraction -Name 'tests-record-unwritable' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        try { Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('lock', 'after')) $script:PluriBotRefusedExitCode "An unwritable record did not refuse the run: $(Get-PluriBotConsoleText)" }
        finally { (Get-Item -LiteralPath $PackagePath).IsReadOnly = $false }
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('The test lock gave pass, but its record was refused') -and $text.Contains('The remaining 1 test was not run.') -and -not $text.Contains('Running test after')) "The unwritable record was not reported, or the run went on: $text"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 0 'An unwritable record was written.'
    }
}

Invoke-PluriBotCase 'mission tests a mission changed during the run refuses the record' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'swap' -Role 'target'), (New-PluriBotTestDeclaration 'after' -Required $false -Role 'target')) -Scripts @{ 'swap' = '[IO.File]::WriteAllBytes($env:PLURI_BOT_TEST_PACKAGE_PATH, [IO.File]::ReadAllBytes($env:PLURI_BOT_TEST_SWAP_SOURCE)); exit 0' }
    $changed = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'MISSION.md' = $script:PackageUtf8.GetBytes(('@@template', 'Changed {{package_dir}}.', '{{part:task_instructions}}', '{{part:startup_instructions}}{{part:request}}', '@@mode default', '@@part task_instructions', 'Greet.', '@@part startup_instructions', 'Start.', '@@mode task', '@@part task_instructions', 'Do the task.', '@@part startup_instructions', 'Start.', '@@part request', '', 'USER REQUEST', '{{task_text}}', '') -join $script:PackageNewline) })
    Invoke-PluriBotPackageInteraction -Name 'tests-mission-changed' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $source = Join-Path (Split-Path -Parent $Game) 'changed.cmd'
        [IO.File]::WriteAllBytes($source, $changed)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $prior = $env:PLURI_BOT_TEST_SWAP_SOURCE
        try {
            $env:PLURI_BOT_TEST_SWAP_SOURCE = $source
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('swap')) $script:PluriBotRefusedExitCode 'A record for a replaced mission was not refused.'
        }
        finally { $env:PLURI_BOT_TEST_SWAP_SOURCE = $prior }
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('its record was refused') "The refusal was not reported: $(Get-PluriBotConsoleText)"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 0 'The record reached the changed mission.'
        # Once a record is refused, the rest of the run is not run, since it could not be recorded either.
        [IO.File]::WriteAllBytes($PackagePath, $bytes)
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $PackagePath
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        try {
            $env:PLURI_BOT_TEST_SWAP_SOURCE = $source
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('swap', 'after')) $script:PluriBotRefusedExitCode "A run with a refused record did not report the refusal: $(Get-PluriBotConsoleText)"
        }
        finally { $env:PLURI_BOT_TEST_SWAP_SOURCE = $prior }
        Assert-PluriBotTrue ((Get-PluriBotConsoleText).Contains('The remaining 1 test was not run.') -and -not (Get-PluriBotConsoleText).Contains('Running test after')) "The run went on after a refused record: $(Get-PluriBotConsoleText)"
    }
}

Invoke-PluriBotCase 'mission tests the Arm gate consults the newest matching record for each declaration' {
    $identity = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit'), (New-PluriBotTestDeclaration 'live' -Role 'target'), (New-PluriBotTestDeclaration 'here' -Role 'target' -HereOnly $true), (New-PluriBotTestDeclaration 'extra' -Required $false))) -Strict
    $mission = $identity.MissionSha256
    $here = [pscustomobject]@{ Machine = '00000000-0000-0000-0000-000000000001'; Location = 'aaaaaaaaaaaaaaaa'; Path = 'C:\Here'; Error = '' }
    $gate = { param($Records) $state = [pscustomobject]@{ Empty = $false; Armed = $false; MissionEdited = $false; ReplacedMissionHash = $null; Update = $null; Records = [object[]]$Records }; Get-PluriBotArmGate -Identity $identity -Location $here -State $state }
    $passes = @((New-PluriBotTestRecordFixture -Name 'unit' -Mission $mission), (New-PluriBotTestRecordFixture -Name 'live' -Role 'target' -Mission $mission -Location 'bbbbbbbbbbbbbbbb'), (New-PluriBotTestRecordFixture -Name 'here' -Role 'target' -Mission $mission -Location 'aaaaaaaaaaaaaaaa'))
    Assert-PluriBotEqual (& $gate $passes).Kind 'satisfied' 'Matching passes did not satisfy the gate.'
    Assert-PluriBotEqual (& $gate @()).Kind 'not-satisfied' 'No records satisfied the gate.'
    $statuses = { param($Result) [string]::Join(',', @($Result.Tests | ForEach-Object { $_.Test.Name + '=' + $_.Status })) }
    Assert-PluriBotEqual (& $statuses (& $gate @())) 'unit=no-record,live=no-record,here=no-record' 'The optional test was consulted, or a status is wrong.'
    # A dev pass does not count for a target test, a target-only pass from another location does not count, and a stale record is reported.
    $wrong = @((New-PluriBotTestRecordFixture -Name 'unit' -Mission ('f' * 64)), (New-PluriBotTestRecordFixture -Name 'live' -Mission $mission), (New-PluriBotTestRecordFixture -Name 'here' -Role 'target' -Mission $mission -Location 'bbbbbbbbbbbbbbbb'))
    Assert-PluriBotEqual (& $statuses (& $gate $wrong)) 'unit=stale,live=no-record,here=no-record' 'Non-matching records were consulted.'
    # A fail newer than a pass from another location decides a test that is not target-only.
    $newer = $passes + @(New-PluriBotTestRecordFixture -Name 'unit' -Verdict 'fail' -Mission $mission -Time '20261107T110000Z' -Location 'cccccccccccccccc')
    Assert-PluriBotEqual (& $statuses (& $gate $newer)) 'unit=fail,live=pass,here=pass' 'The newest record did not decide.'
    # The newest record decides even when it comes first in line order.
    $earlier = @((New-PluriBotTestRecordFixture -Name 'unit' -Verdict 'fail' -Mission $mission -Time '20261107T110000Z' -Location '0000000000000000'), (New-PluriBotTestRecordFixture -Name 'unit' -Mission $mission -Location 'ffffffffffffffff')) + @($passes[1], $passes[2])
    Assert-PluriBotEqual (& $statuses (& $gate $earlier)) 'unit=fail,live=pass,here=pass' 'The last line decided instead of the newest record.'
    $unknown = [pscustomobject]@{ Machine = ''; Location = ''; Path = ''; Error = 'cannot identify' }
    $state = [pscustomobject]@{ Empty = $false; Armed = $false; MissionEdited = $false; ReplacedMissionHash = $null; Update = $null; Records = [object[]]$passes }
    Assert-PluriBotEqual (& $statuses (Get-PluriBotArmGate -Identity $identity -Location $unknown -State $state)) 'unit=pass,live=pass,here=location-unknown' 'An unknown location satisfied a target-only test.'
    $none = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'extra' -Required $false))) -Strict
    Assert-PluriBotEqual (Get-PluriBotArmGate -Identity $none -Location $here).Kind 'none-required' 'Optional tests alone made the gate require tests.'
}

Invoke-PluriBotCase 'mission tests Arm, the internal arm, the box and Execute honor the Arm gate' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target' -HereOnly $true)) -Scripts @{ 'unit' = 'exit 0' }
    Invoke-PluriBotPackageInteraction -Name 'tests-gate-arm' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotThrows { $null = Set-PluriBotGatedArm -Path $PackagePath } ([InvalidOperationException]) 'The package armed without its required test.' 'The Arm gate is not satisfied: unit (target, here only): no record.'
        Assert-PluriBotTrue ($null -eq (Get-Command Set-PluriBotArmState -ErrorAction SilentlyContinue)) 'A writer that can arm past the Arm gate remains.'
        Assert-PluriBotTrue (-not (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed) 'A refused arm armed the package.'
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) 0 "The required test did not pass: $(Get-PluriBotConsoleText)"
        $null = Set-PluriBotGatedArm -Path $PackagePath
        Assert-PluriBotTrue (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed 'A satisfied gate did not arm the package.'
        # The armed package in another folder, where its test has not passed: Execute refuses before any session work. The session is replaced
        # in this scope, which the call resolves it from, so an Execute that did not refuse would start no host.
        $moved = Join-Path (Join-Path (Split-Path -Parent $Game) 'moved') (Split-Path -Leaf $PackagePath)
        New-Item -ItemType Directory -Force (Split-Path -Parent $moved) | Out-Null
        [IO.File]::Copy($PackagePath, $moved)
        $savedIdentity = $script:PluriBotExecutingIdentity
        $savedMission = Get-Variable -Name PluriBotStartupMissionId -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        $observed = [pscustomobject]@{ Sessions = 0 }
        function Invoke-PluriBotPlainSession { $observed.Sessions++; return 0 }
        try {
            $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $moved
            $script:PluriBotStartupMissionId = 'hello-world'
            Assert-PluriBotEqual (Invoke-PluriBotExecute -Path $moved) $script:PluriBotRefusedExitCode 'Execute ran where its required test has not passed.'
        }
        finally { $script:PluriBotStartupMissionId = $savedMission; $script:PluriBotExecutingIdentity = $savedIdentity }
        Assert-PluriBotEqual $observed.Sessions 0 'A refused Execute started a session.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('the Arm gate is not satisfied at this location: unit (target, here only): no record') "Execute did not say why it refused: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Get-PluriBotPackageIdentityAt $moved).State.Armed 'A refused Execute disarmed the package.'
        # Arm and disarm keep the records.
        $null = Set-PluriBotDisarmed -Path $PackagePath
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 1 'Arming or disarming dropped the record.'
    }
    $updated = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -Updatable
    $pending = New-PluriBotPendingUpdateBytes $updated
    Invoke-PluriBotPackageInteraction -Name 'tests-gate-box' -Bytes $pending -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotThrows { Invoke-PluriBotBoxChoice -Path $PackagePath -Accept $true } ([InvalidOperationException]) 'The box re-armed without the required test.' 'The Arm gate is not satisfied: unit (target): no record.'
        Assert-PluriBotTrue ($null -ne (Get-PluriBotPackageIdentityAt $PackagePath).State.Update) 'A refused re-arm acknowledged the update.'
        Invoke-PluriBotBoxChoice -Path $PackagePath -Accept $false
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ($null -eq $identity.State.Update -and -not $identity.State.Armed) 'Keep disarmed did not acknowledge the update.'
    }
    # The box offers re-arming only when the gate holds, and says why otherwise.
    Invoke-PluriBotPackageInteraction -Name 'tests-gate-box-menu' -Bytes $pending -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Re-arming is not offered: the Arm gate is not satisfied') -and -not $text.Contains('[a] Accept and re-arm')) "The box offered re-arming without the required test: $text"
    }
    # On a satisfied gate the box offers re-arming, and Keep disarmed keeps the records.
    $pendingMission = (Get-PluriBotBootstrapIdentity -Bytes $pending -Strict).MissionSha256
    $satisfied = New-PluriBotPendingUpdateBytes (New-PluriBotPackageVariant -Bytes $updated -State (New-PluriBotRecordStateLines -Records @((New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $pendingMission))))
    Invoke-PluriBotPackageInteraction -Name 'tests-gate-box-satisfied' -Bytes $satisfied -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('k', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Accept and re-arm: the Arm gate is satisfied.') -and $text.Contains('[a] Accept and re-arm')) "The box did not offer re-arming on a satisfied gate: $text"
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ($null -eq $identity.State.Update -and -not $identity.State.Armed) "Keep disarmed did not acknowledge the update, or armed: $text"
        Assert-PluriBotEqual (Get-PluriBotStateRecords $identity.State).Count 1 'Keep disarmed dropped the records.'
    }
}

Invoke-PluriBotCase 'mission tests a failing consulted required record disarms, and other records do not' {
    $tests = @((New-PluriBotTestDeclaration 'unit' -Role 'target'), (New-PluriBotTestDeclaration 'extra' -Required $false -Role 'target'))
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Scripts @{ 'unit' = 'if ($env:PLURI_BOT_TEST_FAIL -ceq "1") { exit 1 }; exit 0'; 'extra' = 'exit 1' }
    Invoke-PluriBotPackageInteraction -Name 'tests-disarm' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        $null = Set-PluriBotGatedArm -Path $PackagePath
        Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('extra')) 1 'The optional test did not fail.'
        Assert-PluriBotTrue (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed 'A failing optional test disarmed the package.'
        # A newer pass from another location stays the consulted record, so a required fail here does not disarm.
        $current = Get-PluriBotPackageIdentityAt $PackagePath
        $newer = (Get-PluriBotStateRecords $current.State) + @(New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $current.MissionSha256 -Time '20991231T000000Z' -Location 'ffffffffffffffff')
        [IO.File]::WriteAllBytes($PackagePath, (Set-PluriBotPackageSections -Bytes ([IO.File]::ReadAllBytes($PackagePath)) -Bodies ([ordered]@{ STATE = (New-PluriBotRecordStateLines -Records $newer -Armed $true) })))
        $prior = $env:PLURI_BOT_TEST_FAIL
        try {
            $env:PLURI_BOT_TEST_FAIL = '1'
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) 1 'The required test did not fail.'
        }
        finally { $env:PLURI_BOT_TEST_FAIL = $prior }
        Assert-PluriBotTrue (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed 'A required fail the gate does not consult disarmed the package.'
        [IO.File]::WriteAllBytes($PackagePath, (Set-PluriBotPackageSections -Bytes ([IO.File]::ReadAllBytes($PackagePath)) -Bodies ([ordered]@{ STATE = (New-PluriBotRecordStateLines -Records (Get-PluriBotStateRecords $current.State) -Armed $true) })))
        $prior = $env:PLURI_BOT_TEST_FAIL
        try {
            $env:PLURI_BOT_TEST_FAIL = '1'
            Assert-PluriBotEqual (Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')) 1 'The required test did not fail.'
        }
        finally { $env:PLURI_BOT_TEST_FAIL = $prior }
        Assert-PluriBotTrue (-not (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed) 'A failing required test did not disarm the package.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('the package is disarmed') 'The disarm was not reported.'
    }
}

Invoke-PluriBotCase 'mission tests the disarm decision reads the records in their written order when times tie' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target'))
    $mission = (Get-PluriBotBootstrapIdentity -Bytes $bytes -Strict).MissionSha256
    $low = @{ Machine = '00000000-0000-0000-0000-000000000001'; Location = '0000000000000001' }
    $high = @{ Machine = 'ffffffff-ffff-ffff-ffff-ffffffffffff'; Location = 'ffffffffffffffff' }
    # Within one time the later line is consulted, so a fail that sorts before the pass leaves the package armed, and one that sorts after it disarms.
    foreach ($order in @(@{ Name = 'fail-first'; Pass = $high; Fail = $low; Disarms = $false }, @{ Name = 'fail-last'; Pass = $low; Fail = $high; Disarms = $true })) {
        $pass = New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $mission -Machine $order.Pass.Machine -Location $order.Pass.Location
        $state = New-PluriBotRecordStateLines -Records @($pass) -Armed $true
        Invoke-PluriBotPackageInteraction -Name ('tests-tie-' + $order.Name) -Bytes (New-PluriBotPackageVariant -Bytes $bytes -State $state) -Action {
            param($PackagePath)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $fail = New-PluriBotTestRecordFixture -Name 'unit' -Verdict 'fail' -Role 'target' -Mission $mission -Machine $order.Fail.Machine -Location $order.Fail.Location
            $location = [pscustomobject]@{ Machine = $order.Fail.Machine; Location = $order.Fail.Location; Path = 'C:\Here'; Error = '' }
            Assert-PluriBotEqual (Add-PluriBotTestRecord -Path $PackagePath -Record $fail -Location $location) $order.Disarms "The disarm decision is wrong for $($order.Name)."
            Assert-PluriBotEqual (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed (-not $order.Disarms) "The written arm state is wrong for $($order.Name)."
        }
    }
}

Invoke-PluriBotCase 'mission tests menu Arm, the internal arm and the internal accept honor required tests' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'tests-gate-items' -Bytes $bytes -Action {
        param($PackagePath)
        $request = { param($Item) $current = $script:PluriBotExecutingIdentity; [pscustomobject]@{ Item = $Item; Expect = [pscustomobject]@{ Version = $current.Version; EngineSha256 = $current.EngineSha256; MissionSha256 = $current.MissionSha256 }; Folder = $null } }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (& $request '--internal-arm')) $script:PluriBotRefusedExitCode 'The internal arm armed without the required test.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Refused: The Arm gate is not satisfied: unit (target): no record.') "The internal arm was refused for another reason: $(Get-PluriBotConsoleText)"
        # With required tests, menu Arm asks nothing: it shows the gate when it does not hold, and arms when it does.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('a', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Arm gate: not satisfied') -and -not $text.Contains('Arm it?') -and -not (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed) "Menu Arm did not refuse with the gate status: $text"
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('a', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        Assert-PluriBotTrue ((-not (Get-PluriBotConsoleText).Contains('Arm it?')) -and (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed) "Menu Arm did not arm on a satisfied gate without asking: $(Get-PluriBotConsoleText)"
        $null = Set-PluriBotDisarmed -Path $PackagePath
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request (& $request '--internal-arm')) 0 "The internal arm refused a satisfied gate: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Get-PluriBotPackageIdentityAt $PackagePath).State.Armed 'The internal arm did not arm on a satisfied gate.'
    }
    $updated = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target')) -Updatable
    $mission = (Get-PluriBotBootstrapIdentity -Bytes $updated -Strict).MissionSha256
    $pass = New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $mission
    foreach ($variant in @(@{ Name = 'unsatisfied'; Records = @(); Code = $script:PluriBotRefusedExitCode; Text = 'Refused: The Arm gate is not satisfied: unit (target): no record.' }, @{ Name = 'satisfied'; Records = @($pass); Code = 0; Text = '' })) {
        $pending = New-PluriBotPendingUpdateBytes (New-PluriBotPackageVariant -Bytes $updated -State (New-PluriBotRecordStateLines -Records $variant.Records))
        Invoke-PluriBotPackageInteraction -Name ('tests-gate-accept-' + $variant.Name) -Bytes $pending -Action {
            param($PackagePath)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $current = $script:PluriBotExecutingIdentity
            $accept = [pscustomobject]@{ Item = '--internal-accept'; Expect = [pscustomobject]@{ Version = $current.Version; EngineSha256 = $current.EngineSha256; MissionSha256 = $current.MissionSha256 }; Folder = $null }
            Assert-PluriBotEqual (Invoke-PluriBotPackageItem -Path $PackagePath -Request $accept) $variant.Code "The internal accept returned the wrong code for the $($variant.Name) gate: $(Get-PluriBotConsoleText)"
            Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains($variant.Text) "The internal accept was refused for another reason: $(Get-PluriBotConsoleText)"
            $after = Get-PluriBotPackageIdentityAt $PackagePath
            Assert-PluriBotEqual $after.State.Armed ($variant.Code -eq 0) "The internal accept left the wrong arm state for the $($variant.Name) gate."
            Assert-PluriBotEqual ($null -eq $after.State.Update) ($variant.Code -eq 0) "The internal accept left the wrong update record for the $($variant.Name) gate."
            Assert-PluriBotEqual (Get-PluriBotStateRecords $after.State).Count $variant.Records.Count "The internal accept changed the records for the $($variant.Name) gate."
        }
    }
}

Invoke-PluriBotCase 'mission tests every mission content write removes the records, and absorb refuses an undeclared test file' {
    $bytes = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'unit' -Role 'target'))
    Invoke-PluriBotPackageInteraction -Name 'tests-mission-writes' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $PackagePath
        Set-PluriBotProjectConfig -Path $PackagePath -Change { param($Project) $Project.ApprovalMode = 'manual' }
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ($identity.Project.ApprovalMode -ceq 'manual' -and $identity.Project.Tests.Count -eq 1) 'Configure dropped the declarations.'
        Assert-PluriBotEqual (Get-PluriBotStateRecords $identity.State).Count 0 'A project edit kept the records.'
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $PackagePath
        $folder = Join-Path $Game 'edited'
        New-Item -ItemType Directory -Force $folder | Out-Null
        $stray = Join-Path $folder 'TEST.stray.ps1'
        [IO.File]::WriteAllText($stray, 'exit 0')
        $before = [IO.File]::ReadAllBytes($PackagePath)
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($stray) -Headless) $script:PluriBotRefusedExitCode 'Absorb took an undeclared test file.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Drop each test file together with the PROJECT.json that declares it') 'Absorb did not say how to add a test.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $before) 'A refused absorb changed the package.'
        $project = Join-Path $folder 'PROJECT.json'
        [IO.File]::WriteAllText($project, '{"mission_id":"hello-world","rerun":false,"tests":[{"name":"unit","required":true,"role":"target","here_only":false},{"name":"stray","required":false,"role":"target","here_only":false}]}')
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($stray, $project) -Headless) 0 "Absorb refused a test file dropped with its declaration: $(Get-PluriBotConsoleText)"
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ($identity.MissionFiles.Contains('TEST.stray.ps1') -and (Get-PluriBotStateRecords $identity.State).Count -eq 0) 'Absorb did not add the test or kept the records.'
        $script:PluriBotExecutingIdentity = $identity
        $ghost = Join-Path $folder 'ghost'
        New-Item -ItemType Directory -Force $ghost | Out-Null
        $declaresGhost = Join-Path $ghost 'PROJECT.json'
        [IO.File]::WriteAllText($declaresGhost, '{"mission_id":"hello-world","rerun":false,"tests":[{"name":"unit","required":true,"role":"target","here_only":false},{"name":"stray","required":false,"role":"target","here_only":false},{"name":"ghost","required":false,"role":"target","here_only":false}]}')
        $before = [IO.File]::ReadAllBytes($PackagePath)
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($declaresGhost) -Headless) $script:PluriBotRefusedExitCode 'Absorb took a declaration without its test file.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('the mission has no TEST.ghost.ps1 for its declared tests.') "Absorb refused the declaration for another reason: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $before) 'A refused absorb changed the package.'
    }
    # Removing a seed is a mission content write too.
    $seed = $script:PackageUtf8.GetBytes('{"schema_version":1,"host":"claude"}' + $script:PackageNewline)
    $seeded = New-PluriBotPackageVariant -Bytes $bytes -Files ([ordered]@{ 'SEED.json' = $seed })
    Invoke-PluriBotPackageInteraction -Name 'tests-seed-write' -Bytes $seeded -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 1 'The seeded package did not record its test.'
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $PackagePath
        Set-PluriBotSeed -Path $PackagePath -Remove
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ((-not $identity.MissionFiles.Contains('SEED.json')) -and (Get-PluriBotStateRecords $identity.State).Count -eq 0) 'Removing the seed kept the records.'
    }
    # Baking a seed is one as well.
    Invoke-PluriBotPackageInteraction -Name 'tests-seed-bake' -Bytes $bytes -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $null = Invoke-PluriBotTestRun -Path $PackagePath -Names @('unit')
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 1 'The package did not record its test before the seed.'
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $PackagePath
        $null = Set-PluriBotMachineField -Field 'host' -Value 'claude'
        Set-PluriBotSeed -Path $PackagePath -Fields @('host')
        $identity = Get-PluriBotPackageIdentityAt $PackagePath
        Assert-PluriBotTrue ($identity.MissionFiles.Contains('SEED.json') -and (Get-PluriBotStateRecords $identity.State).Count -eq 0) 'Baking a seed did not bake it, or kept the records.'
    }
}

Invoke-PluriBotCase 'mission tests a whole-file update carries the records into the new file' {
    $mission = (Get-PluriBotBootstrapIdentity -Bytes $script:CandidateBytes).MissionSha256
    $records = @((New-PluriBotTestRecordFixture -Name 'unit' -Mission $mission))
    $local = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotRecordStateLines -Records $records -Armed $true)) -Strict
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    $updated = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $local -Chosen $script:CandidateIdentity -Trust $trust) -Strict
    Assert-PluriBotTrue (-not $updated.State.Armed -and $null -ne $updated.State.Update) 'The update did not arrive disarmed with its record.'
    Assert-PluriBotEqual (Get-PluriBotStateRecords $updated.State).Count 1 'The update dropped the test records.'
    Assert-PluriBotEqual (Get-PluriBotStateRecords $updated.State)[0].Mission $mission 'The carried record changed.'
}

Invoke-PluriBotCase 'mission tests the header shows the gate and the identifying-data notice' {
    $seed = $script:PackageUtf8.GetBytes('{"schema_version":1,"host":"claude"}' + $script:PackageNewline)
    $declared = @((New-PluriBotTestDeclaration 'unit' -Role 'target'))
    # The record is for this mission, so the gate it shows is satisfied.
    $declaredMission = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotTestedPackageBytes -Tests $declared) -Strict).MissionSha256
    $recorded = New-PluriBotRecordStateLines -Records @((New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission $declaredMission -Label 'BOX|C:\Games\Here'))
    $withRecords = New-PluriBotTestedPackageBytes -Tests $declared -State $recorded
    $variants = [ordered]@{
        'neither' = (New-PluriBotPlainPackageBytes)
        'seed' = (New-PluriBotPackageVariant -Bytes (New-PluriBotPlainPackageBytes) -Files ([ordered]@{ 'SEED.json' = $seed }))
        'records' = $withRecords
        'both' = (New-PluriBotPackageVariant -Bytes $withRecords -Files ([ordered]@{ 'SEED.json' = $seed }))
    }
    # The loop variable must not be called name: Invoke-PluriBotPackageInteraction's Name parameter would shadow it inside the action.
    foreach ($variant in $variants.Keys) {
        Invoke-PluriBotPackageInteraction -Name ('tests-header-' + $variant) -Bytes $variants[$variant] -Action {
            param($PackagePath)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Write-PluriBotHeader -Identity $script:PluriBotExecutingIdentity -Path $PackagePath
            $text = Get-PluriBotConsoleText
            $seedShown = $text.Contains('a seed of machine settings')
            $recordsShown = $text.Contains('test records (computer name, machine id and folder)')
            Assert-PluriBotEqual $seedShown ($variant -cin @('seed', 'both')) "The seed notice is wrong for $variant."
            Assert-PluriBotEqual $recordsShown ($variant -cin @('records', 'both')) "The records notice is wrong for $variant."
            Assert-PluriBotEqual $text.Contains('identifying data') ($variant -cne 'neither') "The identifying-data notice is wrong for $variant."
            Assert-PluriBotEqual $text.Contains('Arm gate') ($variant -cin @('records', 'both')) "The gate status is wrong for $variant."
            if ($variant -ceq 'records') { Assert-PluriBotTrue ($text.Contains('Arm gate: satisfied') -and $text.Contains('Required test unit (target): pass, run ') -and $text.Contains('on BOX in C:\Games\Here')) "The gate lines do not show the passing record: $text" }
        }
    }
}

Invoke-PluriBotCase 'mission tests the header shows the stale record, no record and location unknown lines' {
    $declared = @((New-PluriBotTestDeclaration 'unit' -Role 'target'), (New-PluriBotTestDeclaration 'here' -Role 'target' -HereOnly $true))
    $stale = New-PluriBotRecordStateLines -Records @((New-PluriBotTestRecordFixture -Name 'unit' -Role 'target' -Mission ('f' * 64)))
    Invoke-PluriBotPackageInteraction -Name 'tests-header-statuses' -Bytes (New-PluriBotTestedPackageBytes -Tests $declared -State $stale) -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotHeader -Identity $script:PluriBotExecutingIdentity -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('Arm gate: not satisfied') -and $text.Contains('Required test unit (target): stale record, for another mission, run ') -and $text.Contains('Required test here (target, here only): no record')) "The stale record and no record lines are wrong: $text"
        $saved = $script:PluriBotReadMachineGuid
        try {
            $script:PluriBotReadMachineGuid = { $null }
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Write-PluriBotHeader -Identity $script:PluriBotExecutingIdentity -Path $PackagePath
        }
        finally { $script:PluriBotReadMachineGuid = $saved }
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue $text.Contains('Required test here (target, here only): location unknown: this machine''s id (MachineGuid) is missing or is not a GUID.') "The location unknown line is wrong: $text"
    }
}

Invoke-PluriBotCase 'mission tests the Run tests menu runs the runnable tests and says which are hidden' {
    $tests = @((New-PluriBotTestDeclaration 'unit' -Role 'dev'), (New-PluriBotTestDeclaration 'live' -Required $false -Role 'target'))
    # A state that is not empty, so no new-package box comes first.
    $bytes = New-PluriBotTestedPackageBytes -Tests $tests -Target -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'tests-menu' -Bytes $bytes -Action {
        param($PackagePath)
        # Run tests, then All of these, then leave the menu.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('t', 'Enter', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue $text.Contains('1 declared test runs only at a target location, so it is not offered at this dev location.') "The hidden test was not explained: $text"
        $records = Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State
        Assert-PluriBotTrue ($records.Count -eq 1 -and $records[0].Name -ceq 'unit' -and $records[0].Role -ceq 'dev') 'The menu did not run exactly the dev test.'
    }
    # A test whose name is a lone hyphen can be chosen on its own.
    $hyphen = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration '-' -Required $false -Role 'dev')) -Target -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'tests-menu-hyphen' -Bytes $hyphen -Action {
        param($PackagePath)
        # Run tests, then the first test, then leave the menu.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('t', 'Enter', '1', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $records = Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State
        Assert-PluriBotTrue ($records.Count -eq 1 -and $records[0].Name -ceq '-') "The test named - could not be chosen: $(Get-PluriBotConsoleText)"
    }
    # Past the ninth test the entries have no shortcut, so a typed space moves nothing.
    $ten = @(1..10 | ForEach-Object { New-PluriBotTestDeclaration ('t' + $_) -Required $false -Role 'dev' })
    $many = New-PluriBotTestedPackageBytes -Tests $ten -Target -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'tests-menu-ten' -Bytes $many -Action {
        param($PackagePath)
        # Run tests, a space, then Enter on the still highlighted All of these, then leave the menu.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('t', 'Enter', ' ', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue (-not $text.Contains('[ ]')) "An entry showed a blank shortcut: $text"
        Assert-PluriBotEqual (Get-PluriBotStateRecords (Get-PluriBotPackageIdentityAt $PackagePath).State).Count 10 "A typed space chose a test past the ninth: $text"
    }
    # A location where no declared test runs is explained, not failed.
    $other = New-PluriBotTestedPackageBytes -Tests @((New-PluriBotTestDeclaration 'live' -Required $false -Role 'target')) -Target -State (New-PluriBotRecordStateLines -Records @())
    Invoke-PluriBotPackageInteraction -Name 'tests-menu-none' -Bytes $other -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('t', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue ($text.Contains('1 declared test runs only at a target location') -and $text.Contains('No test runs at this location.')) "The empty runnable set was not explained: $text"
    }
}

Invoke-PluriBotCase 'mission tests status reports the gate and the record count' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'tests-status'
    $status = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotTrue ($status.gate -ceq 'none-required' -and $status.test_records -eq 0) "The DLSS package's gate status is wrong: $($status | ConvertTo-Json -Compress)"
}
