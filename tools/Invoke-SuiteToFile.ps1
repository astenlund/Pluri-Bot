param(
    [Parameter(Mandatory=$true)][string]$UpdaterPath,
    [Parameter(Mandatory=$true)][string]$OutputPath,
    [string]$Suite = (Join-Path $PSScriptRoot '..\tests\Test-PluriBotSuite.ps1'),
    [int]$Workers = 0,
    [int]$Minutes = 0
)

# A prompt for input fails instead of waiting forever on the hidden desktop. When the output file cannot be opened, the
# wrapper does not start the suite and exits 1 rather than 0: a suite that never ran must not read as a pass. Nobody sees
# this console, so the exit code is the only signal. Out-File writes the output, because a redirection operator would take
# brackets in the path as a wildcard.
$global:LASTEXITCODE = $null
# The suite gets each limit only when the caller names it, because another suite may not take these parameters.
$limits = @(if ($Workers -gt 0) { '-Workers', $Workers }) + @(if ($Minutes -gt 0) { '-Minutes', $Minutes })
try {
    $OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
    [IO.File]::WriteAllText($OutputPath, '')
    & pwsh -NoProfile -NonInteractive -File $Suite -UpdaterPath $UpdaterPath @limits *>&1 | Out-File -LiteralPath $OutputPath -ErrorAction Stop
}
catch { exit 1 }
if ($null -eq $global:LASTEXITCODE) { exit 1 }
exit $LASTEXITCODE
