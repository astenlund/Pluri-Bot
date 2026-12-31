# Loaded by Test-PluriBotEngine.ps1: the cases of the line-ending repair.

$script:LineEndingNotice = 'had LF line endings'


function Get-PluriBotTestOccurrences {
    param([Parameter(Mandatory=$true)][AllowEmptyString()][string]$Text, [Parameter(Mandatory=$true)][string]$Value)

    return $Text.Split($Value).Length - 1
}

function Assert-PluriBotNoReplacementLeftovers {
    param([Parameter(Mandatory=$true)][string]$Directory)

    $leftovers = @(Get-ChildItem -LiteralPath $Directory -Force -File | Where-Object { $_.Name.StartsWith('.DLSS5-Bot.cmd.', [StringComparison]::Ordinal) -or $_.Name -ceq 'DLSS5-Bot.cmd.bkp' })
    Assert-PluriBotEqual $leftovers.Count 0 "The repair left files behind: $(@($leftovers | ForEach-Object Name) -join ', ')"
}

function Assert-PluriBotRefusedAsDamaged {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][byte[]]$Bytes, [Parameter(Mandatory=$true)][string]$Label, [string]$Remedy = '.bkp or download the published file again.')

    [IO.File]::WriteAllBytes($Fixture.Updater, $Bytes)
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $Fixture -Arguments @('check the settings')
    Assert-PluriBotEqual $process.ExitCode 4 "The $Label copy ran: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue ($process.StandardError.Contains('This DLSS5-Bot.cmd is damaged') -and -not $process.StandardOutput.Contains($script:LineEndingNotice)) "The $Label copy was not refused as damaged: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue $process.StandardError.Contains($Remedy) "The refusal of the $Label copy names another remedy: $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($Fixture.Updater)) -Right $Bytes) "The $Label copy was changed."
}

Invoke-PluriBotCase 'line endings an LF copy is rewritten to CRLF in place and relaunches itself with its task' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-lf' -StubBody @('if not defined PLURI_BOT_TEST_PROMPT_CAPTURE_PATH exit /b 0', 'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul', 'exit /b 0')
    $null = Set-PluriBotFixtureArmed $fixture
    $armed = [IO.File]::ReadAllBytes($fixture.Updater)
    [IO.File]::WriteAllBytes($fixture.Updater, (ConvertTo-PluriBotTestLfBytes $armed))
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings') -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
    Assert-PluriBotEqual $process.ExitCode 0 "The repaired copy did not run its task: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotEqual (Get-PluriBotTestOccurrences -Text $process.StandardOutput -Value $script:LineEndingNotice) 1 "The repair was not reported exactly once: $($process.StandardOutput)"
    Assert-PluriBotTrue $process.StandardOutput.Contains('starting it again') "The notice did not say the copy starts again: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $capture) 'The relaunched copy did not start the agent session.'
    Assert-PluriBotTrue ([IO.File]::ReadAllText($capture, [Text.UTF8Encoding]::new($false, $true)).Contains('check the settings')) 'The relaunched session did not carry the task text.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $armed) 'The repaired copy is not the exact CRLF package.'
    Assert-PluriBotNoReplacementLeftovers $fixture.Game
    # A later launch of the repaired copy starts directly, with no second repair.
    Remove-Item -LiteralPath $capture
    $rerun = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings') -Environment @{ PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
    Assert-PluriBotEqual $rerun.ExitCode 0 "The repaired copy did not run on a later launch: $($rerun.StandardOutput) $($rerun.StandardError)"
    Assert-PluriBotTrue (-not ($rerun.StandardOutput + $rerun.StandardError).Contains($script:LineEndingNotice) -and (Test-Path -LiteralPath $capture)) "The later launch did not start directly: $($rerun.StandardOutput) $($rerun.StandardError)"
}

Invoke-PluriBotCase 'line endings an LF copy launched without arguments relaunches with none and reaches the no-argument handling' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-no-arguments'
    $published = [IO.File]::ReadAllBytes($fixture.Updater)
    [IO.File]::WriteAllBytes($fixture.Updater, (ConvertTo-PluriBotTestLfBytes $published))
    # Redirected input makes the launch non-interactive, so the relaunched copy refuses to open its menu instead of waiting for keys.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments ([string[]]@())
    Assert-PluriBotProcessRefused $process 2 'The relaunched copy did not reach the non-interactive no-argument refusal.' 'DLSS5-Bot opens a menu and needs an interactive console.'
    Assert-PluriBotEqual (Get-PluriBotTestOccurrences -Text $process.StandardOutput -Value $script:LineEndingNotice) 1 "The repair was not reported exactly once: $($process.StandardOutput)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $published) 'The repaired copy is not the exact CRLF package.'
}

Invoke-PluriBotCase 'line endings a relaunched repair child that still runs from LF stops instead of repairing again' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-loop-guard'
    $lf = ConvertTo-PluriBotTestLfBytes ([IO.File]::ReadAllBytes($fixture.Updater))
    [IO.File]::WriteAllBytes($fixture.Updater, $lf)
    # The marker a repair relaunch sets, on a launch that still runs from LF bytes, as when the file reverted before the child started.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings') -Environment @{ PLURI_BOT_REEXEC_REPAIR = '1' }
    Assert-PluriBotEqual $process.ExitCode 4 "The repair child did not stop: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue ($process.StandardError.Contains('The line-ending repair did not hold') -and -not $process.StandardOutput.Contains($script:LineEndingNotice)) "The repair child did not report the failed repair: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $lf) 'The repair child rewrote the copy.'
}

Invoke-PluriBotCase 'line endings an LF package that replaced an updated one does not take over its task' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-update-child'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    $lf = ConvertTo-PluriBotTestLfBytes ([IO.File]::ReadAllBytes($fixture.Updater))
    [IO.File]::WriteAllBytes($fixture.Updater, $lf)
    # What an update hands to the package that it starts again. The update wrote CRLF line endings.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @() -Environment @{
        PLURI_BOT_REEXEC_FROM_ENGINE = 'a' * 64
        PLURI_BOT_REEXEC_TO_ENGINE = $identity.EngineSha256
        PLURI_BOT_REEXEC_CHILD = '1'
        PLURI_BOT_REEXEC_MISSION = $identity.MissionId
        PLURI_BOT_REEXEC_ARGS = (ConvertTo-PluriBotReexecArguments @('check the settings'))
    }
    Assert-PluriBotTrue ($process.ExitCode -eq 4 -and $process.StandardError.Contains('was replaced after its update') -and -not $process.StandardOutput.Contains($script:LineEndingNotice)) "The replaced package took over the task: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $lf) 'The refused package was rewritten.'
}

Invoke-PluriBotCase 'line endings a package that replaced the repaired one does not take over its task' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-repair-replaced' -StubBody @('copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul', 'exit /b 0')
    $null = Set-PluriBotFixtureArmed $fixture
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    # What a repair hands to the package that it starts again: once for the package that it repaired, and once for another one.
    foreach ($row in @(@{ Package = Get-PluriBotPackageKey $identity; Refused = $false }, @{ Package = $identity.EngineSha256 + ':' + ('b' * 64); Refused = $true })) {
        $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @() -Environment @{
            PLURI_BOT_REEXEC_REPAIR = '1'
            PLURI_BOT_REEXEC_PACKAGE = $row.Package
            PLURI_BOT_REEXEC_ARGS = (ConvertTo-PluriBotReexecArguments @('check the settings'))
            PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture
        }
        $output = "$($process.StandardOutput) $($process.StandardError)"
        if ($row.Refused) { Assert-PluriBotTrue ($process.ExitCode -eq 4 -and $process.StandardError.Contains('was replaced after its line endings were repaired') -and -not (Test-Path -LiteralPath $capture)) "Another package took over the task: $output" }
        else {
            Assert-PluriBotTrue ($process.ExitCode -eq 0 -and (Test-Path -LiteralPath $capture)) "The repaired package did not run its own task: $output"
            Remove-Item -LiteralPath $capture
        }
    }
}

Invoke-PluriBotCase 'line endings mixed endings, a doubled final newline and a BOM stay damage and leave the copy unchanged' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-damaged'
    $lf = ConvertTo-PluriBotTestLfBytes ([IO.File]::ReadAllBytes($fixture.Updater))
    $first = [Array]::IndexOf($lf, [byte]10)
    Assert-PluriBotRefusedAsDamaged -Fixture $fixture -Bytes ([byte[]]($lf[0..($first - 1)] + [byte[]]@(13) + $lf[$first..($lf.Length - 1)])) -Label 'mixed'
    Assert-PluriBotRefusedAsDamaged -Fixture $fixture -Bytes ([byte[]]($lf + [byte[]]@(10))) -Label 'doubled'
    Assert-PluriBotRefusedAsDamaged -Fixture $fixture -Bytes ([byte[]]([byte[]]@(239, 187, 191) + $lf)) -Label 'BOM'
}

Invoke-PluriBotCase 'line endings an LF shared AppData copy is never repaired and stays damage' {
    $localAppData = Join-Path (Join-Path $script:ScratchRoot 'line-endings-slot') 'localappdata'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-slot' -GameDirectory (Join-Path $localAppData 'Pluri-Bot')
    # The shared copy never gets a backup, so its refusal names none.
    Assert-PluriBotRefusedAsDamaged -Fixture $fixture -Bytes (ConvertTo-PluriBotTestLfBytes ([IO.File]::ReadAllBytes($fixture.Updater))) -Label 'shared LF' -Remedy ' Download the published file again.'
}

Invoke-PluriBotCase 'line endings an LF local engine copy this machine never adopted is refused before the repair writes it' {
    # A local engine copy moved here through a Git checkout without CRLF conversion; this machine holds no local-engine record for it.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-local-unadopted'
    $lf = ConvertTo-PluriBotTestLfBytes (New-PluriBotLocalEngineBytes ([IO.File]::ReadAllBytes($fixture.Updater)))
    [IO.File]::WriteAllBytes($fixture.Updater, $lf)
    # The refusal comes before the repair takes its guards, so neither the bootstrap lock nor a guard record is created.
    $shared = @((Join-Path $fixture.MachineDirectory '.bootstrap.lock'), (Join-Path $fixture.MachineDirectory 'guards'))
    $before = @($shared | Where-Object { Test-Path -LiteralPath $_ })
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')
    Assert-PluriBotEqual $process.ExitCode 4 "The unadopted LF copy ran: $($process.StandardOutput) $($process.StandardError)"
    $created = @($shared | Where-Object { (Test-Path -LiteralPath $_) -and $_ -notin $before })
    Assert-PluriBotEqual $created.Count 0 "The refusal of the unadopted LF copy created shared state: $($created -join ', ')"
    Assert-PluriBotTrue ($process.StandardError.Contains($script:PluriBotLocalEngineUnadoptedMessage) -and -not $process.StandardOutput.Contains($script:LineEndingNotice)) "The unadopted LF copy was not refused with the adoption message before its repair: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $lf) 'The refusal rewrote the unadopted LF copy.'
    Assert-PluriBotNoReplacementLeftovers $fixture.Game
}

Invoke-PluriBotCase 'line endings an LF copy under another name than its mission declares is told to rename itself before the repair writes it' {
    # A Git checkout without CRLF conversion of a copy kept under its old name; startup would refuse it under that name with nothing written.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'line-endings-misnamed'
    $lf = ConvertTo-PluriBotTestLfBytes ([IO.File]::ReadAllBytes($fixture.Updater))
    $misnamed = Join-Path $fixture.Game 'DLSS5-ADDER.cmd'
    Remove-Item -LiteralPath $fixture.Updater
    [IO.File]::WriteAllBytes($misnamed, $lf)
    $fixture.Updater = $misnamed
    $shared = @((Join-Path $fixture.MachineDirectory '.bootstrap.lock'), (Join-Path $fixture.MachineDirectory 'guards'))
    $before = @($shared | Where-Object { Test-Path -LiteralPath $_ })
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')
    Assert-PluriBotEqual $process.ExitCode 4 "The misnamed LF copy ran: $($process.StandardOutput) $($process.StandardError)"
    $created = @($shared | Where-Object { (Test-Path -LiteralPath $_) -and $_ -notin $before })
    Assert-PluriBotEqual $created.Count 0 "The refusal of the misnamed LF copy created shared state: $($created -join ', ')"
    Assert-PluriBotTrue ($process.StandardError.Contains('Rename DLSS5-ADDER.cmd to DLSS5-Bot.cmd') -and -not $process.StandardOutput.Contains($script:LineEndingNotice)) "The misnamed LF copy was not told to rename itself before its repair: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($misnamed)) -Right $lf) 'The refusal rewrote the misnamed LF copy.'
    Assert-PluriBotNoReplacementLeftovers $fixture.Game
}

function New-PluriBotTrackedLfFixture {
    param([Parameter(Mandatory=$true)][string]$Name, [switch]$Trusted)

    # A game folder whose Git repository holds the package with LF endings, as a checkout without CRLF conversion leaves it. A trusted
    # machine has run this version before, as an installed shared copy guarantees; an untrusted one has no
    # trust for it at all, not even the release record an install writes.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name $Name -NoReleaseRecord:(-not $Trusted)
    if ($Trusted) { $null = Get-PluriBotLaunchStatus $fixture }
    $fixture | Add-Member -NotePropertyName Published -NotePropertyValue ([IO.File]::ReadAllBytes($fixture.Updater))
    [IO.File]::WriteAllBytes($fixture.Updater, (ConvertTo-PluriBotTestLfBytes $fixture.Published))
    foreach ($arguments in @(@('init', '--quiet'), @('config', 'core.autocrlf', 'false'), @('config', 'user.name', 'DLSS5 Tests'), @('config', 'user.email', 'test@example.invalid'))) { [void](Invoke-PluriBotGit -Repository $fixture.Game @arguments) }
    [void](Invoke-PluriBotGit -Repository $fixture.Game add -- 'DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit --quiet -m 'test: track the LF copy')

    return $fixture
}

function Assert-PluriBotTrackedRepair {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)]$Process)

    Assert-PluriBotTrue ($Process.StandardOutput.Contains($script:LineEndingNotice) -and $Process.StandardOutput.Contains('commit that change')) "The repair of the tracked copy was not reported with its Git advice: $($Process.StandardOutput)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($Fixture.Updater)) -Right $Fixture.Published) 'The tracked copy is not the exact CRLF package.'
    $status = @(& git -C $Fixture.Game status --porcelain -- 'DLSS5-Bot.cmd')
    Assert-PluriBotTrue ($status.Count -eq 1 -and $status[0] -ceq ' M DLSS5-Bot.cmd') "Git does not see the repair as a plain modification: $($status -join ' | ')"
}

Invoke-PluriBotCase 'line endings a Git-tracked LF copy on a machine that trusts its version is repaired and its relaunch passes the Git check' {
    $fixture = New-PluriBotTrackedLfFixture -Name 'line-endings-tracked' -Trusted
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')
    Assert-PluriBotTrackedRepair -Fixture $fixture -Process $process
    Assert-PluriBotProcessRefused $process 8 'The tracked copy relaunched after its repair did not reach the disarmed task refusal.' 'Execute refused: The package is disarmed.'
}

Invoke-PluriBotCase 'line endings a Git-tracked LF copy on a machine new to its version is refused by the Git check until the repair is committed' {
    $fixture = New-PluriBotTrackedLfFixture -Name 'line-endings-tracked-new'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')
    Assert-PluriBotTrackedRepair -Fixture $fixture -Process $process
    Assert-PluriBotTrue ($process.ExitCode -ne 0 -and ($process.StandardOutput + $process.StandardError).Contains('Updater Git state blocks replacement')) "The relaunch of the uncommitted repair on a new machine was not refused by the Git check: exit $($process.ExitCode) $($process.StandardOutput) $($process.StandardError)"
    [void](Invoke-PluriBotGit -Repository $fixture.Game commit --quiet -am 'test: commit the CRLF repair')
    # Committed, the copy passes the Git check while the machine still has no trust for it, so the launch gets as far as the trust question,
    # which a redirected launch cannot ask.
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')) 4 'The committed copy did not reach the trust question.' 'Trusting this package''s engine was declined.'
    # With the release verified on this machine, it reaches the disarmed refusal.
    Add-PluriBotStoreReleaseRecord -MachineDirectory $fixture.MachineDirectory -PackagePath $UpdaterPath
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check the settings')) 8 'The tracked copy did not reach the disarmed task refusal after its commit.' 'Execute refused: The package is disarmed.'
}
