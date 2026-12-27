# Cases of the engine suite, which Test-PluriBotEngine.ps1 loads: how the batch wrapper finds PowerShell 7 and offers to install it. Every
# launch gets a PATH, a Program Files folder and a LocalAppData folder that hold no PowerShell 7, and a stub WinGet, so no case reaches
# the real WinGet or changes what is installed on the machine.
$script:OfferQuestion = 'Install PowerShell 7? Type yes or no: '
$script:OfferPage = 'https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows'
$script:OfferAbsent = '-1978335212'
$script:OfferSource = '{"Arg":"https://cdn.winget.microsoft.com/cache","Data":"Microsoft.Winget.Source_8wekyb3d8bbwe","Name":"winget","Type":"Microsoft.PreIndexed.Package"}'
$script:OfferForeignSource = '{"Arg":"https://packages.example.test/cache","Name":"winget","Type":"Microsoft.Rest"}'
$script:OfferStub = $null

function Get-PluriBotOfferStub {
    # The stub is a real .exe, since the wrapper looks for winget.exe alone. Windows itself includes this compiler.
    if ($null -eq $script:OfferStub) {
        $stub = Join-Path $script:ScratchRoot 'offer-stub.exe'
        $compiler = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
        $output = & $compiler /nologo /target:exe "/out:$stub" (Join-Path $PSScriptRoot 'Stub-PluriBotWinget.cs')
        if ($LASTEXITCODE -ne 0) { throw "The WinGet stub did not compile: $($output -join ' ')" }
        $script:OfferStub = $stub
    }

    return $script:OfferStub
}

function New-PluriBotOfferFixture {
    param([Parameter(Mandatory)][string]$Name, [switch]$NoWinget, [string]$List = $script:OfferAbsent, [string]$Install = '0', [string]$Source = $script:OfferSource)

    $fixture = New-PluriBotIsolatedLaunchFixture -Name $Name
    $nativeProgramFiles = Join-Path $fixture.Root 'program-files'
    $x86ProgramFiles = Join-Path $fixture.Root 'program-files-x86'
    $tools = Join-Path $fixture.Root 'tools'
    $null = New-Item -ItemType Directory -Force $nativeProgramFiles, $x86ProgramFiles, $tools
    if (-not $NoWinget) { Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $tools 'winget.exe') }
    $fixture | Add-Member -NotePropertyMembers @{
        ProgramFiles = $nativeProgramFiles
        NativeProgramFiles = $nativeProgramFiles
        X86ProgramFiles = $x86ProgramFiles
        WingetLog = Join-Path $fixture.Root 'winget.log'
        InstallRecord = Join-Path $fixture.MachineDirectory 'engine\installed-powershell.json'
        ArgumentsFile = Join-Path $fixture.Root 'arguments.txt'
    }
    $fixture | Add-Member -NotePropertyName Environment -NotePropertyValue @{
        PATH = $tools + ';' + [Environment]::GetFolderPath('System')
        LOCALAPPDATA = $fixture.LocalAppData
        PLURI_BOT_TEST_PWSH = (Get-Process -Id $PID).Path
        PLURI_BOT_TEST_PWSH_VERSION = $null
        PLURI_BOT_TEST_WINGET_LOG = $fixture.WingetLog
        PLURI_BOT_TEST_WINGET_SOURCE = $Source
        PLURI_BOT_TEST_WINGET_SOURCE_LATER = $null
        PLURI_BOT_TEST_ARGUMENTS = $fixture.ArgumentsFile
        PLURI_BOT_TEST_WINGET_LIST = $List
        PLURI_BOT_TEST_WINGET_INSTALL = $Install
        PLURI_BOT_TEST_WINGET_HIDE = $null
        PLURI_BOT_AGENT_HOST = $fixture.Stub
        PLURI_BOT_CLAUDE_MODEL = 'opus'
        HTTPS_PROXY = 'http://127.0.0.1:9'
        HTTP_PROXY = 'http://127.0.0.1:9'
        NO_PROXY = ''
    }

    return $fixture
}

function Get-PluriBotOfferCommand {
    param([Parameter(Mandatory)]$Fixture, [Parameter(Mandatory)][string]$Argument)

    # Windows gives every new process its own values of these three, so only the cmd process that runs the package can name other folders.
    return 'set "ProgramFiles=' + $Fixture.ProgramFiles + '"&set "ProgramW6432=' + $Fixture.NativeProgramFiles + '"&set "ProgramFiles(x86)=' + $Fixture.X86ProgramFiles + '"&"' + $Fixture.Updater + '" "' + $Argument + '"'
}

function Invoke-PluriBotOfferRedirected {
    param([Parameter(Mandatory)]$Fixture, [string]$Argument = 'check the settings')

    # A launch whose input is redirected and holds a yes.
    return Invoke-PluriBotProcessWithInput -FilePath 'cmd.exe' -CommandLine ('/d /s /c "' + (Get-PluriBotOfferCommand $Fixture $Argument) + '"') -InputLines @('yes', 'yes') -WorkingDirectory $Fixture.Game -Environment $Fixture.Environment
}

function Invoke-PluriBotOfferConsole {
    param([Parameter(Mandatory)]$Fixture, [Parameter(Mandatory)][object[]]$Answers, [string]$Argument = 'check the settings', [switch]$Utf16)

    # A launch in a console of its own, where a person could answer. With -Utf16, that console was started with cmd /u.
    $request = [ordered]@{
        CommandLine = Get-PluriBotOfferCommand $Fixture $Argument
        Utf16 = $Utf16.IsPresent
        WorkingDirectory = $Fixture.Game
        Environment = $Fixture.Environment
        Output = Join-Path $Fixture.Root 'console-output.txt'
        Errors = Join-Path $Fixture.Root 'console-errors.txt'
        Result = Join-Path $Fixture.Root 'console-result.json'
        Answers = $Answers
    }
    $requestPath = Join-Path $Fixture.Root 'console-request.json'
    [IO.File]::WriteAllText($requestPath, ($request | ConvertTo-Json -Depth 5))
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -RequestPath "{1}"' -f (Join-Path $PSScriptRoot 'Answer-PluriBotConsole.ps1'), $requestPath
    $driver = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList $arguments -PassThru
    if (-not $driver.WaitForExit(240000)) { $driver.Kill($true); throw 'The console driver did not end.' }
    if (-not (Test-Path -LiteralPath $request.Result)) { throw "The console driver left no result (exit $($driver.ExitCode))." }
    $result = Get-Content -LiteralPath $request.Result -Raw | ConvertFrom-Json
    $output = [IO.File]::ReadAllText($request.Output).Replace([string][char]0, '')
    $errors = [IO.File]::ReadAllText($request.Errors).Replace([string][char]0, '')
    if ($result.Error.Length -gt 0) { throw "The console launch failed: $($result.Error) $output $errors" }

    return [pscustomobject]@{ ExitCode = $result.ExitCode; Waited = @($result.Waited); Screen = $result.Screen; StandardOutput = $output; StandardError = $errors }
}

function Add-PluriBotOfferPowerShell {
    param([Parameter(Mandatory)]$Fixture, [Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Folder)

    # A PowerShell 7 that says it has this version.
    $Fixture.Environment['PLURI_BOT_TEST_PWSH_VERSION'] = $Version
    $null = New-Item -ItemType Directory -Force $Folder
    Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $Folder 'pwsh.exe')
}

function Get-PluriBotOfferCalls {
    param([Parameter(Mandatory)]$Fixture)

    # What the stub WinGet was asked to do, as the command words of each call.
    if (-not (Test-Path -LiteralPath $Fixture.WingetLog)) { return '' }

    return (@([IO.File]::ReadAllLines($Fixture.WingetLog) | ForEach-Object { $_.Split('|')[1].Split(' ')[0] }) -join ',')
}

function Get-PluriBotOfferPending {
    param([Parameter(Mandatory)]$Fixture)

    # The folders in which launches prepare the record before the installation, and which each launch removes again.
    return @(Get-ChildItem -LiteralPath $Fixture.MachineDirectory -Recurse -Directory -Filter 'installed-powershell.*.tmp').Count
}

function Assert-PluriBotOfferEnded {
    param([Parameter(Mandatory)]$Fixture, [Parameter(Mandatory)]$Process, [Parameter(Mandatory)][string]$Reason, [string]$Calls = '')

    Assert-PluriBotProcessRefused $Process 1 'The launch without PowerShell 7 did not end as expected.' $Reason
    Assert-PluriBotTrue $Process.StandardError.Contains($script:OfferPage) "The launch did not show the install page: $($Process.StandardError)"
    Assert-PluriBotEqual (Get-PluriBotOfferCalls $Fixture) $Calls 'WinGet was not called as expected.'
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $Fixture.InstallRecord) -and (Get-PluriBotOfferPending $Fixture) -eq 0) 'An installation was recorded though none was made.'
}

Invoke-PluriBotCase 'powershell offer a PowerShell 7 outside the PATH is found where the installers put it' {
    $places = @(
        @{ Console = '64'; Name = 'WindowsApps' }
        @{ Console = '64'; Name = 'NativeProgramFiles' }
        @{ Console = '64'; Name = 'X86ProgramFiles' }
        @{ Console = '32'; Name = 'NativeProgramFiles' }
        @{ Console = '32'; Name = 'X86ProgramFiles' }
        @{ Console = '32-only'; Name = 'ProgramFiles' }
    )
    foreach ($entry in $places) {
        $place = $entry.Name
        $fixture = New-PluriBotOfferFixture -Name "offer-found-$place-$($entry.Console)"
        # A 32-bit console names the folder for 32-bit programs with ProgramFiles, and a 32-bit Windows has no other name.
        if ($entry.Console -ceq '32') { $fixture.ProgramFiles = $fixture.X86ProgramFiles }
        if ($entry.Console -ceq '32-only') { $fixture.NativeProgramFiles = $fixture.X86ProgramFiles = '' }
        $folder = if ($place -ceq 'WindowsApps') { Join-Path $fixture.LocalAppData 'Microsoft\WindowsApps' } else { Join-Path $fixture.$place 'PowerShell\7' }
        $null = New-Item -ItemType Directory -Force $folder
        Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $folder 'pwsh.exe')
        $process = Invoke-PluriBotOfferRedirected $fixture
        Assert-PluriBotProcessRefused $process 8 "The launch did not run with the PowerShell 7 in $place, console $($entry.Console)." 'Execute refused: The package is disarmed.'
        Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) '' 'WinGet was called though PowerShell 7 was there.'
    }
}

Invoke-PluriBotCase 'powershell offer a found PowerShell 7 runs from a folder with a semicolon and with a PATH near the length limit' {
    foreach ($name in @('semicolon', 'long-path')) {
        $fixture = New-PluriBotOfferFixture -Name "offer-$name"
        if ($name -ceq 'semicolon') { $fixture.NativeProgramFiles = Join-Path $fixture.Root 'program;files' }
        else {
            $entry = ';' + (Join-Path $fixture.Root 'missing')
            $fixture.Environment['PATH'] += $entry * [Math]::Floor((8150 - $fixture.Environment['PATH'].Length) / $entry.Length)
        }
        $folder = Join-Path $fixture.NativeProgramFiles 'PowerShell\7'
        $null = New-Item -ItemType Directory -Force $folder
        Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $folder 'pwsh.exe')
        Assert-PluriBotProcessRefused (Invoke-PluriBotOfferRedirected $fixture) 8 "The launch did not run the PowerShell 7 that it found: $name" 'Execute refused: The package is disarmed.'
    }
}

Invoke-PluriBotCase 'powershell offer a PowerShell older than 7.4 stops the launch with its version and how to update' {
    foreach ($version in @('6.2.7', '7.0.13', '7.3.12', '7.4.0-preview.1')) {
        $fixture = New-PluriBotOfferFixture -Name "offer-old-$version"
        $folder = Join-Path $fixture.Root 'tools'
        Add-PluriBotOfferPowerShell $fixture $version $folder
        $process = Invoke-PluriBotOfferRedirected $fixture
        Assert-PluriBotOfferEnded $fixture $process "This package needs PowerShell 7.4 or later, but it found PowerShell $version here:"
        Assert-PluriBotTrue ($process.StandardError.Contains((Join-Path $folder 'pwsh.exe')) -and $process.StandardError.Contains('Update PowerShell, and then start this package again in a new window.')) "The launch did not say which PowerShell to update: $($process.StandardError)"
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $fixture.ArgumentsFile)) 'The payload ran in the older PowerShell.'
    }
}

Invoke-PluriBotCase 'powershell offer PowerShell 7.4 and every later version run the package' {
    foreach ($version in @('7.4.0', '7.10.1', '8.0.0', '7.5.0-preview.1')) {
        $fixture = New-PluriBotOfferFixture -Name "offer-new-$version"
        Add-PluriBotOfferPowerShell $fixture $version (Join-Path $fixture.Root 'tools')
        Assert-PluriBotProcessRefused (Invoke-PluriBotOfferRedirected $fixture) 8 "The launch did not run in PowerShell $version." 'Execute refused: The package is disarmed.'
    }
}

Invoke-PluriBotCase 'powershell offer a found PowerShell that does not start ends the launch with its path' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-blocked'
    $folder = Join-Path $fixture.Root 'tools'
    Add-PluriBotOfferPowerShell $fixture 'none' $folder
    $process = Invoke-PluriBotOfferRedirected $fixture
    Assert-PluriBotOfferEnded $fixture $process 'This package found PowerShell 7 here, but could not start it:'
    Assert-PluriBotTrue $process.StandardError.Contains((Join-Path $folder 'pwsh.exe')) "The launch did not name the program: $($process.StandardError)"
}

Invoke-PluriBotCase 'powershell offer an older PowerShell keeps the window open except for an internal mode' {
    foreach ($argument in @('check the settings', '--internal-notes-validate')) {
        $fixture = New-PluriBotOfferFixture -Name ('offer-old-window-' + $argument.Length)
        # The found path holds characters that cmd would act on if the wrapper printed it unprotected.
        $fixture.NativeProgramFiles = Join-Path $fixture.Root 'program & files^!'
        $folder = Join-Path $fixture.NativeProgramFiles 'PowerShell\7'
        Add-PluriBotOfferPowerShell $fixture '7.2.24' $folder
        $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Argument $argument -Answers @(, @{ After = $script:OfferPage; Keys = ' ' })
        Assert-PluriBotOfferEnded $fixture $process 'This package needs PowerShell 7.4 or later, but it found PowerShell 7.2.24 here:'
        Assert-PluriBotTrue $process.StandardError.Contains((Join-Path $folder 'pwsh.exe')) "The launch did not show the path unchanged: $($process.StandardError)"
        Assert-PluriBotEqual ([bool]$process.Waited[0]) ($argument -ceq 'check the settings') "The wait for a key differs: $argument"
    }
}

Invoke-PluriBotCase 'powershell offer without WinGet the launch shows the install page and never runs a winget.exe beside the package' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-no-winget' -NoWinget
    Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $fixture.Game 'winget.exe')
    $process = Invoke-PluriBotOfferRedirected $fixture
    Assert-PluriBotOfferEnded $fixture $process 'WinGet, which could install it, was not found either.'
}

Invoke-PluriBotCase 'powershell offer redirected input is never taken as an answer' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-redirected'
    $process = Invoke-PluriBotOfferRedirected $fixture
    Assert-PluriBotOfferEnded $fixture $process 'Nobody can answer here, so nothing was installed.'
}

Invoke-PluriBotCase 'powershell offer a yes installs PowerShell 7, records it and goes on with the same arguments' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-yes'
    $task = 'check the settings & 100% of ^them!'
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Argument $task -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = 'Execute refused: The package is disarmed.'; Keys = "`r" })
    Assert-PluriBotProcessRefused $process 8 'The launch did not go on after the installation.' 'Execute refused: The package is disarmed.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText($fixture.ArgumentsFile)) ('1|' + $task) 'The task that went on differs.'
    $calls = [IO.File]::ReadAllLines($fixture.WingetLog)
    Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) 'source,list,source,install' 'WinGet was not called as expected.'
    Assert-PluriBotEqual $calls[0].Split('|')[1] 'source export --name winget' 'The check of the source differs.'
    Assert-PluriBotEqual $calls[1].Split('|')[1] 'list --id Microsoft.PowerShell --exact --source winget --accept-source-agreements' 'The check before the installation differs.'
    Assert-PluriBotEqual $calls[3].Split('|')[1] 'install --id Microsoft.PowerShell --exact --source winget --no-upgrade --accept-source-agreements --accept-package-agreements' 'The installation differs.'
    $record = Get-Content -LiteralPath $fixture.InstallRecord -Raw | ConvertFrom-Json
    Assert-PluriBotTrue ($record.schema -eq 1 -and $record.package -ceq 'Microsoft.PowerShell' -and $record.source -ceq 'winget') 'The record does not name the installed package.'
    Assert-PluriBotTrue ((Get-PluriBotOfferPending $fixture) -eq 0) 'The prepared record stayed.'
}

Invoke-PluriBotCase 'powershell offer a launch leaves the prepared record of another launch alone' {
    foreach ($install in @('0', '-1978335226')) {
        $fixture = New-PluriBotOfferFixture -Name ('offer-two-launches-' + $install.Length) -Install $install
        # The first name that a launch would take, as a launch at the same moment leaves it.
        $other = Join-Path (Split-Path -Parent $fixture.InstallRecord) 'installed-powershell.1.tmp\record.json'
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent $other)
        [IO.File]::WriteAllText($other, '')
        $null = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = $(if ($install -ceq '0') { 'Execute refused: The package is disarmed.' } else { $script:OfferPage }); Keys = "`r" })
        Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) 'source,list,source,install' 'WinGet was not called as expected.'
        Assert-PluriBotTrue ((Test-Path -LiteralPath $other) -and (Get-PluriBotOfferPending $fixture) -eq 1) 'The launch did not delete its own prepared record alone.'
        Assert-PluriBotEqual (Test-Path -LiteralPath $fixture.InstallRecord) ($install -ceq '0') 'The record does not match the installation.'
        if ($install -ceq '0') { Assert-PluriBotEqual (Get-Content -LiteralPath $fixture.InstallRecord -Raw | ConvertFrom-Json).package 'Microsoft.PowerShell' 'The record is not complete.' }
    }
}

Invoke-PluriBotCase 'powershell offer a console started with cmd /u leaves a record that the engine can read' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-utf16'
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Utf16 -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = 'Execute refused: The package is disarmed.'; Keys = "`r" })
    Assert-PluriBotProcessRefused $process 8 'The launch did not go on after the installation.' 'Execute refused: The package is disarmed.'
    Assert-PluriBotTrue ([IO.File]::ReadAllBytes((Join-Path $fixture.Root 'console-errors.txt')) -ccontains 0) 'The console did not write UTF-16, so this case tests nothing.'
    Assert-PluriBotTrue ([IO.File]::ReadAllBytes($fixture.InstallRecord) -cnotcontains 0) 'The record holds zero bytes.'
    Assert-PluriBotEqual (Get-Content -LiteralPath $fixture.InstallRecord -Raw | ConvertFrom-Json).package 'Microsoft.PowerShell' 'The record is not complete.'
}

Invoke-PluriBotCase 'powershell offer a source named winget that is foreign or missing installs nothing' {
    foreach ($source in @($script:OfferForeignSource, 'none')) {
        $fixture = New-PluriBotOfferFixture -Name ('offer-source-' + $source.Length) -Source $source
        $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = $script:OfferPage; Keys = ' ' })
        Assert-PluriBotOfferEnded $fixture $process 'WinGet did not confirm that its source named winget belongs to Microsoft.' 'source'
    }
}

Invoke-PluriBotCase 'powershell offer a source that is replaced after the first check installs nothing' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-source-later'
    $fixture.Environment['PLURI_BOT_TEST_WINGET_SOURCE_LATER'] = $script:OfferForeignSource
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = $script:OfferPage; Keys = ' ' })
    Assert-PluriBotOfferEnded $fixture $process 'WinGet did not confirm that its source named winget belongs to Microsoft.' 'source,list,source'
}

Invoke-PluriBotCase 'powershell offer without a LocalAppData folder nothing is installed' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-no-store'
    $fixture.Environment['LOCALAPPDATA'] = $null
    Assert-PluriBotOfferEnded $fixture (Invoke-PluriBotOfferRedirected $fixture) 'LOCALAPPDATA is not set here, so an installation could not be recorded.'
}

Invoke-PluriBotCase 'powershell offer a store that takes no record stops the launch before the installation' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-unrecorded'
    # A file in place of the folder makes the write fail, as a full disk or a denied write would.
    $engineFolder = Split-Path -Parent $fixture.InstallRecord
    if (Test-Path -LiteralPath $engineFolder) { Move-Item -LiteralPath $engineFolder -Destination ($engineFolder + '-aside') }
    [IO.File]::WriteAllText($engineFolder, '')
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = $script:OfferPage; Keys = ' ' })
    Assert-PluriBotProcessRefused $process 1 'The launch did not stop at a store that takes no record.' 'The installation could not be recorded in'
    Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) 'source,list' 'WinGet was asked to install though the record could not be written.'
}

Invoke-PluriBotCase 'powershell offer a profile folder whose name holds an exclamation mark and a caret works before and after the installation' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-bang!caret^name'
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = 'Execute refused: The package is disarmed.'; Keys = "`r" })
    Assert-PluriBotProcessRefused $process 8 'The launch did not find the installed PowerShell 7.' 'Execute refused: The package is disarmed.'
    $process = Invoke-PluriBotOfferRedirected $fixture
    Assert-PluriBotProcessRefused $process 8 'A later launch did not find the installed PowerShell 7.' 'Execute refused: The package is disarmed.'
    Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) 'source,list,source,install' 'The later launch called WinGet again.'
}

Invoke-PluriBotCase 'powershell offer a pwsh.exe in the current folder is neither found nor run' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-beside'
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'pwsh.exe'), 'not a program')
    $folder = Join-Path $fixture.LocalAppData 'Microsoft\WindowsApps'
    $null = New-Item -ItemType Directory -Force $folder
    Copy-Item -LiteralPath (Get-PluriBotOfferStub) -Destination (Join-Path $folder 'pwsh.exe')
    Assert-PluriBotProcessRefused (Invoke-PluriBotOfferRedirected $fixture) 8 'The launch did not use the PowerShell 7 in WindowsApps.' 'Execute refused: The package is disarmed.'
}

Invoke-PluriBotCase 'powershell offer an option value that looks like an internal mode does not suppress the question' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-value'
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Argument '--prompt-file" "--internal-notes-validate.txt' -Answers @(@{ After = $script:OfferQuestion; Keys = "no`r" }, @{ After = $script:OfferPage; Keys = ' ' })
    Assert-PluriBotOfferEnded $fixture $process 'Nothing was installed.'
}

Invoke-PluriBotCase 'powershell offer any answer but yes installs nothing and keeps the window open' {
    foreach ($answer in @('no', '', 'yes please')) {
        $fixture = New-PluriBotOfferFixture -Name ('offer-answer-' + $answer.Length)
        $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "$answer`r" }, @{ After = $script:OfferPage; Keys = ' ' })
        Assert-PluriBotOfferEnded $fixture $process 'Nothing was installed.'
        Assert-PluriBotTrue ($process.Waited.Count -eq 2 -and $process.Waited[1]) "The window did not stay open after the answer [$answer]."
        # Both outputs go to files here, so only the screen can show a person what the launch waits for.
        Assert-PluriBotTrue ($process.Screen.Contains("the terms of WinGet's source and of PowerShell") -and $process.Screen.Contains($script:OfferQuestion)) "The screen did not show the question: $($process.Screen)"
        Assert-PluriBotEqual $process.StandardOutput.Trim() '' 'A question or a wait for a key went to the redirected output.'
    }
}

Invoke-PluriBotCase 'powershell offer a failed check, a failed installation and an installed PowerShell each end with their reason' {
    $cases = @(
        @{ Name = 'offer-installed'; List = '0'; Install = '0'; Calls = 'source,list'; Reason = 'PowerShell is already installed, but its pwsh.exe was not found.' }
        @{ Name = 'offer-check-fails'; List = '-1978335217'; Install = '0'; Calls = 'source,list'; Reason = 'WinGet could not check whether PowerShell is already installed. It ended with code -1978335217.' }
        @{ Name = 'offer-install-fails'; List = $script:OfferAbsent; Install = '-1978335226'; Calls = 'source,list,source,install'; Reason = 'WinGet could not install PowerShell 7. It ended with code -1978335226.' }
    )
    foreach ($case in $cases) {
        $fixture = New-PluriBotOfferFixture -Name $case.Name -List $case.List -Install $case.Install
        $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "y`r" }, @{ After = $script:OfferPage; Keys = ' ' })
        Assert-PluriBotOfferEnded $fixture $process $case.Reason $case.Calls
    }
}

Invoke-PluriBotCase 'powershell offer an installation that this window cannot see is recorded and not repeated' {
    $fixture = New-PluriBotOfferFixture -Name 'offer-hidden'
    $fixture.Environment['PLURI_BOT_TEST_WINGET_HIDE'] = '1'
    $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Answers @(@{ After = $script:OfferQuestion; Keys = "yes`r" }, @{ After = $script:OfferPage; Keys = ' ' })
    Assert-PluriBotProcessRefused $process 1 'The launch did not end after an installation it cannot see.' 'PowerShell 7 was installed, but this window cannot find it.'
    Assert-PluriBotEqual (Get-PluriBotOfferCalls $fixture) 'source,list,source,install' 'WinGet was not called once for the check and once for the installation.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $fixture.InstallRecord) 'The installation was not recorded.'
}

Invoke-PluriBotCase 'powershell offer an internal mode in a console neither asks nor waits' {
    # The harness puts the argument between quotes, so the quotes inside separate several arguments.
    foreach ($argument in @('--internal-notes-validate', '--host" "codex" "--dump-payload" "out')) {
        $fixture = New-PluriBotOfferFixture -Name ('offer-internal-' + $argument.Length)
        $process = Invoke-PluriBotOfferConsole -Fixture $fixture -Argument $argument -Answers @(, @{ After = $script:OfferPage; Keys = ' ' })
        Assert-PluriBotOfferEnded $fixture $process 'Nobody can answer here, so nothing was installed.'
        Assert-PluriBotTrue (-not $process.Waited[0]) "The launch waited for a key: $argument"
    }
}
