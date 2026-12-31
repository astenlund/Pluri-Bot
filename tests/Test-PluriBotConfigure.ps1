# Loaded by Test-PluriBotEngine.ps1: the cases of the machine config, the project config, the approval modes, the target and the seed.

$script:ConfigureUtf8 = [Text.UTF8Encoding]::new($false, $true)

function New-PluriBotClaudeAuthStub {
    param([Parameter(Mandatory=$true)][string]$Directory, [Parameter(Mandatory=$true)][string[]]$Body)

    New-Item -ItemType Directory -Force $Directory | Out-Null
    $stub = Join-Path $Directory 'claude.cmd'
    [IO.File]::WriteAllText($stub, ((@('@echo off') + $Body) -join "`r`n") + "`r`n", [Text.ASCIIEncoding]::new())

    return $stub
}

Invoke-PluriBotCase 'configure project config grammar' {
    $read = { param($Json) ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotTestJsonBytes $Json) -Strict }
    $v50 = & $read '{"mission_id":"x","rerun":false}'
    Assert-PluriBotTrue ($v50.ApprovalMode -ceq 'default' -and $null -eq $v50.Target) 'A v50 project config did not read as default with no target.'
    $refusals = [ordered]@{
        '{"mission_id":"x","rerun":false,"extra":1}' = 'PROJECT.json has an unknown field: extra'
        '{"mission_id":"x","rerun":false,"approval_mode":"Manual"}' = 'Invalid JSON field: approval_mode'
        '{"mission_id":"x","rerun":false,"approval_mode":"allowlist"}' = 'Invalid JSON field: approval_mode'
        '{"mission_id":"x","rerun":false,"allowed_tools":["Read"]}' = 'PROJECT.json has an unknown field: allowed_tools'
        '{"mission_id":"x","rerun":false,"approval_mode":"manual","allowed_tools":["Read"]}' = 'PROJECT.json has an unknown field: allowed_tools'
        '{"mission_id":"x","rerun":false,"approval_mode":1}' = 'Missing or non-string JSON field: approval_mode'
        '{"mission_id":"x","rerun":false,"target":null}' = 'PROJECT.json target must be a JSON object.'
        '{"mission_id":"x","rerun":false,"target":{"all":[]}}' = 'PROJECT.json target holds 1 to 16 checks.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe"}],"any":[]}}' = 'PROJECT.json target holds exactly all, an array of checks.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe","Depth":1}]}}' = 'A target check has an unknown field: Depth'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"except":["a"]}]}}' = 'A target check needs present, a glob.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe","depth":4}]}}' = 'A target check depth must be 0 to 3.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe","depth":-1}]}}' = 'A target check depth must be 0 to 3.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe","depth":1.5}]}}' = 'A target check depth must be an integer from 0 to 3.'
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"bin/*.exe"}]}}' = 'A target glob is invalid: it must be 1 to 64 printable ASCII characters without '
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"a:b"}]}}' = 'A target glob is invalid: it must be 1 to 64 printable ASCII characters without '
        '{"mission_id":"x","rerun":false,"target":{"all":[{"present":""}]}}' = 'A target glob is invalid: it must be 1 to 64 printable ASCII characters without '
    }
    foreach ($bad in $refusals.Keys) {
        Assert-PluriBotThrows { $null = & $read $bad } ([FormatException]) "A project config was accepted: $bad" $refusals[$bad]
    }
    $glob = '"' + ('a' * 65) + '"'
    Assert-PluriBotThrows { $null = & $read ('{"mission_id":"x","rerun":false,"target":{"all":[{"present":' + $glob + '}]}}') } ([FormatException]) 'A 65-character glob was accepted.' 'A target glob is invalid: it must be 1 to 64 printable ASCII characters without \ / : " < > or |.'
    $excepts = '[' + [string]::Join(',', @(1..17 | ForEach-Object { '"e' + $_ + '"' })) + ']'
    Assert-PluriBotThrows { $null = & $read ('{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*","except":' + $excepts + '}]}}') } ([FormatException]) 'Seventeen except globs were accepted.' 'A target check except must hold 0 to 16 entries.'
    $checks = '[' + [string]::Join(',', @(1..17 | ForEach-Object { '{"present":"c' + $_ + '"}' })) + ']'
    Assert-PluriBotThrows { $null = & $read ('{"mission_id":"x","rerun":false,"target":{"all":' + $checks + '}}') } ([FormatException]) 'Seventeen target checks were accepted.' 'PROJECT.json target holds 1 to 16 checks.'
    foreach ($mode in @('default', 'manual', 'auto')) { Assert-PluriBotEqual (& $read ('{"mission_id":"x","rerun":false,"approval_mode":"' + $mode + '"}')).ApprovalMode $mode "Approval mode $mode did not read." }
    $bare = & $read '{"mission_id":"x","rerun":false,"target":{"all":[{"present":"*.exe"}]}}'
    Assert-PluriBotTrue ($bare.Target[0].Except.Count -eq 0 -and $bare.Target[0].Depth -eq 0) 'A check without except or depth did not take the defaults.'
    # The framing reading reads only the mission id and rerun, so a later version's project stays stageable.
    $later = ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotTestJsonBytes '{"mission_id":"x","rerun":true,"approval_mode":"future","later":1}')
    Assert-PluriBotTrue ($later.MissionId -ceq 'x' -and $later.Rerun) 'The framing reading refused a later version''s project keys.'
    # The largest project the bounds allow fits the 65,536-byte limit.
    $globs = @(1..16 | ForEach-Object { '"' + ('g' * 62) + $_.ToString('x2') + '"' })
    $big = '{"mission_id":"x","rerun":false,"target":{"all":[' + [string]::Join(',', @(1..16 | ForEach-Object { '{"present":"' + ('p' * 62) + $_.ToString('x2') + '","except":[' + [string]::Join(',', $globs) + '],"depth":3}' })) + ']}}'
    Assert-PluriBotEqual @((& $read $big).Target).Count 16 'The largest allowed target was refused.'
}

Invoke-PluriBotCase 'configure project config mission version and package file follow their grammar in both readings' {
    $read = { param($Json, [bool]$Strict) ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotTestJsonBytes $Json) -Strict:$Strict }
    foreach ($strict in @($false, $true)) {
        $plain = & $read '{"mission_id":"x","rerun":false}' $strict
        Assert-PluriBotTrue ($null -eq $plain.MissionVersion -and $plain.PackageFile -ceq 'Pluri-Bot.cmd' -and -not $plain.PackageFileDeclared) "An undeclared mission version or package file did not read as unknown and the default (strict: $strict)."
        $dlss = & $read '{"mission_id":"dlss5","rerun":true}' $strict
        Assert-PluriBotTrue ($dlss.PackageFile -ceq 'DLSS5-Bot.cmd' -and -not $dlss.PackageFileDeclared) "The dlss5 mission did not default to DLSS5-Bot.cmd (strict: $strict)."
        $declared = & $read ('{"mission_id":"x","rerun":false,"mission_version":2147483647,"package_file":"Foo-Bot.v2_a.cmd"}') $strict
        Assert-PluriBotTrue ($declared.MissionVersion -eq 2147483647 -and $declared.PackageFile -ceq 'Foo-Bot.v2_a.cmd' -and $declared.PackageFileDeclared) "A declared mission version or package file did not read (strict: $strict)."
        Assert-PluriBotEqual (& $read ('{"mission_id":"x","rerun":false,"package_file":"' + ('a' * 60) + '.cmd"}') $strict).PackageFile (('a' * 60) + '.cmd') "A 60-character stem was refused (strict: $strict)."
        foreach ($bad in @('0', '-1', '1.5', '"1"', 'null', '2147483648')) {
            $message = $null
            try { $null = & $read ('{"mission_id":"x","rerun":false,"mission_version":' + $bad + '}') $strict }
            catch [FormatException] { $message = $_.Exception.Message }
            Assert-PluriBotEqual $message 'PROJECT.json mission_version must be a positive whole number.' "Mission version $bad was not refused as such (strict: $strict)."
        }
        foreach ($bad in @('a/b.cmd', 'a\\b.cmd', '.cmd', '-a.cmd', 'a.CMD', 'a.bat', 'a', (('a' * 61) + '.cmd'), 'a b.cmd')) {
            $message = $null
            try { $null = & $read ('{"mission_id":"x","rerun":false,"package_file":"' + $bad + '"}') $strict }
            catch [FormatException] { $message = $_.Exception.Message }
            Assert-PluriBotEqual $message 'Invalid JSON field: package_file' "Package file $bad was not refused by its grammar (strict: $strict)."
        }
        foreach ($device in @('con.cmd', 'NUL.cmd', 'Com1.cmd', 'com0.cmd', 'lpt9.x.cmd')) {
            $message = $null
            try { $null = & $read ('{"mission_id":"x","rerun":false,"package_file":"' + $device + '"}') $strict }
            catch [FormatException] { $message = $_.Exception.Message }
            Assert-PluriBotEqual $message ('PROJECT.json package_file names a Windows device: ' + $device) "Package file $device was not refused as a device (strict: $strict)."
        }
    }
    $written = ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotProjectConfigBytes (& $read '{"mission_id":"x","rerun":false,"mission_version":3}' $true)) -Strict
    Assert-PluriBotTrue ($written.MissionVersion -eq 3 -and -not $written.PackageFileDeclared) 'A write added a package file the mission did not declare, or lost its mission version.'
}

Invoke-PluriBotCase 'configure project config writes read back as the same project' {
    $project = $script:CandidateIdentity.Project
    $bytes = ConvertTo-PluriBotProjectConfigBytes $project
    Assert-PluriBotEqual $script:ConfigureUtf8.GetString($bytes) $script:ConfigureUtf8.GetString([byte[]]$script:CandidateIdentity.MissionFiles['PROJECT.json']) 'The DLSS project config did not serialize to its shipped bytes.'
    $changed = ConvertFrom-PluriBotProjectConfig -Bytes $bytes -Strict
    $changed.ApprovalMode = 'auto'
    $changed.Target = $null
    $again = ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotProjectConfigBytes $changed) -Strict
    Assert-PluriBotTrue ($again.ApprovalMode -ceq 'auto' -and $null -eq $again.Target) 'A changed project did not round-trip.'
    $changed.ApprovalMode = 'allowlist'
    Assert-PluriBotThrows { $null = ConvertTo-PluriBotProjectConfigBytes $changed } ([FormatException]) 'An approval mode outside the grammar was written.' 'Invalid JSON field: approval_mode'
}

Invoke-PluriBotCase 'configure target assertion branches' {
    $root = Join-Path $script:ScratchRoot 'configure-target'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force (Join-Path $game 'a/b/c') | Out-Null
    $check = { param([string]$Present, [string[]]$Except = @(), [int]$Depth = 0) ,@(New-PluriBotTargetCheck -Present $Present -Except $Except -Depth $Depth) }
    $holds = { param($Target) (Test-PluriBotTargetAssertion -Directory $game -Target $Target).Holds }
    # The reason a completed search gives, so a search that failed or stopped early does not pass for one that found no match.
    $assertNoMatch = {
        param([string]$Directory, $Target, [string]$Searched, [string]$Message)
        $result = Test-PluriBotTargetAssertion -Directory $Directory -Target $Target
        Assert-PluriBotTrue (-not $result.Holds) $Message
        Assert-PluriBotEqual $result.Reason "no file matching $Searched." 'The check did not hold for another reason than a completed search.'
    }
    Assert-PluriBotTrue (& $holds $null) 'No declared target did not hold.'
    Assert-PluriBotEqual (Test-PluriBotTargetAssertion -Directory $game -Target $null).Role 'target' 'No declared target did not make the location a target.'
    [IO.File]::WriteAllBytes((Join-Path $game 'unins000.exe'), [byte[]](1))
    & $assertNoMatch $game (& $check '*.exe' @('unins*')) '*.exe (not unins*) is in the package folder' 'An excluded file satisfied the check.'
    Assert-PluriBotEqual (Test-PluriBotTargetAssertion -Directory $game -Target (& $check '*.exe' @('unins*'))).Role 'dev' 'A failing target did not make the location dev.'
    [IO.File]::WriteAllBytes((Join-Path $game 'a/b/Game.EXE'), [byte[]](1))
    Assert-PluriBotTrue (& $holds (& $check '*.exe' @('unins*') 2)) 'A matching file at depth 2 did not satisfy a depth 2 check, or case mattered.'
    & $assertNoMatch $game (& $check '*.exe' @('unins*') 1) '*.exe (not unins*) is within 1 folder levels of the package folder' 'A file at depth 2 satisfied a depth 1 check.'
    [IO.File]::WriteAllBytes((Join-Path $game 'a/b/c/deep.dat'), [byte[]](1))
    & $assertNoMatch $game (& $check '*.dat' @() 2) '*.dat is within 2 folder levels of the package folder' 'A file at depth 3 satisfied a depth 2 check.'
    Assert-PluriBotTrue (& $holds (& $check 'deep.da?' @() 3)) 'The ? wildcard did not match.'
    New-Item -ItemType Directory -Force (Join-Path $game 'folder.exe') | Out-Null
    & $assertNoMatch $game (& $check 'folder.exe') 'folder.exe is in the package folder' 'A directory satisfied a check.'
    $both = @((New-PluriBotTargetCheck -Present '*.exe' -Except @('unins*') -Depth 2), (New-PluriBotTargetCheck -Present 'missing.txt'))
    $result = Test-PluriBotTargetAssertion -Directory $game -Target $both
    Assert-PluriBotTrue (-not $result.Holds -and $result.Reason.Contains('missing.txt')) "A failing second check did not fail the target, naming it: $($result.Reason)"
    $result = Test-PluriBotTargetAssertion -Directory (Join-Path $root 'absent') -Target (& $check '*')
    Assert-PluriBotTrue (-not $result.Holds -and $result.Reason.Contains('package folder cannot be read')) "An unreadable package folder did not fail every check: $($result.Reason)"
    # The search reads at most 50,000 entries; a check that reaches the bound without a match does not hold.
    $wide = Join-Path $root 'wide'
    New-Item -ItemType Directory -Force $wide | Out-Null
    for ($index = 0; $index -lt 50001; $index++) { [IO.File]::WriteAllBytes((Join-Path $wide ('f' + $index + '.txt')), [byte[]]::new(0)) }
    $result = Test-PluriBotTargetAssertion -Directory $wide -Target (& $check '*.exe')
    Assert-PluriBotTrue (-not $result.Holds -and $result.Reason.Contains('stopped after reading 50000 entries')) "The entry budget did not end the search: $($result.Reason)"
    Remove-Item -Recurse -Force $wide
    # Reparse points are never followed or matched, and the search goes on past one. NTFS lists a folder by name, so each link comes first.
    $linked = Join-Path $root 'linked'
    $outside = Join-Path $root 'outside'
    New-Item -ItemType Directory -Force $linked, $outside | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $outside 'game.exe'), [byte[]](1))
    $junction = Join-Path $linked 'bin'
    $null = New-Item -ItemType Junction -Path $junction -Target $outside
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $junction 'game.exe')) 'The junction fixture does not lead to its target.'
    & $assertNoMatch $linked (& $check '*.exe' @() 2) '*.exe is within 2 folder levels of the package folder' 'A check followed a junction.'
    [IO.File]::WriteAllBytes((Join-Path $linked 'plain.exe'), [byte[]](1))
    Assert-PluriBotTrue (Test-PluriBotTargetAssertion -Directory $linked -Target (& $check '*.exe' @() 2)).Holds 'A junction ended the search before the matching file beside it.'
    $fileLinked = Join-Path $root 'filelink'
    New-Item -ItemType Directory -Force $fileLinked | Out-Null
    $fileLink = Join-Path $fileLinked 'game.exe'
    $linkResult = ''
    try { $null = New-Item -ItemType SymbolicLink -Path $fileLink -Target (Join-Path $outside 'game.exe') }
    catch { $linkResult = $_.Exception.Message }
    Assert-PluriBotTrue (Test-Path -LiteralPath $fileLink) "The file symbolic link fixture was not created. Windows needs Developer Mode or the right to create symbolic links for it: $linkResult"
    & $assertNoMatch $fileLinked (& $check '*.exe') '*.exe is in the package folder' 'A file symbolic link satisfied a check.'
    [IO.File]::WriteAllBytes((Join-Path $fileLinked 'plain.exe'), [byte[]](1))
    Assert-PluriBotTrue (Test-PluriBotTargetAssertion -Directory $fileLinked -Target (& $check '*.exe')).Holds 'A file symbolic link ended the search before the matching file beside it.'
}

Invoke-PluriBotCase 'configure an unreadable subdirectory contributes no matches' {
    $root = Join-Path $script:ScratchRoot 'configure-target-acl'
    $locked = Join-Path $root 'locked'
    New-Item -ItemType Directory -Force (Join-Path $root 'open') , $locked | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $locked 'game.exe'), [byte[]](1))
    $acl = Get-Acl -LiteralPath $locked
    $rule = [Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.WindowsIdentity]::GetCurrent().User, 'ListDirectory', 'Deny')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $locked -AclObject $acl
    try {
        $result = Test-PluriBotTargetAssertion -Directory $root -Target @(New-PluriBotTargetCheck -Present '*.exe' -Depth 1)
        Assert-PluriBotTrue (-not $result.Holds -and $result.Reason.Contains('These folders could not be read: ' + $locked)) "An unreadable subdirectory was not named in the refusal: $($result.Reason)"
        [IO.File]::WriteAllBytes((Join-Path $root 'open/game.exe'), [byte[]](1))
        Assert-PluriBotTrue (Test-PluriBotTargetAssertion -Directory $root -Target @(New-PluriBotTargetCheck -Present '*.exe' -Depth 1)).Holds 'An unreadable subdirectory failed a check that held elsewhere.'
    }
    finally {
        $null = $acl.RemoveAccessRule($rule)
        Set-Acl -LiteralPath $locked -AclObject $acl
    }
}

Invoke-PluriBotCase 'configure machine config grammar' {
    $read = { param($Json, [switch]$Seed) ConvertFrom-PluriBotMachineConfig -Bytes (ConvertTo-PluriBotTestJsonBytes $Json) -Seed:$Seed }
    $config = & $read '{"schema_version":1,"host":"claude","host_path":"C:\\Tools\\claude.exe","claude":{"model":"opus","effort":"high","account":"Person@Example.com"},"codex":{"model":"gpt-6-sol","effort":"ultra"}}'
    Assert-PluriBotTrue ($config.HostKind -ceq 'claude' -and $config.HostPath -ceq 'C:\Tools\claude.exe' -and $config.Hosts['claude'].Account -ceq 'Person@Example.com' -and $config.Hosts['codex'].Effort -ceq 'ultra') 'A full machine config did not read.'
    Assert-PluriBotEqual $script:ConfigureUtf8.GetString((ConvertTo-PluriBotMachineConfigBytes $config)).Trim() '{"schema_version":1,"host":"claude","host_path":"C:\\Tools\\claude.exe","claude":{"model":"opus","effort":"high","account":"Person@Example.com"},"codex":{"model":"gpt-6-sol","effort":"ultra"}}' 'A machine config did not serialize as read.'
    $refusals = [ordered]@{
        '{"host":"claude"}' = 'Invalid positive Int32 JSON field: schema_version'
        '{"schema_version":2}' = 'machine-config.json schema_version must be 1.'
        '{"schema_version":1,"extra":1}' = 'machine-config.json has an unknown field: extra'
        '{"schema_version":1,"host":"Claude"}' = 'Invalid JSON field: host'
        '{"schema_version":1,"host":"gemini"}' = 'Invalid JSON field: host'
        '{"schema_version":1,"host_path":"C:\\Tools\\claude.exe"}' = 'machine-config.json host_path needs host in the same file.'
        '{"schema_version":1,"host":"claude","host_path":"C:\\Tools\\codex.exe"}' = 'machine-config.json host_path must be a full path whose file name names the claude host.'
        '{"schema_version":1,"host":"claude","host_path":"claude.exe"}' = 'machine-config.json host_path must be a full path whose file name names the claude host.'
        '{"schema_version":1,"host":"claude","host_path":"C:\\Tools\\claude.exe:stream"}' = 'machine-config.json host_path must be a full path whose file name names the claude host.'
        '{"schema_version":1,"claude":{"effort":"ultra"}}' = 'machine-config.json claude.effort must be one of low, medium, high, xhigh, max.'
        '{"schema_version":1,"claude":{"model":"-x"}}' = 'machine-config.json claude.model is invalid.'
        '{"schema_version":1,"claude":{"account":"no-at"}}' = 'machine-config.json claude.account must be an email address of 3 to 254 printable characters with one @.'
        '{"schema_version":1,"claude":{"account":"a@@b"}}' = 'machine-config.json claude.account must be an email address of 3 to 254 printable characters with one @.'
        '{"schema_version":1,"claude":{"account":"@b"}}' = 'machine-config.json claude.account must be an email address of 3 to 254 printable characters with one @.'
        '{"schema_version":1,"claude":{"account":"a b@c"}}' = 'machine-config.json claude.account must be an email address of 3 to 254 printable characters with one @.'
        '{"schema_version":1,"claude":{"other":"x"}}' = 'machine-config.json claude has an unknown field: other'
        '{"schema_version":1,"claude":{"model":1}}' = 'machine-config.json claude.model must be a string.'
        '{"schema_version":1,"codex":{"account":"a@b"}}' = 'machine-config.json codex has an unknown field: account'
        '{"schema_version":1,"claude":"opus"}' = 'machine-config.json claude must be a JSON object.'
    }
    foreach ($bad in $refusals.Keys) {
        Assert-PluriBotThrows { $null = & $read $bad } ([FormatException]) "A machine config was accepted: $bad" $refusals[$bad]
    }
    Assert-PluriBotThrows { $null = & $read '{"schema_version":1,"host":"claude","host_path":"C:\\Tools\\claude.exe"}' -Seed } ([FormatException]) 'A seed carrying host_path was accepted.' 'SEED.json has an unknown field: host_path'
    Assert-PluriBotEqual (& $read '{"schema_version":1,"host":"codex","claude":{"account":"a@b"}}' -Seed).HostKind 'codex' 'A valid seed did not read.'
}

Invoke-PluriBotCase 'configure machine config read, write, concurrent change and reset' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'configure-machine') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $path = Get-PluriBotStorePath 'machine-config.json'
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Status 'absent' 'A missing machine config did not read as absent.'
        $null = Set-PluriBotMachineField -Field 'claude.model' -Value 'opus'
        $null = Set-PluriBotMachineField -Field 'codex.effort' -Value 'high'
        $read = Read-PluriBotMachineConfig
        Assert-PluriBotTrue ($read.Status -ceq 'valid' -and $read.Config.Hosts['claude'].Model -ceq 'opus' -and $read.Config.Hosts['codex'].Effort -ceq 'high') 'Two writes of different fields did not both survive.'
        # A change written between this window's read and its write is kept, since every write re-reads inside the lock.
        [IO.File]::WriteAllText($path, '{"schema_version":1,"claude":{"model":"opus","effort":"low"},"codex":{"effort":"high"}}' + "`r`n")
        $null = Set-PluriBotMachineField -Field 'claude.account' -Value 'a@b.c'
        $read = Read-PluriBotMachineConfig
        Assert-PluriBotTrue ($read.Config.Hosts['claude'].Effort -ceq 'low' -and $read.Config.Hosts['claude'].Account -ceq 'a@b.c') 'A concurrent change to another field was lost.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'claude.effort' -Value 'ultra' } ([FormatException]) 'An invalid effort was written.' 'The effort must be one of low, medium, high, xhigh, max.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'claude.account' -Value 'bad' } ([FormatException]) 'An invalid account was written.' 'The account must be an email address of 3 to 254 printable characters with one @.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'codex.account' -Value 'a@b.c' } ([FormatException]) 'A Codex account was written.' 'Unknown machine config field: codex.account'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'host_path' -Value 'C:\x\claude.exe' } ([InvalidOperationException]) 'A host path was written without a host.' 'Set the host before its path.'
        $tools = Join-Path $script:ScratchRoot 'configure-machine/tools'
        $stub = New-PluriBotClaudeAuthStub -Directory $tools -Body @('exit /b 0')
        $null = Set-PluriBotMachineField -Field 'host' -Value 'claude'
        $null = Set-PluriBotMachineField -Field 'host_path' -Value $stub
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Config.HostPath $stub 'An existing host path was not written.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'host_path' -Value (Join-Path $tools 'missing/claude.exe') } ([FormatException]) 'A host path to a missing executable was written.' 'The host path must be the full path of an existing claude executable, not a folder or link; install the host before setting its path.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'host_path' -Value $tools } ([FormatException]) 'A folder was written as the host path.' 'The host path must be the full path of an existing claude executable, not a folder or link; install the host before setting its path.'
        # The host and its path are one unit.
        $null = Set-PluriBotMachineField -Field 'host' -Value 'codex'
        $read = Read-PluriBotMachineConfig
        Assert-PluriBotTrue ($read.Config.HostKind -ceq 'codex' -and $null -eq $read.Config.HostPath) 'Changing the host kept the other host''s path.'
        $null = Set-PluriBotMachineField -Field 'host' -Value 'claude'
        $null = Set-PluriBotMachineField -Field 'host_path' -Value $stub
        $null = Set-PluriBotMachineField -Field 'host' -Value ''
        $read = Read-PluriBotMachineConfig
        Assert-PluriBotTrue ($null -eq $read.Config.HostKind -and $null -eq $read.Config.HostPath -and $read.Config.Hosts['claude'].Model -ceq 'opus') 'Clearing the host did not clear its path, or cleared other fields.'
        # An invalid file refuses writes and launches, and is kept as a backup when reset; a second reset replaces the earlier backup.
        [IO.File]::WriteAllText($path, '{"schema_version":1,"bogus":1}')
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Status 'invalid' 'An invalid machine config did not read as invalid.'
        Assert-PluriBotThrows { $null = Set-PluriBotMachineField -Field 'claude.model' -Value 'x' } ([InvalidOperationException]) 'A write to an invalid machine config was accepted.' 'machine-config.json has an unknown field: bogus'
        Assert-PluriBotThrows { $null = Resolve-PluriBotLaunchConfiguration } ([IO.InvalidDataException]) 'A launch with an invalid machine config was not refused.' 'machine-config.json has an unknown field: bogus'
        Assert-PluriBotEqual (Reset-PluriBotMachineConfig) 'reset' 'The reset did not replace an invalid file.'
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) '{"schema_version":1,"bogus":1}' 'The reset did not keep the invalid file as its backup.'
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path).Trim()) '{"schema_version":1}' 'The reset did not write a file holding only schema_version 1.'
        [IO.File]::WriteAllText($path, '{"schema_version":1,"second":1}')
        $null = Reset-PluriBotMachineConfig
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) '{"schema_version":1,"second":1}' 'A second reset did not replace the earlier backup.'
        # A reset that cannot replace the file leaves it and its earlier backup as they were.
        [IO.File]::WriteAllText($path, '{"schema_version":1,"third":1}')
        $held = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try { Assert-PluriBotThrows { $null = Reset-PluriBotMachineConfig } ([IO.IOException]) 'A reset replaced a file that Windows holds.' 'Atomic replacement failed' }
        finally { $held.Dispose() }
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path)) '{"schema_version":1,"third":1}' 'The failed reset changed the file.'
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) '{"schema_version":1,"second":1}' 'The failed reset replaced the earlier backup.'
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath (Split-Path -Parent $path) -Force -Filter '*.rollback-*').Count 0 'The failed reset left a copy of the earlier backup behind.'
        $null = Reset-PluriBotMachineConfig
        Assert-PluriBotEqual (Reset-PluriBotMachineConfig) 'not-needed' 'A reset of a valid file changed it.'
        Remove-Item -LiteralPath $path
        Assert-PluriBotEqual (Reset-PluriBotMachineConfig) 'written' 'A reset of an absent file did not write one.'
        [IO.File]::WriteAllText($path, '{"schema_version":1,"x":"' + ('a' * 70000) + '"}')
        $read = Read-PluriBotMachineConfig
        Assert-PluriBotTrue ($read.Status -ceq 'invalid' -and $read.Error.StartsWith('it is larger than ', [StringComparison]::Ordinal)) "An oversized machine config did not read as invalid for its size: $($read.Status) $($read.Error)"
        $null = Reset-PluriBotMachineConfig
        # A file that cannot be read for the backup is never replaced.
        Remove-Item -LiteralPath $path
        New-Item -ItemType Directory -Force $path | Out-Null
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Status 'unreadable' 'A folder in place of the machine config did not read as unreadable.'
        Assert-PluriBotThrows { $null = Reset-PluriBotMachineConfig } ([InvalidOperationException]) 'A reset replaced a file it could not read.' 'so it cannot be kept as a backup.'
        Assert-PluriBotTrue (Test-Path -LiteralPath $path -PathType Container) 'A refused reset changed the unreadable path.'
        Remove-Item -LiteralPath $path
    }
}

Invoke-PluriBotCase 'configure effective config precedence' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'configure-precedence') -Action {
        $machine = ConvertFrom-PluriBotMachineConfig -Bytes (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"claude":{"model":"machine-model","account":"m@x.y"}}')
        $seed = ConvertFrom-PluriBotMachineConfig -Seed -Bytes (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"claude":{"model":"seed-model","effort":"high","account":"s@x.y"},"codex":{"effort":"low"}}')
        $saved = @{ Model = $env:PLURI_BOT_CLAUDE_MODEL; Effort = $env:PLURI_BOT_CLAUDE_EFFORT }
        try {
            $env:PLURI_BOT_CLAUDE_MODEL = $null
            $env:PLURI_BOT_CLAUDE_EFFORT = $null
            $result = Get-PluriBotModelConfiguration -Kind 'claude' -Machine $machine -Seed $seed
            Assert-PluriBotTrue ($result.Model -ceq 'machine-model' -and $result.Effort -ceq 'high' -and $result.Account -ceq 'm@x.y' -and $result.AccountSource -ceq 'machine config') 'Machine config did not win over the seed field by field.'
            $result = Get-PluriBotModelConfiguration -Kind 'claude' -Machine $null -Seed $seed
            Assert-PluriBotTrue ($result.Model -ceq 'seed-model' -and $result.AccountSource -ceq 'seed') 'The seed did not supply unset fields.'
            $env:PLURI_BOT_CLAUDE_MODEL = 'env-model'
            $env:PLURI_BOT_CLAUDE_EFFORT = 'LOW'
            $result = Get-PluriBotModelConfiguration -Kind 'claude' -Machine $machine -Seed $seed
            Assert-PluriBotTrue ($result.Model -ceq 'env-model' -and $result.Effort -ceq 'low') 'The environment did not win over machine config.'
            # An invalid environment value is warned about and then counts as unset.
            $env:PLURI_BOT_CLAUDE_MODEL = '-bad'
            $env:PLURI_BOT_CLAUDE_EFFORT = 'huge'
            $result = Get-PluriBotModelConfiguration -Kind 'claude' -Machine $machine -Seed $seed
            Assert-PluriBotTrue ($result.Model -ceq 'machine-model' -and $result.Effort -ceq 'high') 'An invalid environment value did not fall through to machine config and the seed.'
            $env:PLURI_BOT_CLAUDE_MODEL = $null
            $env:PLURI_BOT_CLAUDE_EFFORT = $null
            $result = Get-PluriBotModelConfiguration -Kind 'codex' -Machine $machine -Seed $seed
            Assert-PluriBotTrue ($result.Effort -ceq 'low' -and $null -eq $result.Account) 'The other host''s settings leaked into a Codex launch.'
            $result = Get-PluriBotModelConfiguration -Kind 'claude'
            Assert-PluriBotTrue ($result.Model -ceq '' -and $result.Effort -ceq 'medium') 'The defaults changed.'
        }
        finally { $env:PLURI_BOT_CLAUDE_MODEL = $saved.Model; $env:PLURI_BOT_CLAUDE_EFFORT = $saved.Effort }
    }
}

Invoke-PluriBotCase 'configure host resolution by source' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'configure-host') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $path = Get-PluriBotStorePath 'machine-config.json'
        $tools = Join-Path $script:ScratchRoot 'configure-host/tools'
        $stub = New-PluriBotClaudeAuthStub -Directory $tools -Body @('exit /b 0')
        $saved = $env:PLURI_BOT_AGENT_HOST
        try {
            $env:PLURI_BOT_AGENT_HOST = $null
            [IO.File]::WriteAllText($path, '{"schema_version":1,"host":"claude","host_path":"' + $stub.Replace('\', '\\') + '"}')
            $launch = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotTrue ($launch.Agent.Kind -ceq 'claude' -and $launch.Agent.Command -ceq $stub) 'A machine config host path was not used.'
            # An explicit environment host is never redirected by machine config.
            $other = New-PluriBotClaudeAuthStub -Directory (Join-Path $tools 'other') -Body @('exit /b 0')
            $env:PLURI_BOT_AGENT_HOST = $other
            Assert-PluriBotEqual (Resolve-PluriBotLaunchConfiguration).Agent.Command $other 'The environment host was redirected.'
            $env:PLURI_BOT_AGENT_HOST = 'not-a-host'
            Assert-PluriBotThrows { $null = Resolve-PluriBotLaunchConfiguration } ([IO.InvalidDataException]) 'An invalid PLURI_BOT_AGENT_HOST did not refuse.' 'PLURI_BOT_AGENT_HOST is invalid or its requested agent is unavailable. Choose installed Codex or Claude Code.'
            $env:PLURI_BOT_AGENT_HOST = $null
            Remove-Item -LiteralPath $stub
            $message = Get-PluriBotTestRefusal { Resolve-PluriBotLaunchConfiguration }
            Assert-PluriBotTrue ($message.Contains('no longer names an existing executable') -and $message.Contains('machine config')) "A removed host path did not refuse naming machine config: $message"
            [IO.File]::WriteAllText($path, '{"schema_version":1,"host":"codex"}')
            $savedPath = $env:PATH
            try {
                $env:PATH = [Environment]::GetFolderPath('System')
                $message = Get-PluriBotTestRefusal { Resolve-PluriBotLaunchConfiguration }
                Assert-PluriBotTrue ($message.Contains('not installed') -and $message.Contains('machine config')) "A configured host that is not installed did not refuse: $message"
            }
            finally { $env:PATH = $savedPath }
            # A machine config host that is not the effective one is not checked.
            $env:PLURI_BOT_AGENT_HOST = $other
            Assert-PluriBotEqual (Resolve-PluriBotLaunchConfiguration).Agent.Command $other 'A configured host was checked though the environment chose another.'
        }
        finally { $env:PLURI_BOT_AGENT_HOST = $saved; Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue }
    }
}

Invoke-PluriBotCase 'configure account check branches' {
    $root = Join-Path $script:ScratchRoot 'configure-account'
    $check = { param($Body) Get-PluriBotTestRefusal { Assert-PluriBotClaudeAccount -Command (New-PluriBotClaudeAuthStub -Directory $root -Body $Body) -Account 'person@example.com' -Source 'machine config' } }
    Assert-PluriBotEqual (& $check @('echo {"loggedIn":true,"email":"Person@Example.COM"}')) '' 'A matching account ignoring case was refused.'
    Assert-PluriBotEqual (& $check @('if not %1%2%3=="auth""status""--json" exit /b 9', 'echo {"loggedIn":true,"email":"person@example.com"}')) '' 'The account check did not quote each argument for a batch host.'
    foreach ($case in @(
        @(@('echo {"loggedIn":true,"email":"other@example.com"}'), 'signed in as other@example.com'),
        @(@('echo {"loggedIn":false}'), 'not signed in'),
        @(@('echo {"loggedIn":true}'), 'reported no email'),
        @(@('echo not json'), 'could not be read as JSON'),
        @(@('echo {"loggedIn":true,"email":"person@example.com"}', 'exit /b 3'), 'exit code 3'))) {
        $message = & $check $case[0]
        Assert-PluriBotTrue $message.Contains($case[1]) "The account check did not refuse with '$($case[1])': $message"
    }
    # A host that never exits, and one that exits while a descendant keeps its output open, are stopped at the bound with their
    # process trees and refuse. Each tree is a ping to its own address, so a survivor is found by its command line.
    $survivors = { param($Address) @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'PING.EXE'" | Where-Object { $null -ne $_.CommandLine -and $_.CommandLine.Contains($Address) }).Count }
    foreach ($case in @(
        @('127.0.0.71', @('start /b ping -n 120 127.0.0.71', 'ping -n 120 127.0.0.71 >nul'), 'that never exits'),
        @('127.0.0.72', @('start /b ping -n 120 127.0.0.72', 'exit /b 0'), 'that exits while a descendant holds its output'))) {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $message = & $check $case[1]
        Assert-PluriBotTrue ($message.Contains('did not finish within 30 seconds') -and $timer.Elapsed.TotalSeconds -lt 60) "An account check $($case[2]) did not refuse within the bound: $message"
        Start-Sleep -Seconds 2
        Assert-PluriBotEqual (& $survivors $case[0]) 0 "An account check $($case[2]) left its process tree running."
    }
}

Invoke-PluriBotCase 'configure approval mode arguments on both hosts and both session kinds' {
    $saved = @{ Agent = (Get-Variable -Name PluriBotSelectedAgent -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    try {
        foreach ($case in @(
            @('default', 'claude', '--add-dir M --effort medium --'),
            @('manual', 'claude', '--add-dir M --permission-mode manual --effort medium --'),
            @('auto', 'claude', '--add-dir M --permission-mode auto --effort medium --'),
            @('default', 'codex', '--config model_reasoning_effort="medium" -C G --add-dir M'),
            @('auto', 'codex', '--approve-for-me --config model_reasoning_effort="medium" -C G --add-dir M'))) {
            $json = '{"mission_id":"x","rerun":false,"approval_mode":"' + $case[0] + '"}'
            $script:PluriBotExecutingIdentity = [pscustomobject]@{ Project = (ConvertFrom-PluriBotProjectConfig -Bytes (ConvertTo-PluriBotTestJsonBytes $json) -Strict); Seed = $null; State = $null }
            $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = $case[1]; Command = $case[1]; Model = ''; Effort = 'medium' }
            # A game session and a plain session build their arguments the same way, with their own directories.
            Assert-PluriBotEqual ([string]::Join(' ', @(Get-PluriBotAgentPrefixArguments -Agent $case[1] -GameDirectory 'G' -MachineDirectory 'M'))) $case[2] "The $($case[0]) arguments on $($case[1]) differ."
        }
        $message = Get-PluriBotTestRefusal { Assert-PluriBotApprovalModeSupported -Kind 'codex' -Mode 'manual' }
        Assert-PluriBotTrue ($message.Contains('Codex cannot enforce') -and $message.Contains('nothing was launched')) "Codex manual was not refused: $message"
        foreach ($mode in @('default', 'auto')) { Assert-PluriBotEqual (Get-PluriBotTestRefusal { Assert-PluriBotApprovalModeSupported -Kind 'codex' -Mode $mode }) '' "Codex $mode was refused." }
        foreach ($mode in $script:PluriBotApprovalModes) { Assert-PluriBotEqual (Get-PluriBotTestRefusal { Assert-PluriBotApprovalModeSupported -Kind 'claude' -Mode $mode }) '' "Claude Code $mode was refused." }
        foreach ($flag in @('bypassPermissions', '--dangerously-skip-permissions', '--allow-dangerously-skip-permissions', '--dangerously-bypass-approvals-and-sandbox')) {
            Assert-PluriBotTrue (-not (Get-PluriBotUpdaterInstructionText).Contains($flag)) "The engine passes $flag."
        }
    }
    finally { $script:PluriBotSelectedAgent = $saved.Agent; $script:PluriBotExecutingIdentity = $saved.Identity }
}

Invoke-PluriBotCase 'configure codex refusal remedies follow the copy' {
    $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Path = $script:PluriBotPackagePath; Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue); PathVar = $env:PATH }
    try {
        $script:PluriBotExecutingIdentity = $script:CandidateIdentity
        $script:PluriBotPackagePath = $null
        $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
        $tools = Join-Path $script:ScratchRoot 'configure-remedies/tools'
        $null = New-PluriBotClaudeAuthStub -Directory $tools -Body @('exit /b 0')
        $env:PATH = $tools + ';' + [Environment]::GetFolderPath('System')
        $message = Get-PluriBotTestRefusal { Assert-PluriBotApprovalModeSupported -Kind 'codex' -Mode 'manual' }
        Assert-PluriBotTrue ($message.Contains('--host claude') -and -not $message.Contains('change the mission''s approval mode')) "Under a refused package write the remedies were wrong: $message"
        $env:PATH = [Environment]::GetFolderPath('System')
        $message = Get-PluriBotTestRefusal { Assert-PluriBotApprovalModeSupported -Kind 'codex' -Mode 'manual' }
        Assert-PluriBotTrue ($message.Contains('Claude Code is not installed') -and -not $message.Contains('--host claude')) "Without Claude Code the refusal named its remedies: $message"
    }
    finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotPackagePath = $saved.Path; $script:PluriBotStartup = $saved.Startup; $env:PATH = $saved.PathVar }
}

Invoke-PluriBotCase 'configure seed grammar follows the strict and framing readings' {
    $seeded = New-PluriBotProjectJsonBytes -ProjectJson '{"mission_id":"dlss5","rerun":true,"approval_mode":"default"}' -Extra ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"claude","claude":{"account":"a@b.c"}}') })
    $identity = Get-PluriBotBootstrapIdentity -Bytes $seeded -Strict
    Assert-PluriBotTrue ($null -ne $identity.Seed -and $identity.Seed.Hosts['claude'].Account -ceq 'a@b.c') 'A seed was not read by the strict reading.'
    $malformed = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"claude","host_path":"C:\\x\\claude.exe"}') })
    Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $malformed -Strict } ([FormatException]) 'The strict reading accepted a seed carrying host_path.' 'SEED.json has an unknown field: host_path'
    $framing = Get-PluriBotBootstrapIdentity -Bytes $malformed
    Assert-PluriBotTrue ($framing.MissionFiles.Contains('SEED.json') -and $null -eq $framing.Seed) 'The framing reading read the seed''s content.'
    Assert-PluriBotTrue (Test-PluriBotMissionFileRole 'SEED.json') 'SEED.json is not a mission file.'
    # --dump-payload still extracts a seed the strict reading refuses.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'configure-seed-dump'
    [IO.File]::WriteAllBytes($fixture.Updater, $malformed)
    $folder = Join-Path $fixture.Root 'dump'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--dump-payload', $folder)
    Assert-PluriBotEqual $process.ExitCode 0 "Dumping a package with a malformed seed failed: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes((Join-Path $folder 'SEED.json')), [byte[]]$framing.MissionFiles['SEED.json'])) 'The dump did not extract the malformed seed as embedded.'
}

Invoke-PluriBotCase 'configure seed validation at launch' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'configure-seed-launch') -Action {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
        $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Launch = $script:PluriBotLaunchConfiguration; Host = $env:PLURI_BOT_AGENT_HOST; PathVar = $env:PATH; Path = $script:PluriBotPackagePath }
        try {
            $tools = Join-Path $script:ScratchRoot 'configure-seed-launch/tools'
            $stub = New-PluriBotClaudeAuthStub -Directory $tools -Body @('echo {"loggedIn":true,"email":"seed@x.y"}')
            $env:PATH = $tools + ';' + [Environment]::GetFolderPath('System')
            $env:PLURI_BOT_AGENT_HOST = $null
            $script:PluriBotPackagePath = $null
            $seed = { param($Json) Get-PluriBotBootstrapIdentity -Strict -Bytes (New-PluriBotProjectJsonBytes -ProjectJson '{"mission_id":"dlss5","rerun":false}' -Extra ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes $Json) })) }
            $script:PluriBotExecutingIdentity = & $seed '{"schema_version":1,"host":"claude","claude":{"account":"seed@x.y"}}'
            $null = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotEqual (Select-PluriBotAgent).Command $stub 'A valid seeded host and account were not used.'
            $script:PluriBotExecutingIdentity = & $seed '{"schema_version":1,"host":"claude","claude":{"account":"other@x.y"}}'
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue ($message.Contains('The seed expects') -and $message.Contains('other@x.y')) "A failing seeded account did not refuse naming the seed: $message"
            $script:PluriBotExecutingIdentity = & $seed '{"schema_version":1,"host":"codex"}'
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue ($message.Contains('seed names the codex host') -and $message.Contains('Override the host in machine config')) "A seeded host that is not installed did not refuse naming the seed: $message"
            Assert-PluriBotTrue (-not $message.Contains('rebake')) "The seed refusal offered a package write the copy does not allow: $message"
            # Overriding by a higher source skips the seed field: the environment here, machine config below.
            $env:PLURI_BOT_AGENT_HOST = $stub
            $null = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotEqual (Select-PluriBotAgent).Command $stub 'An environment host did not skip the seeded host.'
            $env:PLURI_BOT_AGENT_HOST = $null
            $null = Set-PluriBotMachineField -Field 'host' -Value 'claude'
            $null = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotEqual (Select-PluriBotAgent).Command $stub 'A machine config host did not skip the seeded host.'
            # The other host's seed fields are not checked.
            $script:PluriBotExecutingIdentity = & $seed '{"schema_version":1,"codex":{"model":"gpt-6-sol"},"claude":{"account":"seed@x.y"}}'
            $null = Resolve-PluriBotLaunchConfiguration
            $selected = Select-PluriBotAgent
            Assert-PluriBotTrue ($selected.Kind -ceq 'claude' -and $selected.Model -ceq '') 'The other host''s seed fields were used or checked.'
        }
        finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotLaunchConfiguration = $saved.Launch; $env:PLURI_BOT_AGENT_HOST = $saved.Host; $env:PATH = $saved.PathVar; $script:PluriBotPackagePath = $saved.Path }
    }
}

Invoke-PluriBotCase 'configure seed refusal names package remedies only where package writes are allowed' {
    Invoke-PluriBotPackageInteraction -Name 'configure-seed-remedy' -Bytes (New-PluriBotProjectJsonBytes -ProjectJson '{"mission_id":"dlss5","rerun":true}' -Extra ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"codex"}') })) -Action {
        param($packagePath, $game)
        $saved = @{ Host = $env:PLURI_BOT_AGENT_HOST; PathVar = $env:PATH; Path = $script:PluriBotPackagePath; Launch = $script:PluriBotLaunchConfiguration }
        try {
            $env:PLURI_BOT_AGENT_HOST = $null
            $env:PATH = [Environment]::GetFolderPath('System')
            $script:PluriBotPackagePath = $packagePath
            $null = Resolve-PluriBotLaunchConfiguration
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue $message.Contains('remove or rebake the seed') "An editable copy's seed refusal did not offer the seed remedy: $message"
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue (-not $message.Contains('rebake') -and $message.Contains('machine config')) "Under the diagnosis condition the seed refusal offered a package write: $message"
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
            $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Strict -Bytes (New-PluriBotPendingUpdateBytes ([IO.File]::ReadAllBytes($packagePath)))
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue ($message.Contains('seed names the codex host') -and -not $message.Contains('rebake')) "With an update record pending the seed refusal offered a package write: $message"
        }
        finally { $env:PLURI_BOT_AGENT_HOST = $saved.Host; $env:PATH = $saved.PathVar; $script:PluriBotPackagePath = $saved.Path; $script:PluriBotLaunchConfiguration = $saved.Launch }
    }
}

Invoke-PluriBotCase 'configure seed remedy and package writes refuse while the Git gate refuses' {
    $fixture = New-PluriBotGitFixture 'configure-gate'
    $seeded = New-PluriBotProjectJsonBytes -ProjectJson '{"mission_id":"dlss5","rerun":true}' -Extra ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"codex"}') })
    [IO.File]::WriteAllBytes($fixture.Updater, $seeded)
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track package')
    # A launch accepts an unstaged mission edit of the tracked package. Staging the edit while the package is open makes the Git gate refuse.
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes $seeded -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)))
    $git = Split-Path -Parent (Get-Command git -CommandType Application | Select-Object -First 1).Source
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $fixture.Root 'LocalAppData') -Action {
        $saved = @{ Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Host = $env:PLURI_BOT_AGENT_HOST; PathVar = $env:PATH; Path = $script:PluriBotPackagePath; Launch = $script:PluriBotLaunchConfiguration }
        try {
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
            $env:PLURI_BOT_AGENT_HOST = $null
            # Git stays reachable so the gate refuses for the staged edit, not for a missing git; Codex is not installed.
            $env:PATH = $git + ';' + [Environment]::GetFolderPath('System')
            $script:PluriBotPackagePath = $fixture.Updater
            $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Strict -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
            $null = Resolve-PluriBotLaunchConfiguration
            Assert-PluriBotEqual (Get-PluriBotSectionWriteBlock $fixture.Updater) '' 'The Git gate refused an unstaged edit of a trusted copy.'
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue $message.Contains('remove or rebake the seed') "Before the edit was staged the seed refusal did not offer the seed remedy: $message"
            [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
            $block = Get-PluriBotSectionWriteBlock $fixture.Updater
            Assert-PluriBotTrue $block.StartsWith('The Git check refuses changes to this package: Updater Git state blocks replacement: M  Game/DLSS5-Bot.cmd', [StringComparison]::Ordinal) "The Git gate did not refuse the staged edit: [$block]"
            $message = Get-PluriBotTestRefusal { Select-PluriBotAgent }
            Assert-PluriBotTrue ($message.Contains('seed names the codex host') -and -not $message.Contains('rebake')) "Under a refusing Git gate the seed refusal offered a package write: $message"
            Assert-PluriBotEqual (Get-PluriBotTestRefusal { Set-PluriBotProjectConfig -Path $fixture.Updater -Change { param($Project) $Project.Rerun = $false } }) $block 'The Git gate did not refuse a project write.'
            Assert-PluriBotEqual (Get-PluriBotTestRefusal { Set-PluriBotSeed -Path $fixture.Updater -Remove }) $block 'The Git gate did not refuse a seed removal.'
        }
        finally { $script:PluriBotStartup = $saved.Startup; $script:PluriBotExecutingIdentity = $saved.Identity; $env:PLURI_BOT_AGENT_HOST = $saved.Host; $env:PATH = $saved.PathVar; $script:PluriBotPackagePath = $saved.Path; $script:PluriBotLaunchConfiguration = $saved.Launch }
    }
}

Invoke-PluriBotCase 'configure project and seed writes are mission edits under the section-write rules' {
    Invoke-PluriBotPackageInteraction -Name 'configure-package-writes' -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)) -Action {
        param($packagePath, $game)
        $before = $script:PluriBotExecutingIdentity.MissionSha256
        Set-PluriBotProjectConfig -Path $packagePath -ExpectMission $before -Change { param($Project) $Project.ApprovalMode = 'auto' }
        $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        Assert-PluriBotTrue ($identity.Project.ApprovalMode -ceq 'auto' -and -not $identity.State.Armed -and $identity.State.MissionEdited -and $identity.MissionSha256 -cne $before) 'A project config change was not a disarming mission edit.'
        $same = $identity.MissionSha256
        Set-PluriBotProjectConfig -Path $packagePath -ExpectMission $same -Change { param($Project) $Project.ApprovalMode = 'auto' }
        Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict).MissionSha256 $same 'An unchanged project write changed the mission hash.'
        Assert-PluriBotThrows { Set-PluriBotProjectConfig -Path $packagePath -ExpectMission $before -Change { param($Project) $Project.Rerun = $false } } ([InvalidOperationException]) 'A project write on a stale mission was accepted.' 'The mission changed in another window. The menu now shows the current mission; review it before trying again.'
        # Seeds are baked from chosen machine config fields, never the host path, and removed again.
        $tools = Join-Path $game 'tools'
        $stub = New-PluriBotClaudeAuthStub -Directory $tools -Body @('exit /b 0')
        $null = Set-PluriBotMachineField -Field 'host' -Value 'claude'
        $null = Set-PluriBotMachineField -Field 'host_path' -Value $stub
        $null = Set-PluriBotMachineField -Field 'claude.account' -Value 'a@b.c'
        Assert-PluriBotThrows { Set-PluriBotSeed -Path $packagePath -Fields @('host_path') } ([FormatException]) 'host_path was baked into a seed.' 'A seed cannot carry host_path.'
        Assert-PluriBotThrows { Set-PluriBotSeed -Path $packagePath -Fields @('codex.model') } ([InvalidOperationException]) 'An unset field was baked into a seed.' 'The machine config has no codex.model to bake.'
        Set-PluriBotSeed -Path $packagePath -Fields @('host', 'claude.account')
        $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        Assert-PluriBotEqual $script:ConfigureUtf8.GetString([byte[]]$identity.MissionFiles['SEED.json']).Trim() '{"schema_version":1,"host":"claude","claude":{"account":"a@b.c"}}' 'The baked seed holds the wrong fields.'
        Set-PluriBotSeed -Path $packagePath -Remove
        Assert-PluriBotTrue (-not (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict).MissionFiles.Contains('SEED.json')) 'The seed was not removed.'
        Assert-PluriBotThrows { Set-PluriBotSeed -Path $packagePath -Remove } ([InvalidOperationException]) 'Removing an absent seed was accepted.' 'This package carries no seed.'
        # Under the diagnosis condition, with an update record pending, or on the shared copy, package writes refuse; machine writes still work.
        $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
        Assert-PluriBotThrows { Set-PluriBotProjectConfig -Path $packagePath -Change { param($Project) $Project.Rerun = $false } } ([InvalidOperationException]) 'A project write under the diagnosis condition was accepted.' 'A startup check failed, so the package cannot be changed until Git works and DLSS5-Bot.cmd is launched again.'
        $null = Set-PluriBotMachineField -Field 'claude.model' -Value 'opus'
        $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
        [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPendingUpdateBytes ([IO.File]::ReadAllBytes($packagePath))))
        $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        Assert-PluriBotThrows { Set-PluriBotProjectConfig -Path $packagePath -Change { param($Project) $Project.Rerun = $false } } ([InvalidOperationException]) 'A project write with an update pending was accepted.' 'An update is waiting for acknowledgement in the what''s-changed box.'
        $slot = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        [IO.File]::WriteAllBytes($slot, $script:CandidateBytes)
        $script:PluriBotExecutingIdentity = $script:CandidateIdentity
        Assert-PluriBotThrows { Set-PluriBotProjectConfig -Path $slot -Change { param($Project) $Project.Rerun = $false } } ([InvalidOperationException]) 'A project write on the shared copy was accepted.' 'This is the shared AppData copy, which is never armed or edited. Copy DLSS5-Bot.cmd elsewhere to use it.'
    }
}

Invoke-PluriBotCase 'configure explode and absorb carry SEED.json' {
    $seedBytes = ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"codex"}'
    Invoke-PluriBotPackageInteraction -Name 'configure-seed-explode' -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'SEED.json' = $seedBytes }) -State (New-PluriBotStateLines)) -Action {
        param($packagePath, $game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotExplode -Path $packagePath -Headless) 0 'Explode failed.'
        Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes((Join-Path $game 'SEED.json')), [byte[]]$seedBytes)) 'Explode did not write SEED.json.'
        $folder = Join-Path $game 'drop'
        New-Item -ItemType Directory -Force $folder | Out-Null
        [IO.File]::WriteAllText((Join-Path $folder 'SEED.json'), '{"schema_version":1,"host":"claude"}' + "`r`n")
        $identity = $script:PluriBotExecutingIdentity
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $packagePath -Files @((Join-Path $folder 'SEED.json')) -Headless -Expect $identity) 0 'Absorb refused a seed.'
        Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict).Seed.HostKind 'claude' 'Absorb did not embed SEED.json.'
        [IO.File]::WriteAllText((Join-Path $folder 'SEED.json'), '{"schema_version":1,"host":"claude","host_path":"C:\\x\\claude.exe"}' + "`r`n")
        $identity = $script:PluriBotExecutingIdentity
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $packagePath -Files @((Join-Path $folder 'SEED.json')) -Headless -Expect $identity) 8 'Absorb accepted a seed carrying host_path.'
        Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('SEED.json has an unknown field: host_path') "The seed carrying host_path was refused for another reason: $(Get-PluriBotConsoleText)"
    }
}

Invoke-PluriBotCase 'configure header shows the role, target, approval mode and seed notice' {
    Invoke-PluriBotPackageInteraction -Name 'configure-header' -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'SEED.json' = (ConvertTo-PluriBotTestJsonBytes '{"schema_version":1,"host":"codex"}') }) -State (New-PluriBotStateLines)) -Action {
        param($packagePath, $game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotHeader -Identity $script:PluriBotExecutingIdentity -Path $packagePath
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains('Location: dev') -and $text.Contains('within 2 folder levels')) "The header did not show the dev role and target: $text"
        Assert-PluriBotTrue $text.Contains('Approval mode: default') 'The header did not show the approval mode.'
        Assert-PluriBotTrue $text.Contains('identifying data') 'The header did not show the seed notice.'
        New-PluriBotTargetExecutable $game
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotHeader -Identity $script:PluriBotExecutingIdentity -Path $packagePath
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Location: target') 'The header did not re-evaluate the role.'
    }
}

Invoke-PluriBotCase 'configure execute refuses outside a target and diagnose is not gated' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'configure-execute-target' -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
    $started = Join-Path $fixture.StubRoot 'started.txt'
    $environment = @{ PLURI_BOT_TEST_STARTED_PATH = $started }
    # A first launch inside the target records trust for the copy, which the later diagnosis-only launch requires. A launch whose
    # stub agent only records its start ends with its notification channel retained and a nonzero exit, so these cases judge
    # only whether the agent started.
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment
    Assert-PluriBotTrue (Test-Path -LiteralPath $started) "Execute inside the target did not start the agent (exit $($process.ExitCode)): $($process.StandardOutput) $($process.StandardError)"
    Remove-Item -LiteralPath $started
    Remove-Item -Recurse -Force (Join-Path $fixture.Game 'bin')
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment
    Assert-PluriBotEqual $process.ExitCode 8 "Execute outside a target did not refuse: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue $process.StandardOutput.Contains('not a target of the mission') 'The refusal did not name the target.'
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'An agent started outside a target.'
    $null = Set-PluriBotFixtureArmed $fixture
    $task = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('a task') -Environment $environment
    Assert-PluriBotProcessRefused $task 8 'A command-line task outside a target did not refuse.' 'Execute refused: this folder is not a target of the mission: '
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'A task agent started outside a target.'
    # An empty .git directory is Git metadata git cannot inspect, so the launch becomes diagnosis-only, which the target does not gate.
    New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null
    $diagnose = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments (Get-PluriBotDiagnoseArguments $fixture) -Environment $environment
    Assert-PluriBotTrue (Test-Path -LiteralPath $started) "Diagnose outside a target did not start the agent (exit $($diagnose.ExitCode)): $($diagnose.StandardOutput) $($diagnose.StandardError)"
}

Invoke-PluriBotCase 'configure launches apply the approval mode and the account check on execute, a task and diagnose' {
    # The stub answers the account check, and otherwise records the permission arguments, which follow --add-dir and --model.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'configure-launch-approval' -StubBody @(
        'if "%~1"=="auth" (',
        'echo {"loggedIn":true,"email":"%PLURI_BOT_TEST_EMAIL%"}',
        'exit /b 0',
        ')',
        'echo %~5 %~6>>"%PLURI_BOT_TEST_ARGS_PATH%"'
    )
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotProjectJsonBytes -ProjectJson '{"mission_id":"dlss5","rerun":true,"approval_mode":"manual"}'))
    # The variant is no recorded release, so its engine is trusted as a copy edited from one would have it.
    Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    New-Item -ItemType Directory -Force $fixture.MachineDirectory | Out-Null
    [IO.File]::WriteAllText((Join-Path $fixture.MachineDirectory 'machine-config.json'), '{"schema_version":1,"claude":{"account":"person@example.com"}}')
    $argsPath = Join-Path $fixture.StubRoot 'args.txt'
    $match = @{ PLURI_BOT_TEST_EMAIL = 'Person@Example.com'; PLURI_BOT_TEST_ARGS_PATH = $argsPath }
    $other = @{ PLURI_BOT_TEST_EMAIL = 'other@example.com'; PLURI_BOT_TEST_ARGS_PATH = $argsPath }
    $recorded = { if (Test-Path -LiteralPath $argsPath) { @([IO.File]::ReadAllLines($argsPath) | Where-Object { $_.Trim().Length -gt 0 }) } else { @() } }
    $launches = @(
        @{ Name = 'Execute'; Arguments = $null },
        @{ Name = 'a command-line task'; Arguments = @('a task') },
        @{ Name = 'Diagnose'; Arguments = 'diagnose' })
    $count = 0
    foreach ($launch in $launches) {
        if ($launch.Arguments -ceq 'diagnose') { New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null }
        foreach ($case in @(@($match, $true), @($other, $false))) {
            if ($null -eq $launch.Arguments) { $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $case[0] }
            else {
                $arguments = if ($launch.Arguments -ceq 'diagnose') { Get-PluriBotDiagnoseArguments $fixture } else { $null = Set-PluriBotFixtureArmed $fixture; $launch.Arguments }
                $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments $arguments -Environment $case[0]
            }
            if ($case[1]) {
                # The launch ends with its notification channel retained and a nonzero exit; only the start and its arguments are judged.
                $count++
                $lines = @(& $recorded)
                Assert-PluriBotTrue ($lines.Count -eq $count -and $lines[-1].Trim() -ceq '--permission-mode manual') "$($launch.Name) did not start the agent with the manual approval mode (exit $($process.ExitCode)): $($lines -join ' | ') $($process.StandardOutput) $($process.StandardError)"
            }
            else {
                Assert-PluriBotTrue ($process.ExitCode -ne 0 -and $process.StandardOutput.Contains('signed in as other@example.com')) "$($launch.Name) with another account was not refused: $($process.StandardOutput)"
                Assert-PluriBotEqual @(& $recorded).Count $count "$($launch.Name) started the agent though the account differed."
            }
        }
    }
}

Invoke-PluriBotCase 'configure default host prompt appears only after the earlier launch checks pass' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'configure-default-host' -StubBody @('echo started>"%PLURI_BOT_TEST_STARTED_PATH%"')
    $started = Join-Path $fixture.StubRoot 'started.txt'
    # No launch argument, environment variable, machine config or seed names a host; only the stub Claude Code is on PATH.
    $pwsh = Split-Path -Parent (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
    $environment = @{ PLURI_BOT_AGENT_HOST = $null; PATH = ($fixture.StubRoot + ';' + $pwsh + ';' + [Environment]::GetFolderPath('System')); PLURI_BOT_TEST_STARTED_PATH = $started }
    $prompt = 'PLURI_BOT_AGENT_HOST is unset'
    $bin = Join-Path $fixture.Game 'bin'
    $saved = Join-Path $fixture.Root 'bin-saved'
    Move-Item -LiteralPath $bin -Destination $saved
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment
    Assert-PluriBotTrue ($process.ExitCode -ne 0 -and $process.StandardOutput.Contains('not a target of the mission') -and -not $process.StandardOutput.Contains($prompt)) "A failing target did not end the launch before the host prompt: $($process.StandardOutput)"
    Move-Item -LiteralPath $saved -Destination $bin
    New-Item -ItemType Directory -Force $fixture.MachineDirectory | Out-Null
    $config = Join-Path $fixture.MachineDirectory 'machine-config.json'
    [IO.File]::WriteAllText($config, '{"schema_version":1,"bogus":1}')
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment
    Assert-PluriBotTrue ($process.ExitCode -ne 0 -and $process.StandardOutput.Contains('machine config') -and -not $process.StandardOutput.Contains($prompt)) "An invalid machine config did not end the launch before the host prompt: $($process.StandardOutput)"
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $started)) 'An agent started after an earlier launch check refused.'
    Remove-Item -LiteralPath $config
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment
    # The launch ends with its notification channel retained and a nonzero exit; only the prompt and the start are judged.
    Assert-PluriBotTrue ($process.StandardOutput.Contains($prompt) -and (Test-Path -LiteralPath $started)) "With no source naming a host, the default host choice did not run (exit $($process.ExitCode), started $(Test-Path -LiteralPath $started)): $($process.StandardOutput) $($process.StandardError)"
}

Invoke-PluriBotCase 'configure headless requests' {
    Invoke-PluriBotPackageInteraction -Name 'configure-headless' -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines)) -Action {
        param($packagePath, $game)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $request = Join-Path $game 'request.json'
        $send = {
            param([string]$Json, $Expect = $script:PluriBotExecutingIdentity)
            [IO.File]::WriteAllText($request, $Json)

            return Invoke-PluriBotPackageItem -Path $packagePath -Request ([pscustomobject]@{ Item = '--internal-configure'; Expect = (ConvertFrom-PluriBotExpectationToken (Get-PluriBotExpectationToken $Expect)); Folder = $request })
        }
        $refuse = {
            param([string]$Json, [string]$Reason, [string]$Message, $Expect = $script:PluriBotExecutingIdentity)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Assert-PluriBotEqual (& $send $Json $Expect) 8 $Message
            Assert-PluriBotTrue (Get-PluriBotConsoleText).Contains('Refused: ' + $Reason) "$Message It was refused for another reason than [$Reason]: $(Get-PluriBotConsoleText)"
        }
        Assert-PluriBotEqual (& $send '{"action":"set-machine","field":"claude.model","value":"opus"}') 0 'A headless machine write failed.'
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Config.Hosts['claude'].Model 'opus' 'The headless machine write did not land.'
        Assert-PluriBotEqual (& $send '{"action":"set-machine","field":"claude.model","value":null}') 0 'A headless clear failed.'
        & $refuse '{"action":"set-machine","field":"claude.effort","value":"ultra"}' 'The effort must be one of low, medium, high, xhigh, max.' 'An invalid headless value was accepted.'
        Assert-PluriBotEqual (& $send '{"action":"set-project","approval_mode":"auto","target":null}') 0 'A headless project write failed.'
        $identity = $script:PluriBotExecutingIdentity
        Assert-PluriBotTrue ($identity.Project.ApprovalMode -ceq 'auto' -and $null -eq $identity.Project.Target) 'The headless project write did not land.'
        & $refuse '{"action":"set-project","approval_mode":"allowlist"}' 'Invalid JSON field: approval_mode' 'A headless approval mode outside the grammar was accepted.'
        & $refuse '{"action":"set-project","allowed_tools":["Read"]}' 'The request has an unknown field: allowed_tools' 'A headless allowed_tools field was accepted.'
        Assert-PluriBotEqual (& $send '{"action":"set-project","approval_mode":"manual"}') 0 'A headless approval mode change failed.'
        & $refuse '{"action":"set-project","extra":1}' 'The request has an unknown field: extra' 'An unknown request field was accepted.'
        & $refuse '{"action":"bake-seed","fields":["claude.model"]}' 'The machine config has no claude.model to bake.' 'A seed was baked from an unset field.'
        # A stale mission refuses package writes, but not machine writes, which depend only on the version and engine.
        $stale = [pscustomobject]@{ Version = $identity.Version; EngineSha256 = $identity.EngineSha256; MissionSha256 = ('0' * 64) }
        & $refuse '{"action":"set-project","rerun":false}' 'the package is not the one this command expected.' 'A package write with a stale mission was accepted.' $stale
        Assert-PluriBotEqual (& $send '{"action":"set-machine","field":"codex.effort","value":"low"}' $stale) 0 'A machine write was refused for a stale mission.'
        $wrongEngine = [pscustomobject]@{ Version = $identity.Version; EngineSha256 = ('0' * 64); MissionSha256 = $identity.MissionSha256 }
        & $refuse '{"action":"set-machine","field":"codex.effort","value":"low"}' 'the package is not the one this command expected.' 'A machine write for another engine was accepted.' $wrongEngine
        & $refuse 'not json' 'the configure request cannot be read or is invalid: Exception calling "Parse"' 'An unparseable request was accepted.'
        & $refuse ('{"action":"reset-machine","pad":"' + ('a' * 70000) + '"}') 'the configure request cannot be read or is invalid: Guarded file exceeds its size bound.' 'An oversized request was accepted.'
        # With an update record pending, machine actions are accepted and package actions refuse.
        [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPendingUpdateBytes ([IO.File]::ReadAllBytes($packagePath))))
        $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        Assert-PluriBotEqual (& $send '{"action":"set-machine","field":"codex.effort","value":"high"}') 0 'A machine write was refused while an update was pending.'
        & $refuse '{"action":"set-project","rerun":false}' 'An update is waiting for acknowledgement in the what''s-changed box.' 'A package write was accepted while an update was pending.'
        & $refuse '{"action":"remove-seed"}' 'An update is waiting for acknowledgement in the what''s-changed box.' 'A seed removal was accepted while an update was pending.'
    }
}

Invoke-PluriBotCase 'configure interactive flows' {
    Invoke-PluriBotPackageInteraction -Name 'configure-interactive' -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines)) -Action {
        param($packagePath, $game)
        # Set the Claude model by typing, then leave.
        $keys = @('m', 'Enter') + @('o', 'p', 'u', 's') + @('Enter', 'b', 'Enter')
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole $keys
        Invoke-PluriBotConfigure -Path $packagePath
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Config.Hosts['claude'].Model 'opus' 'The typed model was not saved.'
        # Esc cancels a text entry without changing anything.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('a', 'Enter', 'x', 'Escape', 'b', 'Enter')
        Invoke-PluriBotConfigure -Path $packagePath
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Config.Hosts['claude'].Account $null 'A cancelled entry was saved.'
        # Pasted text counts as text in an entry.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole (@('a', 'Enter') + (Add-PluriBotPastedText -Keys @() -Text 'me@x.y') + @('Enter', 'b', 'Enter'))
        Invoke-PluriBotConfigure -Path $packagePath
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Config.Hosts['claude'].Account 'me@x.y' 'A pasted account was not saved.'
        # Choosing the approval mode is a disarming mission edit after its confirmation-free choice.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('r', 'Enter', 'u', 'Enter', 'b', 'Enter')
        Invoke-PluriBotConfigure -Path $packagePath
        Assert-PluriBotEqual $script:PluriBotExecutingIdentity.Project.ApprovalMode 'auto' 'The approval mode was not changed.'
        # Baking and removing the seed each ask first, and a declined confirmation changes nothing.
        foreach ($answer in @('n', 'y')) {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('s', 'Enter', '1', 'Enter', 'k', 'Enter', $answer, 'Enter', 'b', 'Enter')
            Invoke-PluriBotConfigure -Path $packagePath
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Bake these fields') 'The seed bake did not ask first.'
            Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict).MissionFiles.Contains('SEED.json') ($answer -ceq 'y') "The seed bake answered $answer left the wrong seed state."
        }
        foreach ($answer in @('n', 'y')) {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('d', 'Enter', $answer, 'Enter', 'b', 'Enter')
            Invoke-PluriBotConfigure -Path $packagePath
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Remove the seed from this package?') 'The seed removal did not ask first.'
            Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict).MissionFiles.Contains('SEED.json') ($answer -ceq 'n') "The seed removal answered $answer left the wrong seed state."
        }
        # An invalid machine config offers only the reset among machine items; the reset asks first.
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'machine-config.json'), '{"schema_version":1,"bogus":1}')
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('x', 'Enter', 'y', 'Enter', 'b', 'Enter')
        Invoke-PluriBotConfigure -Path $packagePath
        $text = $script:PluriBotConsole.Output -join "`n"
        # Only the menu shown before the reset counts; after it the machine config is valid again and its fields return.
        $beforeReset = $text.Substring(0, [Math]::Max(0, $text.IndexOf('Replace ', [StringComparison]::Ordinal)))
        Assert-PluriBotTrue (-not $beforeReset.Contains('Set claude.model') -and $beforeReset.Contains('Reset the machine config')) 'An invalid machine config still offered its fields.'
        Assert-PluriBotEqual (Read-PluriBotMachineConfig).Status 'valid' 'The confirmed reset did not run.'
        # On the shared copy, only machine items are offered.
        $slot = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        [IO.File]::WriteAllBytes($slot, $script:CandidateBytes)
        $script:PluriBotExecutingIdentity = $script:CandidateIdentity
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('b', 'Enter')
        Invoke-PluriBotConfigure -Path $slot
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains('never edited') -and -not $text.Contains('Set the approval mode') -and $text.Contains('Set claude.model')) 'The shared copy offered project items or hid machine items.'
        # Under the diagnosis condition, Configure is in the menu with its machine items.
        $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('c', 'Enter', 'b', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $packagePath
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains('[c] Configure') -and $text.Contains('Set claude.model') -and $text.Contains('unavailable: A startup check failed')) 'Configure under the diagnosis condition did not offer machine items only.'
    }
}
