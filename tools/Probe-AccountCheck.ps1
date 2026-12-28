param([string]$Engine = (Join-Path $PSScriptRoot '..\build\engine.cmd'))
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Live probe of the account check, run before an engine release, because the release suite uses only a stub Claude Code. It asks the
# installed Claude Code which account is signed in, and the engine's own check must accept that account, directly and through a .cmd file.
# It asks the user nothing and stores nothing. The exit code is 0 after a pass, 1 after a failure and 2 when the probe could not run.
$Engine = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Engine)
. ([scriptblock]::Create((& (Join-Path $PSScriptRoot 'Get-PayloadDefinitions.ps1') -Path $Engine))) -SelfPath $Engine
if (-not (Test-PluriBotEngineFormFile -Path $Engine)) { throw "This is not an engine file as tools/Join-Engine.ps1 writes it: $Engine" }
"engine sha256 $([Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Engine))))"

$agent = Resolve-PluriBotAgentCommand 'claude'
if ($null -eq $agent) { 'NOT RUN: the engine finds no Claude Code on the PATH.'; exit 2 }
try { $answer = Invoke-PluriBotBoundedCapture -FilePath $agent.Command -Arguments @('auth', 'status', '--json') -TimeoutMilliseconds 30000 -NoInput }
catch { "NOT RUN: Claude Code cannot be started: $($_.Exception.Message)"; exit 2 }
if ($answer.TimedOut) { 'NOT RUN: Claude Code does not answer within 30 seconds.'; exit 2 }
try { $fields = ConvertFrom-Json -InputObject $answer.Output -AsHashtable }
catch { $fields = $null }
# A Claude Code that no longer knows the command ends with an error and no output. A signed-out one still answers with JSON.
if ($fields -isnot [Collections.IDictionary]) { "FAILED: claude auth status ends with exit code $($answer.ExitCode) and without the JSON object that the engine needs."; exit 1 }
if ($fields['loggedIn'] -eq $false) { 'NOT RUN: Claude Code is not signed in.'; exit 2 }
if ($fields['email'] -isnot [string]) {
    # Only the sign-in method claude.ai promises an account.
    if ($fields['authMethod'] -is [string] -and $fields['authMethod'] -cne 'claude.ai') { 'NOT RUN: Claude Code is signed in without an account, such as by an API key.'; exit 2 }
    'FAILED: claude auth status names no email, which the engine needs.'
    exit 1
}

$shim = Join-Path ([IO.Path]::GetTempPath()) ('pluri-bot-probe-' + [Guid]::NewGuid().ToString('N') + '.cmd')
$failures = @()
try {
    # The path comes from a variable, because cmd reads the text of a batch file in a code page that may lack a letter of the path.
    $env:PLURI_BOT_PROBE_HOST = $agent.Command
    [IO.File]::WriteAllText($shim, "@echo off`r`n`"%PLURI_BOT_PROBE_HOST%`" %*`r`n", [Text.ASCIIEncoding]::new())
    $routes = [ordered]@{ 'directly' = $agent.Command; 'through a .cmd file' = $shim }
    $failures = @(foreach ($route in $routes.Keys) {
        try { Assert-PluriBotClaudeAccount -Command $routes[$route] -Account $fields['email'] -Source 'probe' }
        catch { "FAILED ${route}: $($_.Exception.Message.Replace($fields['email'], '(address)'))" }
    })
}
finally {
    $env:PLURI_BOT_PROBE_HOST = $null
    Remove-Item -LiteralPath $shim -Force -ErrorAction Ignore
}
if ($failures.Count -gt 0) { $failures; exit 1 }
'PASSED: the engine accepts the account that is signed in to Claude Code.'
