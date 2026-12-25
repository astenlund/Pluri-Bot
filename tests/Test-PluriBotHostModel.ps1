# Loaded by Test-PluriBotEngine.ps1: the cases of the host and model arguments and how they reach the agent.

Invoke-PluriBotCase 'host-model argument parsing and required host' {
    $launch = Resolve-PluriBotLaunchArguments @('--model', 'provider/Custom:Model', '--host', 'codex', 'a custom task')
    Assert-PluriBotEqual $launch.HostValue 'codex' 'Host was lost.'
    Assert-PluriBotEqual $launch.ModelValue 'provider/Custom:Model' 'Model spelling changed.'
    Assert-PluriBotEqual $launch.Mode 'a custom task' 'Task was lost.'
    Assert-PluriBotTrue $launch.ArgumentPresent 'Task presence was lost.'
    $launch = Resolve-PluriBotLaunchArguments @('--host', 'claude', '--prompt-file', 'task.txt')
    Assert-PluriBotEqual $launch.Mode '--prompt-file' 'Prompt-file mode was lost.'
    Assert-PluriBotEqual $launch.Argument1 'task.txt' 'Prompt-file path was lost.'
    $launch = Resolve-PluriBotLaunchArguments @('--host', 'claude')
    Assert-PluriBotTrue (-not $launch.ArgumentPresent) 'Host-only launch became an empty task.'
    $launch = Resolve-PluriBotLaunchArguments @()
    Assert-PluriBotTrue (-not $launch.ArgumentPresent) 'No-argument launch became an empty task.'
    foreach ($refusal in @(
        @('--host requires a value.', @('--host')),
        @('--model requires a value.', @('--model')),
        @('--host requires a value.', @('--host', '')),
        @('--model requires an explicit --host.', @('--model', 'sol')),
        @('--model requires a value.', @('--host', 'codex', '--model')),
        @('--model requires a value.', @('--host', 'codex', '--model', '--host')),
        @('Supply --host only once.', @('--host', 'codex', '--host', 'claude')),
        @('Supply --model only once.', @('--host', 'codex', '--model', 'sol', '--model', 'opus')),
        @('--host and --model are only supported for agent sessions.', @('--host', 'codex', '--dump-payload', 'out')),
        @('--host and --model are only supported for agent sessions.', @('--host', 'codex', '--internal-session-changes')),
        @('--model must contain letters, digits, dots, underscores, colons, slashes, brackets, or hyphens', @('--host', 'codex', '--model', 'bad&value')),
        @('--model must contain letters, digits, dots, underscores, colons, slashes, brackets, or hyphens', @('--host', 'codex', '--model', ('x' * 129)))
    )) {
        $expected, $tokens = $refusal
        Assert-PluriBotThrows { Resolve-PluriBotLaunchArguments $tokens } ([ArgumentException]) "Invalid arguments accepted: $($tokens -join ' ')" $expected
    }
}

Invoke-PluriBotCase 'host-model failure pause recognizes an internal launch that argument parsing refused' {
    # Each launch is refused before the main block learns its mode, so the pause decision reads the raw tokens instead.
    foreach ($refusal in @(
        @('--host and --model are only supported for agent sessions.', @('--host', 'codex', '--internal-session-changes')),
        @('--host and --model are only supported for agent sessions.', @('--host', 'codex', '--dump-payload', 'out')),
        @('--host requires a value.', @('--host', '--internal-status')),
        @('--host requires a value.', @('--host', '', '--internal-status')),
        @('--model requires an explicit --host.', @('--model', 'sol', '--internal-status')),
        @('--model must contain letters, digits, dots, underscores, colons, slashes, brackets, or hyphens', @('--host', 'codex', '--model', 'bad&value', '--internal-status')),
        @('--model requires a value.', @('--model', '--dump-payload', 'out')),
        @('Supply --host only once.', @('--host', 'codex', '--host', 'claude', '--internal-execute', 'token'))
    )) {
        $expected, $tokens = $refusal
        Assert-PluriBotThrows { Resolve-PluriBotLaunchArguments $tokens } ([ArgumentException]) "The launch was not refused: $($tokens -join ' ')" $expected
        Assert-PluriBotTrue (Test-PluriBotInternalLaunch $tokens) "A refused internal launch would pause: $($tokens -join ' ')"
    }
    $accepted = @(
        ,@('--internal-status')
        ,@('--dump-payload', 'out')
        foreach ($item in $script:PluriBotPackageItems) { ,@($item, 'token') }
    )
    Assert-PluriBotEqual $accepted.Count ($script:PluriBotPackageItems.Count + 2) 'The accepted internal launches were not each kept whole.'
    foreach ($tokens in $accepted) {
        Assert-PluriBotTrue (Test-PluriBotInternalLaunch $tokens) "An accepted internal launch would pause: $($tokens -join ' ')"
    }
    foreach ($tokens in @(
        ,@()
        ,@('')
        ,@('--host', 'claude')
        ,@('--host', 'codex', 'a task')
        ,@('--host', '', 'a task')
        ,@('fix --internal-status')
        ,@('--prompt-file', 'task.txt')
        ,@('--host', 'codex', '--model')
        ,@('--model', 'sol', 'a task')
    )) {
        Assert-PluriBotTrue (-not (Test-PluriBotInternalLaunch $tokens)) "An agent launch would not pause: $($tokens -join ' ')"
    }
    $payload = [IO.File]::ReadAllText([IO.Path]::GetFullPath($UpdaterPath))
    Assert-PluriBotTrue $payload.Contains('Invoke-PluriBotFailurePause -Code $processExitCode -InternalMode (Test-PluriBotInternalLaunch $script:PluriBotLaunchTokens) -Suppress $suppressFailurePause') 'The main block does not decide the pause from the launch tokens.'
}

Invoke-PluriBotCase 'host-model precedence preserves model text and process handoff' {
    $names = @(
        'PLURI_BOT_AGENT_HOST', 'PLURI_BOT_CODEX_MODEL', 'PLURI_BOT_CODEX_EFFORT', 'PLURI_BOT_CLAUDE_MODEL', 'PLURI_BOT_CLAUDE_EFFORT',
        'DLSS5_AGENT', 'DLSS5_AGENT_HOST', 'DLSS5_CODEX_MODEL', 'DLSS5_CODEX_EFFORT', 'DLSS5_CLAUDE_MODEL', 'DLSS5_CLAUDE_EFFORT'
    )
    $saved = @{}
    foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    function Resolve-PluriBotAgentCommand {
        param([string]$Value)
        if ($Value -cin @('codex', 'claude')) { return [pscustomobject]@{ Kind = $Value; Command = $Value } }

        return $null
    }
    try {
        # The engine no longer reads the retired DLSS5_AGENT, so an invalid value there must not change the agent it selects.
        $env:DLSS5_AGENT = 'retired-invalid-value'
        $env:PLURI_BOT_AGENT_HOST = 'claude'
        $env:PLURI_BOT_CODEX_MODEL = 'environment-model'
        $env:PLURI_BOT_CLAUDE_MODEL = 'environment-claude'
        $env:PLURI_BOT_CODEX_EFFORT = 'high'
        $env:PLURI_BOT_CLAUDE_EFFORT = 'medium'
        foreach ($model in @('sol', 'gpt-6.1-sol', 'provider/Custom:Model', 'opus[1m]')) {
            $launch = Resolve-PluriBotLaunchArguments @('--host', 'codex', '--model', $model)
            Set-PluriBotLaunchOverrides $launch
            $selected = Select-PluriBotAgent
            Assert-PluriBotEqual $selected.Kind 'codex' 'Host flag did not override the environment.'
            Assert-PluriBotEqual $selected.Model $model 'Model flag was expanded, changed, or ignored.'
            Assert-PluriBotEqual $selected.Effort 'high' 'Host effort configuration was lost.'
            Assert-PluriBotEqual $env:PLURI_BOT_CLAUDE_MODEL 'environment-claude' 'Other host model was changed.'
            # Startup re-execution invokes the wrapper without flags and inherits process environment.
            Set-PluriBotLaunchOverrides (Resolve-PluriBotLaunchArguments @())
            Assert-PluriBotEqual (Select-PluriBotAgent).Model $model 'Flag choice was lost on argument-free handoff.'
        }
        $env:PLURI_BOT_CLAUDE_MODEL = 'opus[1m]'
        Set-PluriBotLaunchOverrides (Resolve-PluriBotLaunchArguments @('--host', 'claude'))
        Assert-PluriBotEqual (Select-PluriBotAgent).Model 'opus[1m]' 'Bracketed environment model was rejected.'
        $env:PLURI_BOT_CLAUDE_MODEL = 'environment-claude'
        Assert-PluriBotEqual (Select-PluriBotAgent).Model 'environment-claude' 'Host-only launch discarded its environment model.'
        Assert-PluriBotThrows { Set-PluriBotLaunchOverrides (Resolve-PluriBotLaunchArguments @('--host', 'missing')) } ([ArgumentException]) 'Unavailable host was accepted.' '--host must name an installed codex or claude command, or its absolute path.'
        # A legacy parent's environment leaves the host unset and both hosts on their defaults.
        $env:PLURI_BOT_AGENT_HOST = $null
        $env:PLURI_BOT_CODEX_MODEL = $null
        $env:PLURI_BOT_CODEX_EFFORT = $null
        $env:PLURI_BOT_CLAUDE_MODEL = $null
        $env:PLURI_BOT_CLAUDE_EFFORT = $null
        $env:DLSS5_AGENT_HOST = 'codex'
        $env:DLSS5_CODEX_MODEL = 'legacy-codex-model'
        $env:DLSS5_CODEX_EFFORT = 'low'
        $env:DLSS5_CLAUDE_MODEL = 'legacy-claude-model'
        $env:DLSS5_CLAUDE_EFFORT = 'low'
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'host-model-legacy-handoff\localappdata') -Action {
            $launch = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotEqual $launch.Agent $null 'The legacy host variable selected an agent.'
            foreach ($kind in @('codex', 'claude')) {
                $configuration = Get-PluriBotModelConfiguration -Kind $kind -Machine $launch.Machine
                Assert-PluriBotEqual $configuration.Model '' "The legacy model variable was read for $kind."
                Assert-PluriBotEqual $configuration.Effort 'medium' "The legacy effort variable was read for $kind."
            }
        }
    }
    finally {
        foreach ($name in $names) { Set-Item -LiteralPath "Env:$name" -Value $saved[$name] }
    }
}

Invoke-PluriBotCase 'host-model omitted model delegates to each host' {
    $savedAgent = $script:PluriBotSelectedAgent
    $names = @('PLURI_BOT_CODEX_MODEL', 'PLURI_BOT_CLAUDE_MODEL')
    $saved = @{}
    foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        foreach ($name in $names) { Set-Item -LiteralPath "Env:$name" -Value $null }
        foreach ($kind in @('codex', 'claude')) {
            $configuration = Get-PluriBotModelConfiguration $kind
            Assert-PluriBotEqual $configuration.Model '' 'A model was pinned despite absent configuration.'
            $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = $kind; Model = $configuration.Model; Effort = $configuration.Effort }
            $prefix = @(Get-PluriBotAgentPrefixArguments -Agent $kind -GameDirectory 'game' -MachineDirectory 'machine')
            Assert-PluriBotTrue ($prefix -cnotcontains '--model') 'Default-model launch forced --model.'
            Assert-PluriBotTrue ($prefix -cnotcontains '--fallback-model') 'Default-model launch forced a fallback model.'
            Assert-PluriBotTrue (@($prefix | Where-Object { $null -eq $_ -or $_.Length -eq 0 }).Count -eq 0) 'Prefix contains an empty argument.'
        }
    }
    finally {
        $script:PluriBotSelectedAgent = $savedAgent
        foreach ($name in $names) { Set-Item -LiteralPath "Env:$name" -Value $saved[$name] }
    }
}

Invoke-PluriBotCase 'host-model wrapper transports flags with prompt-file and renamed host variable' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'host-model-wrapper' -StubBody @('echo %~3 %~4>"%PLURI_BOT_TEST_MODEL_OUTPUT%"', 'exit /b 0')
    $null = Set-PluriBotFixtureArmed $fixture
    $outputPath = Join-Path $fixture.Root 'model.txt'
    $promptFile = Join-Path $fixture.Root 'task.txt'
    [IO.File]::WriteAllText($promptFile, 'Report the launcher version only.', [Text.UTF8Encoding]::new($false))
    $environment = @{
        LOCALAPPDATA = $fixture.LocalAppData
        PLURI_BOT_AGENT_HOST = 'missing'
        PLURI_BOT_CLAUDE_MODEL = 'environment-model'
        PLURI_BOT_TEST_MODEL_OUTPUT = $outputPath
        HTTPS_PROXY = 'http://127.0.0.1:9'
        HTTP_PROXY = 'http://127.0.0.1:9'
        NO_PROXY = ''
    }
    $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--host', $fixture.Stub, '--model', 'opus[1m]', '--prompt-file', $promptFile) -WorkingDirectory $fixture.Game -Environment $environment
    Assert-PluriBotEqual $process.ExitCode 0 "Flag launch failed: $($process.StandardError) $($process.StandardOutput)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($outputPath).Trim()) '--model opus[1m]' 'Wrapper did not pass the model unchanged.'
    $environment['PLURI_BOT_AGENT_HOST'] = $fixture.Stub
    $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--prompt-file', $promptFile) -WorkingDirectory $fixture.Game -Environment $environment
    Assert-PluriBotEqual $process.ExitCode 0 "Renamed environment host failed: $($process.StandardError)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($outputPath).Trim()) '--model environment-model' 'Environment model was lost.'
    $environment['PLURI_BOT_CLAUDE_MODEL'] = ''
    $process = Invoke-PluriBotPackageProcess -Package $fixture.Updater -Arguments @('--host', $fixture.Stub, 'Report the launcher version only.') -WorkingDirectory $fixture.Game -Environment $environment
    Assert-PluriBotEqual $process.ExitCode 0 "Host-only launch failed: $($process.StandardError)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($outputPath).Trim()) '--effort medium' 'Host-only launch did not omit the model argument.'
}

Invoke-PluriBotCase 'host-model wrapper rejects model without explicit host' {
    $root = Join-Path $script:ScratchRoot 'host-model-reject'
    $store = New-PluriBotTestStore $root
    $process = Invoke-PluriBotPackageProcess -Package $UpdaterPath -Arguments @('--model', 'sol') -WorkingDirectory $root -Environment @{ LOCALAPPDATA = $root; PLURI_BOT_AGENT_HOST = 'codex' }
    Assert-PluriBotEqual $process.ExitCode 4 'Missing host did not fail.'
    Assert-PluriBotTrue $process.StandardError.Contains('--model requires an explicit --host') 'Missing host diagnostic was lost.'
    Assert-PluriBotTestStoreUntouched $store 'Invalid flags created machine state.'
}
