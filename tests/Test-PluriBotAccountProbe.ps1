# Loaded by Test-PluriBotEngine.ps1: the case of the live probe of the account check. The probe runs here against a stub Claude Code, which
# shows that the probe works and not that the real Claude Code passes it.

Invoke-PluriBotCase 'account probe passes when the engine accepts the signed-in account, fails when it does not, and says when it could not run' {
    $folder = Join-Path $script:ScratchRoot 'account-probe'
    $address = 'probe@example.test'
    $signedIn = 'echo {"loggedIn":true,"email":"' + $address + '"}'
    $probe = {
        param([string]$Name, [string]$Body, [string]$Engine = $EnginePath)
        # The PATH holds no other Claude Code than the stub.
        $hosts = Join-Path $folder $Name
        $null = New-Item -ItemType Directory -Force $hosts
        if ($Body.Length -gt 0) { [IO.File]::WriteAllText((Join-Path $hosts 'claude.cmd'), "@echo off`r`n$Body`r`n", [Text.ASCIIEncoding]::new()) }
        $pwsh = (Get-Process -Id $PID).Path
        $path = $hosts + ';' + (Split-Path -Parent $pwsh) + ';' + (Join-Path $env:SystemRoot 'System32')

        return Invoke-PluriBotProcessWithInput -FilePath $pwsh -Arguments @('-NoProfile', '-File', (Join-Path $PSScriptRoot '..\tools\Probe-AccountCheck.ps1'), '-Engine', $Engine) -InputLines @() -Environment @{ PATH = $path }
    }
    $expect = {
        param([object]$Run, [int]$ExitCode, [string]$Text)
        Assert-PluriBotEqual $Run.ExitCode $ExitCode "The probe ended with another exit code: $($Run.StandardOutput) $($Run.StandardError)"
        Assert-PluriBotTrue $Run.StandardOutput.Contains($Text) "The probe did not print [$Text]: $($Run.StandardOutput)"
        Assert-PluriBotTrue (-not $Run.StandardOutput.Contains($address)) "The probe printed the address: $($Run.StandardOutput)"
    }

    $passed = & $probe 'signed-in' $signedIn
    & $expect $passed 0 'PASSED: '
    Assert-PluriBotTrue $passed.StandardOutput.Contains('engine sha256 ' + $script:CandidateIdentity.EngineSha256) "The probe did not name the engine: $($passed.StandardOutput)"
    & $expect (& $probe ('folder-' + [char]0x0142) $signedIn) 0 'PASSED: '

    # The first answer goes to the probe, and every later one goes to the engine.
    $later = 'if exist "%~dp0asked" exit /b 7' + "`r`n" + 'echo asked>"%~dp0asked"' + "`r`n" + $signedIn
    $failed = & $probe 'fails-for-engine' $later
    & $expect $failed 1 'FAILED directly: '
    & $expect $failed 1 'signed in as (address), but claude auth status failed with exit code 7'
    # The second question of the engine, and so the third answer, belongs to the .cmd file.
    $last = 'if exist "%~dp0twice" exit /b 7' + "`r`n" + 'if exist "%~dp0asked" echo asked>"%~dp0twice"' + "`r`n" + 'echo asked>"%~dp0asked"' + "`r`n" + $signedIn
    $batch = & $probe 'fails-through-cmd' $last
    & $expect $batch 1 'FAILED through a .cmd file: '
    Assert-PluriBotTrue (-not $batch.StandardOutput.Contains('FAILED directly')) "The first route failed too: $($batch.StandardOutput)"
    & $expect (& $probe 'no-json' 'echo signed in') 1 'FAILED: claude auth status ends with exit code 0 and without the JSON object'
    # This is how Claude Code answers a command or an option that it does not know.
    & $expect (& $probe 'unknown-command' ("echo error: unknown option '--json'>&2" + "`r`n" + 'exit /b 1')) 1 'FAILED: claude auth status ends with exit code 1 and without the JSON object'
    & $expect (& $probe 'no-email' 'echo {"loggedIn":true,"authMethod":"claude.ai"}') 1 'FAILED: claude auth status names no email'

    & $expect (& $probe 'signed-out' ('echo {"loggedIn":false}' + "`r`n" + 'exit /b 1')) 2 'NOT RUN: Claude Code is not signed in.'
    & $expect (& $probe 'api-key' 'echo {"loggedIn":true,"authMethod":"api_key"}') 2 'NOT RUN: Claude Code is signed in without an account'
    & $expect (& $probe 'hanging' 'ping -n 60 127.0.0.1 >nul') 2 'NOT RUN: Claude Code does not answer within 30 seconds.'
    & $expect (& $probe 'missing' '') 2 'NOT RUN: the engine finds no Claude Code on the PATH.'

    $package = & $probe 'package' $signedIn -Engine $UpdaterPath
    Assert-PluriBotTrue ($package.ExitCode -eq 1 -and (ConvertTo-PluriBotUnwrappedText $package.StandardError).Contains('This is not an engine file')) "The probe took a package for an engine file: $($package.StandardOutput) $($package.StandardError)"
}
