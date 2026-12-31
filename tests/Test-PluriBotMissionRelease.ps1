# Loaded by Test-PluriBotEngine.ps1: the cases of the shared tools that build, check and release the mission of a mission repository. They run
# on small repositories that the cases create, against the stub gh, with the engine under test as the pinned engine. The mission is
# sample, except where a case is about dlss5, which updates in its own way, or about engine v5, which updates no other mission.
. (Join-Path $PSScriptRoot 'PluriBotReleaseTools.ps1')

function Get-PluriBotEngineV5Path {
    # The published engine v5, joined once from the source under its tag.
    $folder = Join-Path $script:ScratchRoot 'engine-v5'
    $engine = Join-Path $folder 'engine.cmd'
    if (Test-Path -LiteralPath $engine) { return $engine }
    $null = New-Item -ItemType Directory -Force $folder
    foreach ($name in @('wrapper.cmd', 'payload.ps1')) {
        # Redirected by cmd, because PowerShell would decode the bytes of the file.
        $null = & cmd.exe /d /c "git -C ""$PSScriptRoot"" show v5:engine/$name > ""$folder\$name"""
        if ($LASTEXITCODE -ne 0) { throw "Git could not read engine/$name of the tag v5." }
    }
    $null = & (Join-Path $PSScriptRoot '..\tools\Join-Engine.ps1') -Wrapper (Join-Path $folder 'wrapper.cmd') -Payload (Join-Path $folder 'payload.ps1') -Output $engine
    $published = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\records\releases\v5.json')) | ConvertFrom-Json
    Assert-PluriBotEqual (Get-FileHash -LiteralPath $engine -Algorithm SHA256).Hash.ToLowerInvariant() $published.engine_sha256 'The engine of the tag v5 is not the published one.'

    return $engine
}

function New-PluriBotMissionRepository {
    param([Parameter(Mandatory=$true)][string]$Name, [string]$MissionId = 'sample', [string]$PackageFile = 'Sample-Bot.cmd', [switch]$NoUpdates, [string]$EngineFile = $EnginePath, [int]$EngineVersion = $script:CandidateIdentity.Version, [string]$GitHubName = 'fixture/Sample-Bot')

    # A clone of a bare origin that Git reaches under the address of GitHubName on GitHub. main holds mission version 1, and the
    # branch r/v<engine>-2 holds version 2 one commit ahead of it, checked out and built. Previous is the package of version 1.
    $tools = New-PluriBotReleaseToolsFixture -Name $Name
    $root = Join-Path $script:ScratchRoot ($Name + '-mission')
    $origin = Join-Path $script:ScratchRoot ($Name + '-origin.git')
    $address = 'https://github.com/' + $GitHubName
    $hooks = Join-Path $tools.Root 'no-hooks'
    $mission = Join-Path $root ('mission-' + $MissionId)
    $null = New-Item -ItemType Directory -Force $hooks, $mission, (Join-Path $root 'engine'), (Join-Path $root 'tests')
    $null = & git init -q --bare $origin
    $null = & git -C $origin config core.hooksPath (Join-Path $origin 'hooks')
    $null = & git -C $root init -q
    foreach ($setting in @(@('core.hooksPath', $hooks), @('core.autocrlf', 'false'), @('commit.gpgsign', 'false'), @('user.name', 'fixture'), @('user.email', 'fixture@example.invalid'), @('remote.origin.url', ($address + '.git')), @(('url.' + $origin.Replace('\', '/') + '.insteadOf'), ($address + '.git')))) { $null = & git -C $root config $setting[0] $setting[1] }
    $git = { param([string[]]$Arguments) $text = (& git -C $root @Arguments 2>&1 | Out-String).Trim(); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text }.GetNewClosure()
    $remote = { param([string]$Ref) @((& $git @('ls-remote', 'origin', $Ref)) -split '\s+')[0] }.GetNewClosure()
    $engineBytes = [IO.File]::ReadAllBytes($EngineFile)
    $engineSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($engineBytes))
    $engine = $EngineVersion
    [IO.File]::WriteAllBytes((Join-Path $root 'engine\engine.cmd'), $engineBytes)
    [IO.File]::WriteAllText((Join-Path $root 'engine\pin.json'), (ConvertTo-Json ([ordered]@{ engine_version = $engine; pluri_bot_tag = "v$engine"; pluri_bot_commit = 'c' * 40; engine_sha256 = $engineSha256 })))
    [IO.File]::WriteAllText((Join-Path $root '.gitignore'), "/build/`n/.tmp/`n")
    [IO.File]::WriteAllText((Join-Path $root 'tests\Test-Sample.ps1'), @"
Invoke-PluriBotCase 'sample the package carries the mission of its repository' {
    Assert-PluriBotEqual `$script:CandidateIdentity.MissionId '$MissionId' 'The suite runs on another package.'
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path `$MissionRoot 'mission-$MissionId\MISSION.md')) 'The case does not find its repository.'
    # The fixtures of the harness must work on every engine and mission that a repository can have.
    `$own = `$script:CandidateIdentity
    `$fixture = New-PluriBotIsolatedLaunchFixture -Name 'sample-launch'
    Write-PluriBotRecordedRelease -Folder (Join-Path `$script:ScratchRoot 'sample-responses') -Package `$script:CandidateBytes -PackageFile '$PackageFile'
    if (`$own.MissionId -ceq 'dlss5') { `$null = Write-PluriBotStageFixture -MachineDirectory `$fixture.MachineDirectory -Bytes `$script:CandidateBytes }
    Invoke-PluriBotWithLocalAppData -Path `$fixture.LocalAppData -Action {
        `$trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotEqual (Test-PluriBotIdentityTrusted `$own `$trust) (`$null -ne (Get-PluriBotPairKey `$own)) 'The launch fixture does not hold the release of its package as the engine reads it.'
        Assert-PluriBotEqual `$trust.Releases.Count ([int](`$own.MissionId -ceq 'dlss5')) 'The launch fixture holds another number of DLSS releases.'
    }
}
"@)
    # Only the mission dlss5 has the modes of a session that diagnoses a game, so the other mission takes the template of the base.
    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $(if ($MissionId -ceq 'dlss5') { 'fixtures\dlss5-mission\MISSION.md' } else { '..\missions\hello-world\MISSION.md' }))).TrimEnd()
    $previous = Join-Path $tools.Root ('previous\' + $PackageFile)
    $null = New-Item -ItemType Directory -Force (Split-Path -Parent $previous)
    $repository = [pscustomobject]@{ Tools = $tools; Root = $root; GitHubName = $GitHubName; Git = $git; Remote = $remote; Engine = $engine; EngineSha256 = $engineSha256; PackageFile = $PackageFile; Previous = $previous; Package = (Join-Path $root ('build\' + $PackageFile)); PreviousTag = "v$engine-1"; Tag = "v$engine-2"; Branch = "r/v$engine-2"; Commit = '' }
    foreach ($version in @(1, 2)) {
        # A mission other than dlss5 declares no stores and no checks, but the repository that it updates from, unless NoUpdates is set.
        $project = [ordered]@{ mission_id = $MissionId; mission_version = $version; package_file = $PackageFile; rerun = $false; approval_mode = 'default' }
        if ($MissionId -ceq 'dlss5') { $project['stores'] = @{}; $project['post_run_checks'] = @() }
        elseif (-not $NoUpdates) { $project['release_repository'] = $GitHubName }
        [IO.File]::WriteAllText((Join-Path $mission 'PROJECT.json'), (ConvertTo-Json -InputObject $project -Compress))
        [IO.File]::WriteAllText((Join-Path $mission 'MISSION.md'), $template + "`r`nThis is version $version.`r`n")
        $null = & $git @('add', '-A')
        $null = & $git @('commit', '--quiet', '-m', "mission $version")
        $null = & $git @('push', '--quiet', 'origin', $(if ($version -eq 1) { 'HEAD:refs/heads/main' } else { 'HEAD:refs/heads/' + $repository.Branch }))
        $built = Invoke-PluriBotReleaseTool -Fixture $tools -Tool 'Build-MissionPackage.ps1' -Arguments @('-Root', $root) -Rules @()
        Assert-PluriBotEqual $built.ExitCode 0 "The build of mission version $version failed: $($built.Text)"
        if ($version -eq 1) { foreach ($suffix in @('', '.sha256')) { [IO.File]::Copy($repository.Package + $suffix, $previous + $suffix) } }
    }
    $repository.Commit = & $git @('rev-parse', 'HEAD')

    return $repository
}

function Get-PluriBotMissionRules {
    param([Parameter(Mandatory=$true)]$Repository, [object[]]$Releases = @(), [string]$Latest = '', [hashtable]$Files = @{})

    # The stub's answers about the engine's release and about the mission repository's releases, with the files of its latest one.
    $record = ConvertTo-Json -Compress @{ engine_sha256 = $Repository.EngineSha256; outcomes = @{ review = 'pass'; publication = 'pass'; readback = 'pass' }; superseded = $null }

    return @(
        @{ match = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'; stdout = (New-PluriBotReleaseListingAnswer -Releases @([pscustomobject]@{ tag = "v$($Repository.Engine)"; draft = $false; assets = @() })) }
        @{ match = "^api -H Accept: application/vnd.github.raw[+]json repos/astenlund/Pluri-Bot/contents/records/releases/v$($Repository.Engine)[.]json[?]ref=main$"; stdout = $record }
        @{ match = "^api --paginate --slurp repos/$($Repository.GitHubName)/releases"; stdout = (New-PluriBotReleaseListingAnswer -Releases $Releases) }
        if ($Latest.Length -gt 0) { @{ match = "^api repos/$($Repository.GitHubName)/releases/latest "; stdout = $Latest } }
        if ($Files.Count -gt 0) { @{ match = "^release download v\S+ --repo $($Repository.GitHubName) "; files = $Files } }
    )
}

function New-PluriBotGivenUpEngineRule {
    param([Parameter(Mandatory=$true)]$Repository)

    # The stub's answer about an engine that Pluri-Bot gave up after its release. It goes before the rules of Get-PluriBotMissionRules.
    return @{ match = '/contents/records/'; stdout = (ConvertTo-Json -Compress @{ engine_sha256 = $Repository.EngineSha256; outcomes = @{ readback = 'pass' }; superseded = 'broken' }) }
}

function Get-PluriBotMissionFiles {
    param([Parameter(Mandatory=$true)][string]$Package)

    $name = [IO.Path]::GetFileName($Package)

    return @{ $name = $Package; ($name + '.sha256') = ($Package + '.sha256') }
}

function New-PluriBotTestedMission {
    param([Parameter(Mandatory=$true)]$Repository)

    # The tested package as the test job keeps it, made by the package checks themselves, with version 1 as the latest release.
    $folder = Join-Path $Repository.Tools.Root ('checked-' + [Guid]::NewGuid().ToString('N'))
    $rules = Get-PluriBotMissionRules -Repository $Repository -Releases @([pscustomobject]@{ tag = $Repository.PreviousTag; draft = $false; assets = @() }) -Latest $Repository.PreviousTag -Files (Get-PluriBotMissionFiles $Repository.Previous)
    $result = Invoke-PluriBotReleaseTool -Fixture $Repository.Tools -Tool 'Test-MissionPackage.ps1' -Arguments @('-Root', $Repository.Root, '-Tag', $Repository.Tag, '-OutputDirectory', $folder) -Rules $rules
    Assert-PluriBotTrue ($result.ExitCode -eq 0 -and $result.Text.Contains("PACKAGE CHECKS PASSED for $($Repository.Tag)")) "The package checks refused the candidate: $($result.Text)"

    return $folder
}

Invoke-PluriBotCase 'mission build assembles the pinned engine and the declared mission, and refuses an engine that its pin does not name' {
    $repository = New-PluriBotMissionRepository -Name 'mission-build'
    $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($repository.Package)) -Strict
    Assert-PluriBotEqual "$($identity.MissionId) $($identity.MissionVersion) $($identity.Version) $($identity.EngineSha256) $($identity.Mark)" "sample 2 $($repository.Engine) $($repository.EngineSha256) " 'The build is not the declared mission on the pinned engine without a mark.'
    Assert-PluriBotEqual ([IO.File]::ReadAllText($repository.Package + '.sha256')) "$($identity.Sha256)  Sample-Bot.cmd`n" 'The SHA-256 file does not describe the package.'
    $build = { param([string[]]$More = @()) Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Build-MissionPackage.ps1' -Arguments (@('-Root', $repository.Root) + $More) -Rules @() }
    # The tools folder of the fixture has no engine source, so the working tree is this repository.
    $tree = & $build @('-PluriBotTree', [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')), '-OutputDirectory', (Join-Path $repository.Root 'build\dev'))
    Assert-PluriBotTrue ($tree.ExitCode -eq 0 -and $tree.Text.Contains('Sample-Bot.cmd (dev)')) "The build from a working tree failed: $($tree.Text)"
    Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes((Join-Path $repository.Root 'build\dev\Sample-Bot.cmd'))) -Strict).Mark 'dev' 'The build from a working tree carries no mark.'
    [IO.File]::AppendAllText((Join-Path $repository.Root 'engine\engine.cmd'), "rem edited`r`n")
    $edited = & $build
    Assert-PluriBotTrue ($edited.ExitCode -ne 0 -and $edited.Text.Contains('does not match its pin')) "The build took an engine that the pin does not name: $($edited.Text)"
    # The build removes an earlier package before the engine reads the declaration, so a path must never get that far.
    [IO.File]::WriteAllBytes((Join-Path $repository.Root 'engine\engine.cmd'), [IO.File]::ReadAllBytes($EnginePath))
    $project = Join-Path $repository.Root 'mission-sample\PROJECT.json'
    $declared = [IO.File]::ReadAllText($project)
    $outside = Join-Path $repository.Root 'Local-Test.cmd'
    [IO.File]::WriteAllText($outside, 'kept')
    [IO.File]::WriteAllText($project, $declared.Replace('"package_file":"Sample-Bot.cmd"', '"package_file":"../Local-Test.cmd"'))
    $escaping = & $build
    Assert-PluriBotTrue ($escaping.ExitCode -ne 0 -and $escaping.Text.Contains('is not a file name of the form Name.cmd')) "The build took a path as the file name: $($escaping.Text)"
    Assert-PluriBotTrue (Test-Path -LiteralPath $outside) 'The refused build deleted a file outside its folder.'
    # The engine accepts this name, but GitHub would change it when the release is uploaded, which happens only after the tag exists.
    [IO.File]::WriteAllText($project, $declared.Replace('"package_file":"Sample-Bot.cmd"', '"package_file":"Sample..Bot.cmd"'))
    $renamed = & $build
    Assert-PluriBotTrue ($renamed.ExitCode -ne 0 -and $renamed.Text.Contains('holds two periods in a row')) "The build took a file name that GitHub does not keep: $($renamed.Text)"
    [IO.File]::WriteAllText($project, $declared.Replace('"package_file":"Sample-Bot.cmd"', '"package_file":"Engine.cmd"'))
    $engineName = & $build
    Assert-PluriBotTrue ($engineName.ExitCode -eq 0 -and (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes((Join-Path $repository.Root 'build\Engine.cmd'))) -Strict).PackageFile -ceq 'Engine.cmd') "The build failed for a package with the name of an engine file: $($engineName.Text)"
    # In the folder of the pinned engine, that package would replace the engine.
    $over = & $build @('-OutputDirectory', (Join-Path $repository.Root 'build\..\engine'))
    Assert-PluriBotTrue ($over.ExitCode -ne 0 -and $over.Text.Contains('would replace the pinned engine')) "The build took the pinned engine as its output: $($over.Text)"
    Assert-PluriBotEqual (Get-PluriBotFileSha256 (Join-Path $repository.Root 'engine\engine.cmd')) $repository.EngineSha256 'The refused build changed the pinned engine.'
    [IO.File]::WriteAllText($project, $declared.Replace('"package_file":"Sample-Bot.cmd",', ''))
    $unnamed = & $build
    Assert-PluriBotTrue ($unnamed.ExitCode -ne 0 -and $unnamed.Text.Contains('declares no package_file')) "The build took a mission without a file name: $($unnamed.Text)"
}

Invoke-PluriBotCase 'mission candidate check passes a branch that can become its release and refuses each other branch for its own reason' {
    $repository = New-PluriBotMissionRepository -Name 'mission-candidate'
    $check = { param([string]$Branch = $repository.Branch, [string]$Commit = $repository.Commit) Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Test-MissionCandidate.ps1' -Arguments @('-Root', $repository.Root, '-Branch', $Branch, '-Commit', $Commit) -Rules @() }
    $main = & $repository.Remote 'refs/heads/main'
    $passed = & $check
    Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains("can become release $($repository.Tag).")) "The check refused a candidate that can be released: $($passed.Text)"
    $refuse = {
        param([string]$Reason, $Result)

        Assert-PluriBotTrue ($Result.ExitCode -ne 0 -and $Result.Text.Contains($Reason)) "The check did not stop with '$Reason': $($Result.Text)"
    }
    & $refuse 'Not a release candidate branch' (& $check -Branch "r/v$($repository.Engine)")
    & $refuse "declare $($repository.Tag)" (& $check -Branch "r/v$($repository.Engine)-3")
    & $refuse 'not the candidate' (& $check -Commit $main)
    # A tag on this commit is the state in which a run whose tests are out of date reruns all its jobs.
    $null = & $repository.Git @('push', '--quiet', 'origin', "$($repository.Commit):refs/tags/$($repository.Tag)")
    Assert-PluriBotEqual (& $check).ExitCode 0 'The check refused a candidate whose tag marks it.'
    $null = & $repository.Git @('push', '--quiet', '--force', 'origin', "${main}:refs/tags/$($repository.Tag)")
    & $refuse "already marks $main" (& $check)
    $null = & $repository.Git @('push', '--quiet', 'origin', ":refs/tags/$($repository.Tag)")
    $side = & $repository.Git @('commit-tree', "$main^{tree}", '-p', $main, '-m', 'side')
    $null = & $repository.Git @('push', '--quiet', 'origin', "${side}:refs/heads/main")
    & $refuse 'main holds commits that the candidate' (& $check)
}

Invoke-PluriBotCase 'mission package checks pass a higher version on a published engine and refuse each other package for its own reason' {
    $repository = New-PluriBotMissionRepository -Name 'mission-package'
    $listed = { param([string]$Tag, [bool]$Draft = $false) [pscustomobject]@{ tag = $Tag; draft = $Draft; assets = @() } }
    $check = {
        param([object[]]$Rules, [string]$Tag = $repository.Tag, [string[]]$More = @())

        $folder = Join-Path $repository.Tools.Root ('check-' + [Guid]::NewGuid().ToString('N'))
        $result = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Test-MissionPackage.ps1' -Arguments (@('-Root', $repository.Root, '-Tag', $Tag, '-OutputDirectory', $folder) + $More) -Rules $Rules

        return $result | Add-Member -NotePropertyName Folder -NotePropertyValue $folder -PassThru
    }
    $previousFiles = Get-PluriBotMissionFiles $repository.Previous
    $rules = Get-PluriBotMissionRules -Repository $repository -Releases @(& $listed $repository.PreviousTag) -Latest $repository.PreviousTag -Files $previousFiles
    $tested = { param($Result) [IO.File]::ReadAllText((Join-Path $Result.Folder 'tested\tested.json')) | ConvertFrom-Json }
    $passed = & $check $rules
    Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains("PACKAGE CHECKS PASSED for $($repository.Tag)")) "The checks refused a releasable package: $($passed.Text)"
    $kept = & $tested $passed
    Assert-PluriBotEqual "$($kept.commit) $($kept.tag) $($kept.latest) $($kept.package_file)" "$($repository.Commit) $($repository.Tag) $($repository.PreviousTag) Sample-Bot.cmd" 'The kept result does not describe the tested package.'
    Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes((Join-Path $passed.Folder 'tested\Sample-Bot.cmd')), [IO.File]::ReadAllBytes($repository.Package))) 'The kept package is not the built one.'
    Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes((Join-Path $passed.Folder 'interop\Sample-Bot.cmd')), [IO.File]::ReadAllBytes($repository.Previous))) 'The release for the interop cases is not the latest one.'
    # As long as GitHub reports no published release, there is nothing to compare with, whatever drafts and tags exist.
    $first = & $check (Get-PluriBotMissionRules -Repository $repository -Releases @(& $listed $repository.PreviousTag $true))
    Assert-PluriBotTrue ($first.ExitCode -eq 0 -and $first.Text.Contains('has no published release') -and $null -eq (& $tested $first).latest -and -not (Test-Path -LiteralPath (Join-Path $first.Folder 'interop'))) "The first release was not checked without a comparison: $($first.Text)"

    # The release of a lower engine with the candidate's mission version but another mission.
    $older = Join-Path $repository.Tools.Root 'older'
    $null = New-Item -ItemType Directory -Force (Join-Path $older 'mission')
    $engineText = [IO.File]::ReadAllText($EnginePath)
    $lowered = $engineText.Replace("rem PLURI_BOT_ENGINE_VERSION=$($repository.Engine)`r`n", "rem PLURI_BOT_ENGINE_VERSION=$($repository.Engine - 1)`r`n").Replace("`$script:PluriBotEngineVersion = $($repository.Engine)`r`n", "`$script:PluriBotEngineVersion = $($repository.Engine - 1)`r`n")
    [IO.File]::WriteAllText((Join-Path $older 'engine.cmd'), $lowered)
    Copy-Item -Path (Join-Path $repository.Root 'mission-sample\*') -Destination (Join-Path $older 'mission')
    $assemble = {
        param([string]$Engine, [string]$Mission, [string]$Kind, [string]$Folder)

        $null = New-Item -ItemType Directory -Force $Folder
        $package = Join-Path $Folder 'Sample-Bot.cmd'
        $null = & (Join-Path $PSScriptRoot '..\tools\Invoke-EngineAssembly.ps1') -Engine $Engine -Mission $Mission -Kind $Kind -Output $package
        [IO.File]::WriteAllText($package + '.sha256', [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($package))) + "  Sample-Bot.cmd`n")

        return $package
    }
    $same = & $assemble (Join-Path $older 'engine.cmd') (Join-Path $older 'mission') 'release' (Join-Path $older 'same')
    $olderTag = "v$($repository.Engine - 1)-2"
    $unchanged = & $check (Get-PluriBotMissionRules -Repository $repository -Releases @(& $listed $olderTag) -Latest $olderTag -Files (Get-PluriBotMissionFiles $same))
    Assert-PluriBotEqual $unchanged.ExitCode 0 "The checks refused a new engine for an unchanged mission: $($unchanged.Text)"
    [IO.File]::AppendAllText((Join-Path $older 'mission\MISSION.md'), "Another line.`r`n")
    $changed = & $assemble (Join-Path $older 'engine.cmd') (Join-Path $older 'mission') 'release' (Join-Path $older 'changed')
    $marked = & $assemble $EnginePath (Join-Path $repository.Root 'mission-sample') 'dev' (Join-Path $older 'marked')
    # The package with another release repository, and with none.
    $declaring = {
        param([string]$Name, [string]$Declared)

        $mission = Join-Path $older ('mission-' + $Name)
        Copy-Item -LiteralPath (Join-Path $repository.Root 'mission-sample') -Destination $mission -Recurse
        $project = [IO.File]::ReadAllText((Join-Path $mission 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
        if ($Declared.Length -gt 0) { $project['release_repository'] = $Declared } else { $project.Remove('release_repository') }
        [IO.File]::WriteAllText((Join-Path $mission 'PROJECT.json'), (ConvertTo-Json -InputObject $project -Compress))

        return & $assemble $EnginePath $mission 'release' (Join-Path $older $Name)
    }
    $elsewhere = & $declaring 'elsewhere' 'fixture/Other-Bot'
    $nowhere = & $declaring 'nowhere' ''
    $renamed = Join-Path $older 'Other.cmd'
    [IO.File]::Copy($repository.Package, $renamed)
    # A package from elsewhere whose engine would do something else than define its functions when a tool loads it.
    $ran = Join-Path $older 'ran.txt'
    $foreign = Join-Path $older 'foreign\Sample-Bot.cmd'
    $null = New-Item -ItemType Directory -Force (Split-Path -Parent $foreign)
    $declaration = "`$script:PluriBotEngineVersion = $($repository.Engine)`r`n"
    [IO.File]::WriteAllText($foreign, [IO.File]::ReadAllText($repository.Package).Replace($declaration, $declaration + "[IO.File]::WriteAllText('$ran', 'ran')`r`n"))
    $broken = Join-Path $older 'broken.sha256'
    [IO.File]::WriteAllText($broken, ('0' * 64) + "  Sample-Bot.cmd`n")

    $engineTag = "v$($repository.Engine)"
    $rows = @(
        @{ Name = 'another tag'; Reason = "The package is $($repository.Tag), not v$($repository.Engine)-3."; Rules = $rules; Tag = "v$($repository.Engine)-3" }
        @{ Name = 'a marked build'; Reason = 'carries the dev build mark'; Rules = $rules; More = @('-Package', $marked) }
        @{ Name = 'another file name'; Reason = 'the file is Other.cmd, not Sample-Bot.cmd'; Rules = $rules; More = @('-Package', $renamed) }
        @{ Name = 'another engine'; Reason = 'is not the pinned engine'; Rules = $rules; More = @('-Package', $foreign) }
        @{ Name = 'another release repository'; Reason = 'Copies of the package look for updates in fixture/Other-Bot, not in fixture/Sample-Bot'; Rules = $rules; More = @('-Package', $elsewhere) }
        @{ Name = 'no release repository'; Reason = 'declares no release repository, so its copies never look for updates'; Rules = $rules; More = @('-Package', $nowhere) }
        @{ Name = 'an engine that Pluri-Bot has not published'; Reason = "is not the engine of the published Pluri-Bot release $engineTag"; Rules = @(@{ match = '^api --paginate --slurp repos/astenlund/Pluri-Bot/releases'; stdout = '[[]]' }) + $rules }
        @{ Name = 'an engine that its record does not name'; Reason = "is not the engine of the published Pluri-Bot release $engineTag"; Rules = @(@{ match = '/contents/records/'; stdout = '{"engine_sha256":"0","outcomes":{"readback":"pass"},"superseded":null}' }) + $rules }
        @{ Name = 'an engine that Pluri-Bot gave up after it was pinned'; Reason = "Engine release $engineTag is superseded: broken"; Rules = @(New-PluriBotGivenUpEngineRule $repository) + $rules }
        @{ Name = 'an unreadable engine record'; Reason = 'so whether the engine has been given up is unknown'; Rules = @(@{ match = '/contents/records/'; exit = 1 }) + $rules }
        @{ Name = 'an unreadable listing'; Reason = 'The releases of fixture/Sample-Bot could not be listed'; Rules = @(@{ match = 'fixture/Sample-Bot/releases[?]'; exit = 1 }) + $rules }
        @{ Name = 'an unnamed latest release'; Reason = 'GitHub did not name the latest release'; Rules = @(@{ match = 'fixture/Sample-Bot/releases/latest'; exit = 1 }) + $rules }
        @{ Name = 'a latest release whose files do not match'; Reason = 'does not have the SHA-256 that the release publishes'; Rules = @(@{ match = '^release download '; files = @{ 'Sample-Bot.cmd' = $repository.Previous; 'Sample-Bot.cmd.sha256' = $broken } }) + $rules }
        @{ Name = 'its own release'; Reason = 'It is already published.'; Rules = (Get-PluriBotMissionRules -Repository $repository -Releases @(& $listed $repository.Tag) -Latest $repository.Tag -Files (Get-PluriBotMissionFiles $repository.Package)) }
        @{ Name = 'a changed mission under its old version'; Reason = 'but its version is still 2'; Rules = (Get-PluriBotMissionRules -Repository $repository -Releases @(& $listed $olderTag) -Latest $olderTag -Files (Get-PluriBotMissionFiles $changed)) }
        @{ Name = 'an unknown release for the interop cases'; Reason = 'names v1-1 for the interop cases, which is no published release'; Rules = $rules; More = @('-InteropRelease', 'v1-1') }
    )
    foreach ($row in $rows) {
        $more = if ($row.ContainsKey('More')) { $row['More'] } else { , @() }
        $result = & $check $row['Rules'] ($row['Tag'] ?? $repository.Tag) $more
        Assert-PluriBotTrue ($result.ExitCode -ne 0 -and $result.Text.Contains($row['Reason']) -and -not (Test-Path -LiteralPath (Join-Path $result.Folder 'tested\tested.json'))) "The checks did not refuse $($row['Name']) for its reason: $($result.Text)"
    }
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $ran)) 'The checks ran the engine of a package that they had not verified.'
    # The workflow file can name an older release for the interop cases, and the comparison still uses the latest one.
    $named = & $check (Get-PluriBotMissionRules -Repository $repository -Releases @((& $listed $repository.PreviousTag), (& $listed $olderTag)) -Latest $repository.PreviousTag -Files $previousFiles) $repository.Tag @('-InteropRelease', $olderTag)
    Assert-PluriBotTrue ($named.ExitCode -eq 0 -and @($named.Calls | Where-Object { $_.StartsWith("release download $olderTag ", [StringComparison]::Ordinal) }).Count -eq 1) "The checks did not fetch the release that the workflow file names: $($named.Text)"
}

Invoke-PluriBotCase 'mission tag step pushes the tested commit to main and as the tag together, goes on after a rerun and pushes nothing over a refusal' {
    $repository = New-PluriBotMissionRepository -Name 'mission-tag'
    $tested = New-PluriBotTestedMission -Repository $repository
    $main = & $repository.Remote 'refs/heads/main'
    $releases = { param([string]$Latest) Get-PluriBotMissionRules -Repository $repository -Releases @([pscustomobject]@{ tag = $Latest; draft = $false; assets = @() }) -Latest $Latest }
    $push = { param([string]$Latest = $repository.PreviousTag, [string]$Commit = $repository.Commit, [object[]]$First = @()) Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Push-MissionTag.ps1' -Arguments @('-Root', $repository.Root, '-Branch', $repository.Branch, '-Commit', $Commit, '-Tested', (Join-Path $tested 'tested')) -Rules ($First + @(& $releases $Latest)) }
    $refuse = {
        param([string]$Reason, $Result)

        Assert-PluriBotTrue ($Result.ExitCode -ne 0 -and $Result.Text.Contains($Reason)) "The tag step did not stop with '$Reason': $($Result.Text)"
        Assert-PluriBotEqual "$(& $repository.Remote 'refs/heads/main') $(& $repository.Remote "refs/tags/$($repository.Tag)")" "$main " 'A refused tag step pushed something.'
    }
    & $refuse 'Rerun all jobs of this run' (& $push -Latest 'v1-9')
    & $refuse 'The tests covered' (& $push -Commit $main)
    & $refuse 'is superseded: broken' (& $push -First @(New-PluriBotGivenUpEngineRule $repository))
    # The candidate branch names a newer commit.
    $newer = & $repository.Git @('commit-tree', "$($repository.Commit)^{tree}", '-p', $repository.Commit, '-m', 'newer')
    $null = & $repository.Git @('push', '--quiet', 'origin', "${newer}:refs/heads/$($repository.Branch)")
    & $refuse 'no longer names the candidate' (& $push)
    $null = & $repository.Git @('push', '--quiet', '--force', 'origin', "$($repository.Commit):refs/heads/$($repository.Branch)")
    # A package that changed after the tests.
    $package = Join-Path $tested 'tested\Sample-Bot.cmd'
    $bytes = [IO.File]::ReadAllBytes($package)
    [IO.File]::AppendAllText($package, "`r`n")
    & $refuse 'not the tested' (& $push)
    [IO.File]::WriteAllBytes($package, $bytes)
    $passed = & $push
    Assert-PluriBotEqual $passed.ExitCode 0 "The tag step failed: $($passed.Text)"
    foreach ($ref in @('refs/heads/main', "refs/tags/$($repository.Tag)", "refs/heads/$($repository.Branch)")) { Assert-PluriBotEqual (& $repository.Remote $ref) $repository.Commit "$ref does not name the tested commit." }
    $rerun = & $push -Latest $repository.Tag
    Assert-PluriBotTrue ($rerun.ExitCode -eq 0 -and $rerun.Text.Contains('already marks the candidate')) "A rerun did not accept its own tag: $($rerun.Text)"
    $remove = { param([bool]$Draft) Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Remove-ReleaseCandidate.ps1' -Arguments @('-Root', $repository.Root, '-Branch', $repository.Branch) -Rules (Get-PluriBotMissionRules -Repository $repository -Releases @([pscustomobject]@{ tag = $repository.Tag; draft = $Draft; assets = @() })) }
    $unpublished = & $remove $true
    Assert-PluriBotTrue ($unpublished.ExitCode -ne 0 -and $unpublished.Text.Contains('is not published') -and (& $repository.Remote "refs/heads/$($repository.Branch)") -ceq $repository.Commit) "The branch step did not keep the branch of an unpublished release: $($unpublished.Text)"
    $removed = & $remove $false
    Assert-PluriBotTrue ($removed.ExitCode -eq 0 -and [string]::IsNullOrEmpty((& $repository.Remote "refs/heads/$($repository.Branch)"))) "The branch step did not delete the released candidate: $($removed.Text)"
}

Invoke-PluriBotCase 'mission publication publishes only a draft with the tested files while the latest release is unchanged, and accepts its own published release' {
    $repository = New-PluriBotMissionRepository -Name 'mission-publish'
    $tested = Join-Path (New-PluriBotTestedMission -Repository $repository) 'tested'
    $names = @('Sample-Bot.cmd', 'Sample-Bot.cmd.sha256')
    $files = Get-PluriBotMissionFiles (Join-Path $tested 'Sample-Bot.cmd')
    $publish = {
        param([object[]]$Own = @(), [string]$Latest = $repository.PreviousTag, [hashtable]$Files = $files, [object[]]$First = @())

        $rules = @($First) + @(Get-PluriBotMissionRules -Repository $repository -Releases (@([pscustomobject]@{ tag = $Latest; draft = $false; assets = @() } | Where-Object { $_.tag -cne $repository.Tag }) + $Own) -Latest $Latest -Files $Files) + @(@{ match = '^release (create|upload|edit) ' }, @{ match = '^api --method DELETE ' })

        return Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Publish-MissionRelease.ps1' -Arguments @('-Root', $repository.Root, '-Tag', $repository.Tag, '-Tested', $tested) -Rules $rules
    }
    $writes = { param($Result) @($Result.Calls | Where-Object { $_ -cmatch '^release (create|upload|edit) ' } | ForEach-Object { ($_ -split ' ')[1] }) -join ' ' }
    $own = { param([bool]$Draft, [object[]]$Assets = $names) [pscustomobject]@{ tag = $repository.Tag; draft = $Draft; assets = $Assets } }
    $new = & $publish
    Assert-PluriBotTrue ($new.ExitCode -eq 0 -and $new.Text.Contains("published $($repository.Tag)")) "The release was not published: $($new.Text)"
    Assert-PluriBotEqual (& $writes $new) 'create edit' 'A new release did not start as a draft that was then published.'
    Assert-PluriBotTrue (@($new.Calls | Where-Object { $_ -ceq "release edit $($repository.Tag) --repo fixture/Sample-Bot --draft=false --latest" }).Count -eq 1) "The draft was published in another way: $($new.Calls -join ' | ')"
    $completed = & $publish @(& $own $true @('Sample-Bot.cmd'))
    Assert-PluriBotTrue ($completed.ExitCode -eq 0 -and (& $writes $completed) -ceq 'upload edit') "A rerun did not complete its draft: $($completed.Text)"
    $starter = & $publish @(& $own $true @('Sample-Bot.cmd', [ordered]@{ id = 77; name = 'Sample-Bot.cmd.sha256'; state = 'starter' }))
    Assert-PluriBotTrue ($starter.ExitCode -eq 0 -and (& $writes $starter) -ceq 'upload edit' -and $starter.Calls -ccontains 'api --method DELETE repos/fixture/Sample-Bot/releases/assets/77') "A rerun did not replace the upload that GitHub cut off: $($starter.Text)"
    $givenUp = & $publish @(& $own $true) -First @(New-PluriBotGivenUpEngineRule $repository)
    Assert-PluriBotTrue ($givenUp.ExitCode -ne 0 -and $givenUp.Text.Contains('is superseded: broken') -and (& $writes $givenUp) -ceq '') "The publication did not stop over an engine that Pluri-Bot gave up after the tests: $($givenUp.Text)"
    # Nothing is left to stop once the release is out, so a rerun accepts it whatever happened to the engine since.
    $published = & $publish @(& $own $false) $repository.Tag -First @(New-PluriBotGivenUpEngineRule $repository)
    Assert-PluriBotTrue ($published.ExitCode -eq 0 -and $published.Text.Contains('already published with the tested package') -and (& $writes $published) -ceq '') "A rerun did not accept its published release: $($published.Text)"
    $foreign = Get-PluriBotMissionFiles $repository.Previous
    foreach ($row in @(
            @('other bytes in the draft', 'holds another Sample-Bot.cmd than this build; remove the draft', @(& $own $true), $repository.PreviousTag, $foreign),
            @('other bytes in the published release', 'It stays published', @(& $own $false), $repository.Tag, $foreign),
            @('another file in the draft', 'also holds notes.txt', @(& $own $true ($names + 'notes.txt')), $repository.PreviousTag, $files),
            @('a release published meanwhile', 'Rerun all jobs of this run', @(& $own $true), 'v1-9', $files))) {
        $stopped = & $publish $row[2] $row[3] $row[4]
        Assert-PluriBotTrue ($stopped.ExitCode -ne 0 -and $stopped.Text.Contains($row[1]) -and (& $writes $stopped) -ceq '') "The publication did not stop over $($row[0]): $($stopped.Text)"
    }
}

Invoke-PluriBotCase 'mission release job finds the tests of the called workflow and fetches the tested package' {
    $repository = New-PluriBotMissionRepository -Name 'mission-wait'
    $tested = Join-Path (New-PluriBotTestedMission -Repository $repository) 'tested'
    $files = Get-PluriBotMissionFiles (Join-Path $tested 'Sample-Bot.cmd')
    $files['tested.json'] = Join-Path $tested 'tested.json'
    $wait = {
        param([string]$Conclusion, [string]$Commit = $repository.Commit, [string]$Created = '2026-12-29T10:20:00Z')

        $folder = Join-Path $repository.Tools.Root ('fetched-' + [Guid]::NewGuid().ToString('N'))
        $jobs = @(@{ name = 'release / release'; status = 'in_progress'; conclusion = $null }, @{ name = 'release / test'; status = 'completed'; conclusion = $Conclusion; started_at = '2026-12-29T10:00:00Z' })
        $rules = @(
            @{ match = '^api repos/fixture/Sample-Bot/actions/runs/5/attempts/1/jobs[?]'; stdout = (ConvertTo-Json -Compress -Depth 4 @{ jobs = $jobs }) }
            @{ match = '^api repos/fixture/Sample-Bot/actions/runs/5/artifacts[?]'; stdout = (ConvertTo-Json -Compress -Depth 4 @{ artifacts = @(@{ name = 'tested-candidate-1'; created_at = $Created }) }) }
            @{ match = '^run download 5 --repo fixture/Sample-Bot --name tested-candidate-1 '; files = $files })

        return Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Wait-MissionTests.ps1' -Arguments @('-Repository', 'fixture/Sample-Bot', '-Run', '5', '-Attempt', '1', '-Commit', $Commit, '-OutputDirectory', $folder, '-Minutes', '0', '-PollSeconds', '0') -Rules $rules | Add-Member -NotePropertyName Folder -NotePropertyValue $folder -PassThru
    }
    $passed = & $wait 'success'
    Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $passed.Folder 'Sample-Bot.cmd'))) "The step did not fetch the tested package: $($passed.Text)"
    $failed = & $wait 'failure'
    Assert-PluriBotTrue ($failed.ExitCode -ne 0 -and $failed.Text.Contains("The test job ended with 'failure'")) "The step went on after failed tests: $($failed.Text)"
    $older = & $wait 'success' $repository.Commit '2026-12-29T09:50:00Z'
    Assert-PluriBotTrue ($older.ExitCode -ne 0 -and $older.Text.Contains('GitHub lists no result of the test job')) "The step took a package from before the test job started: $($older.Text)"
    $other = & $wait 'success' ('e' * 40)
    Assert-PluriBotTrue ($other.ExitCode -ne 0 -and $other.Text.Contains('The test job tested')) "The step took the tests of another commit: $($other.Text)"
}

Invoke-PluriBotCase 'mission engine pin takes a published engine that Pluri-Bot still stands behind, and changes nothing over a refusal' {
    $repository = New-PluriBotMissionRepository -Name 'mission-pin'
    $folder = Join-Path $repository.Tools.Root 'published'
    $null = New-Item -ItemType Directory -Force $folder
    $published = Join-Path $folder 'engine.cmd'
    [IO.File]::Copy($EnginePath, $published)
    [IO.File]::WriteAllText($published + '.sha256', $repository.EngineSha256 + "  engine.cmd`n")
    $wrong = Join-Path $folder 'wrong.sha256'
    [IO.File]::WriteAllText($wrong, ('0' * 64) + "  engine.cmd`n")
    $pinPath = Join-Path $repository.Root 'engine\pin.json'
    $before = [IO.File]::ReadAllText($pinPath)
    $record = { param($Superseded, $Outcomes = @{ review = 'pass'; publication = 'pass'; readback = 'pass' }, [string]$Sha256 = $repository.EngineSha256) @{ match = '/contents/records/releases/'; stdout = (ConvertTo-Json -Compress @{ engine_sha256 = $Sha256; outcomes = $Outcomes; superseded = $Superseded }) } }
    $pin = {
        param([object[]]$First, [int]$Version = $repository.Engine, [string]$Sum = ($published + '.sha256'))

        $rules = @($First) + @(@{ match = '^release download v\d+ --repo astenlund/Pluri-Bot '; files = @{ 'engine.cmd' = $published; 'engine.cmd.sha256' = $Sum } }, @{ match = '^api repos/astenlund/Pluri-Bot/commits/v'; stdout = 'd' * 40 })

        return Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Update-EnginePin.ps1' -Arguments @('-Root', $repository.Root, '-Tag', "v$Version") -Rules $rules
    }
    foreach ($row in @(
            @('a superseded engine', 'is superseded: broken', (& $pin @(& $record 'broken'))),
            # The release workflow writes the record in this form before it creates the draft.
            @('an engine whose release has not finished', 'shows no passing readback', (& $pin @(& $record $null @{ review = 'pass' }))),
            @('an unreadable record', 'whether the engine has been given up is unknown', (& $pin @(@{ match = '/contents/records/'; exit = 1 }))),
            @('a file that differs from its published SHA-256', 'does not match the SHA-256', (& $pin @(& $record $null) $repository.Engine $wrong)),
            @('an engine that its release record does not name', 'not the engine that its release record names', (& $pin @(& $record $null @{ readback = 'pass' } ('0' * 64)))),
            @('an engine of another version', 'not the version that its tag names', (& $pin @(& $record $null) ($repository.Engine + 1))))) {
        Assert-PluriBotTrue ($row[2].ExitCode -ne 0 -and $row[2].Text.Contains($row[1])) "The pin tool did not refuse $($row[0]) for its reason: $($row[2].Text)"
        Assert-PluriBotEqual ([IO.File]::ReadAllText($pinPath)) $before "The pin tool changed the pin over $($row[0])."
    }
    foreach ($state in @('an earlier pin', 'no engine folder')) {
        if ($state -ceq 'no engine folder') { Remove-Item -LiteralPath (Split-Path -Parent $pinPath) -Recurse -Force }
        $passed = & $pin @(& $record $null)
        Assert-PluriBotEqual $passed.ExitCode 0 "The pin tool failed with ${state}: $($passed.Text)"
        $written = [IO.File]::ReadAllText($pinPath) | ConvertFrom-Json
        Assert-PluriBotEqual "$($written.engine_version) $($written.pluri_bot_tag) $($written.pluri_bot_commit) $($written.engine_sha256)" "$($repository.Engine) v$($repository.Engine) $('d' * 40) $($repository.EngineSha256)" "The pin written with $state does not describe the engine."
    }
}

Invoke-PluriBotCase 'mission package checks on engine v5 pass DLSS5-Bot and refuse a package whose copies would not see its release' {
    $engine = Get-PluriBotEngineV5Path
    foreach ($row in @(
        @{ Name = 'dlss5'; Id = 'dlss5'; File = 'DLSS5-Bot.cmd'; GitHubName = 'astenlund/DLSS5-Bot'; Reason = 'PACKAGE CHECKS PASSED' }
        @{ Name = 'fork'; Id = 'dlss5'; File = 'DLSS5-Bot.cmd'; GitHubName = 'fixture/Sample-Bot'; Reason = 'look for updates in astenlund/DLSS5-Bot, not in fixture/Sample-Bot' }
        @{ Name = 'sample'; Id = 'sample'; File = 'Sample-Bot.cmd'; GitHubName = 'fixture/Sample-Bot'; Reason = 'never looks for updates of the mission sample' }
    )) {
        $repository = New-PluriBotMissionRepository -Name ('mission-v5-' + $row.Name) -MissionId $row.Id -PackageFile $row.File -NoUpdates -EngineFile $engine -EngineVersion 5 -GitHubName $row.GitHubName
        $rules = Get-PluriBotMissionRules -Repository $repository -Releases @([pscustomobject]@{ tag = $repository.PreviousTag; draft = $false; assets = @() }) -Latest $repository.PreviousTag -Files (Get-PluriBotMissionFiles $repository.Previous)
        $folder = Join-Path $repository.Tools.Root 'checked'
        $result = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Test-MissionPackage.ps1' -Arguments @('-Root', $repository.Root, '-Tag', $repository.Tag, '-OutputDirectory', $folder) -Rules $rules
        Assert-PluriBotEqual ($result.ExitCode -eq 0) ($row.Name -ceq 'dlss5') "The checks judged the package on engine v5 wrongly ($($row.Name)): $($result.Text)"
        Assert-PluriBotTrue $result.Text.Contains($row.Reason) "The checks gave another reason for the package on engine v5 ($($row.Name)): $($result.Text)"
    }
}

Invoke-PluriBotCase 'mission suite runs the interop cases for a DLSS package on engine v5' {
    # The published engine v5 has no update scopes, and a mission repository may still build on it with the shared tools of this commit.
    $folder = Join-Path $script:ScratchRoot 'suite-v5'
    $engine = Get-PluriBotEngineV5Path
    $repository = New-PluriBotMissionRepository -Name 'mission-suite-v5' -MissionId 'dlss5' -PackageFile 'DLSS5-Bot.cmd' -EngineFile $engine -EngineVersion 5
    $local = Join-Path ([IO.Path]::GetTempPath()) ('pbm-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Force $local
    try {
        $run = Invoke-PluriBotProcessWithInput -FilePath 'pwsh' -Arguments @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'Test-MissionCases.ps1'), '-UpdaterPath', $repository.Package) -InputLines @() -Environment @{ LOCALAPPDATA = $local; PLURI_BOT_MISSION_ROOT = $repository.Root; PLURI_BOT_INTEROP_PREVIOUS = $repository.Previous; PLURI_BOT_TEST_FILE_FILTER = $null; PLURI_BOT_TEST_CASE_FILTER = $null }
        Assert-PluriBotTrue ($run.ExitCode -eq 0 -and $run.StandardOutput.Contains('ALL TESTS PASSED (4)')) "The interop cases failed for a package on engine v5: $($run.StandardOutput) $($run.StandardError)"
    }
    finally { [IO.Directory]::Delete($local, $true) }
    # A package on the engine under test may declare the repository of dlss5, a field that the strict reading of v5 does not know.
    $mission = Join-Path $repository.Root 'mission-dlss5'
    $project = [IO.File]::ReadAllText((Join-Path $mission 'PROJECT.json')) | ConvertFrom-Json -AsHashtable
    $project['release_repository'] = 'astenlund/DLSS5-Bot'
    [IO.File]::WriteAllText((Join-Path $mission 'PROJECT.json'), (ConvertTo-Json -InputObject $project -Compress))
    $declaring = Join-Path $folder 'declaring\DLSS5-Bot.cmd'
    $null = New-Item -ItemType Directory -Force (Split-Path -Parent $declaring)
    $null = & (Join-Path $PSScriptRoot '..\tools\Invoke-EngineAssembly.ps1') -Engine $EnginePath -Mission $mission -Kind 'release' -Output $declaring
    $output = @($null | & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Update-MissionInteropCopy.ps1') -Previous $repository.Previous -Candidate $declaring -Scratch (Join-Path $folder 'update') -Scenario 'recorded' 2>&1)
    Assert-PluriBotTrue ($LASTEXITCODE -eq 0) "Engine v5 could not update to a package that declares its repository: $($output | Out-String)"
    $result = ($output | Select-Object -Last 1 | Out-String) | ConvertFrom-Json
    Assert-PluriBotTrue ($result.staging -ceq 'staged' -and $result.publishedSha256 -ceq $result.candidatePublishedSha256) "Engine v5 did not take the package that declares its repository: $($result | ConvertTo-Json -Compress)"
}

Invoke-PluriBotCase 'mission suite runs the cases of the repository and the interop updates from an earlier release, and refuses a repository without cases' {
    # The mission dlss5 and any other mission update in ways of their own, so the interop cases run for both. The runner that opens a hidden
    # desktop is left out, since this suite already runs on one.
    $repository = New-PluriBotMissionRepository -Name 'mission-suite' -MissionId 'dlss5' -PackageFile 'DLSS5-Bot.cmd'
    # PowerShell takes the brackets as a wildcard wherever a tool does not say that a path is literal.
    $sample = New-PluriBotMissionRepository -Name 'mission-suite-[sample]'
    $fixed = New-PluriBotMissionRepository -Name 'mission-suite-fixed' -NoUpdates
    $tools = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\tools'))
    $runner = Join-Path $repository.Tools.Root 'Run-MissionSuite.ps1'
    [IO.File]::WriteAllText($runner, "param([string]`$Root, [string]`$Package, [string]`$Previous = '', [string]`$OutputPath, [int]`$Workers, [int]`$Minutes)`r`n& pwsh -NoProfile -File '$tools\Invoke-MissionSuite.ps1' -Root `$Root -Package `$Package -Previous `$Previous -OutputPath `$OutputPath -Workers 2 -Minutes 10 -Runner '$tools\Invoke-SuiteToFile.ps1'`r`nexit `$LASTEXITCODE`r`n")
    # The inner suite puts an isolated store below LocalAppData, and the paths of the updates below that one must stay short.
    $local = Join-Path ([IO.Path]::GetTempPath()) ('pbm-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Force $local
    $run = {
        param($Repository, [string[]]$More)

        $output = Join-Path $Repository.Tools.Root ('suite-' + [Guid]::NewGuid().ToString('N') + '.txt')
        $arguments = @('-NoProfile', '-File', (Join-Path $tools 'Test-CandidateSuite.ps1'), '-Root', $Repository.Root, '-Commit', $Repository.Commit, '-Package', $Repository.Package, '-OutputPath', $output, '-Runner', $runner) + $More

        return Invoke-PluriBotProcessWithInput -FilePath 'pwsh' -Arguments $arguments -InputLines @() -Environment @{ LOCALAPPDATA = $local; PLURI_BOT_TEST_FILE_FILTER = $null; PLURI_BOT_TEST_CASE_FILTER = $null }
    }
    try {
        $updated = & $run $repository @('-Previous', $repository.Previous)
        Assert-PluriBotTrue ($updated.ExitCode -eq 0 -and $updated.StandardOutput.Contains('ALL TESTS PASSED (4)')) "The suite with the interop cases failed: $($updated.StandardOutput) $($updated.StandardError)"
        $other = & $run $sample @('-Previous', $sample.Previous)
        Assert-PluriBotTrue ($other.ExitCode -eq 0 -and $other.StandardOutput.Contains('ALL TESTS PASSED (4)')) "The suite with the interop cases of another mission failed: $($other.StandardOutput) $($other.StandardError)"
        # An earlier release that never looks for updates has no updater to test.
        $still = & $run $fixed @('-Previous', $fixed.Previous)
        Assert-PluriBotTrue ($still.ExitCode -eq 0 -and $still.StandardOutput.Contains('ALL TESTS PASSED (1)') -and $still.StandardOutput.Contains('its copies never update themselves')) "The suite with an earlier release without updates failed: $($still.StandardOutput) $($still.StandardError)"
        $alone = & $run $sample @()
        Assert-PluriBotTrue ($alone.ExitCode -eq 0 -and $alone.StandardOutput.Contains('ALL TESTS PASSED (1)')) "The suite without an earlier release failed: $($alone.StandardOutput) $($alone.StandardError)"
        # The interop cases pass here, so only the missing cases of the mission can fail the suite.
        $cases = Join-Path $repository.Root 'tests'
        [IO.File]::WriteAllText((Join-Path $cases 'Test-Sample.ps1'), "function Get-Helper { return 1 }`r`n")
        foreach ($state in @('only a helper', 'no tests folder')) {
            if ($state -ceq 'no tests folder') { Remove-Item -LiteralPath $cases -Recurse }
            $empty = & $run $repository @('-Previous', $repository.Previous)
            Assert-PluriBotTrue ($empty.ExitCode -ne 0 -and $empty.StandardOutput.Contains('declares no case in tests/Test-*.ps1') -and $empty.StandardOutput.Contains('1 FAILED, 3 PASSED')) "A repository with $state passed or failed for another reason: $($empty.StandardOutput) $($empty.StandardError)"
        }
    }
    finally { Remove-Item -LiteralPath $local -Recurse -Force -ErrorAction SilentlyContinue }
}

Invoke-PluriBotCase 'mission live check asks again until the package finds its own release, in a store of its own' {
    $repository = New-PluriBotMissionRepository -Name 'mission-live'
    $folder = Join-Path $repository.Tools.Root 'live'
    $null = New-Item -ItemType Directory -Force $folder
    # Stands in for the published package: names the store that it runs in and reports the previous release first and its own release then.
    $package = Join-Path $folder 'Sample-Bot.cmd'
    [IO.File]::WriteAllText($package, "@echo off`r`n>""$folder\store.txt"" echo %LOCALAPPDATA%`r`n>""$folder\self.txt"" echo %~f0 %*`r`nif exist ""$folder\asked"" goto current`r`n>""$folder\asked"" echo 1`r`ntype ""$folder\previous.json""`r`nexit /b 1`r`n:current`r`ntype ""$folder\current.json""`r`nexit /b 0`r`n")
    $sha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($package)))
    $report = { param([string]$File, [string]$Outcome, [string]$Tag, [string]$Release) [IO.File]::WriteAllText((Join-Path $folder $File), (ConvertTo-Json -Compress @{ outcome = $Outcome; tag = $Tag; release_sha256 = $Release }) + "`r`n") }
    & $report 'previous.json' 'other-release' $repository.PreviousTag ('0' * 64)
    & $report 'current.json' 'current' $repository.Tag $sha256
    $check = {
        param([int]$Minutes)

        Remove-Item -LiteralPath (Join-Path $folder 'asked') -Force -ErrorAction Ignore

        return Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Invoke-LiveCheck.ps1' -Arguments @('-Root', $repository.Root, '-Tag', $repository.Tag, '-Package', $package, '-Minutes', $Minutes, '-PollSeconds', '0') -Rules @()
    }
    $passed = & $check 5
    Assert-PluriBotTrue ($passed.ExitCode -eq 0 -and $passed.Text.Contains('other-release') -and $passed.Text.Contains("copies find $($repository.Tag)")) "The live check did not ask again: $($passed.Text)"
    $store = [IO.File]::ReadAllText((Join-Path $folder 'store.txt')).Trim()
    Assert-PluriBotTrue ($store -cne $env:LOCALAPPDATA -and [IO.Path]::GetFileName($store).StartsWith('pluri-bot-live-', [StringComparison]::Ordinal) -and -not (Test-Path -LiteralPath $store)) "The live check used another store or left its own behind: $store"
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $folder 'self.txt')).Trim()) "$store\Pluri-Bot\Sample-Bot.cmd --internal-live-check" 'The package did not run as the shared copy of its store.'
    $late = & $check 0
    Assert-PluriBotTrue ($late.ExitCode -ne 0 -and $late.Text.Contains('did not pass within 0 minutes')) "The live check did not stop at its limit: $($late.Text)"
    # A release with other bytes under the same tag is not the published package.
    & $report 'previous.json' 'other-release' $repository.Tag ('0' * 64)
    $other = & $check 0
    Assert-PluriBotTrue ($other.ExitCode -ne 0 -and $other.Text.Contains("The live check of $($repository.Tag) did not pass") -and $other.Text.Contains('"outcome":"other-release"') -and $other.Text.Contains('0' * 64)) "The live check did not stop over a release with other bytes for that reason: $($other.Text)"
    # An engine that runs the check only under another file name prints its usage and ends with exit code 2, which no waiting changes.
    [IO.File]::WriteAllText($package, "@echo off`r`n>>""$folder\refused.txt"" echo 1`r`n>&2 echo Usage: run the canonical Other-Bot.cmd with --internal-live-check and no other argument. Nothing was checked.`r`nexit /b 2`r`n")
    $refused = & $check 1
    Assert-PluriBotTrue ($refused.ExitCode -ne 0 -and $refused.Text.Contains('refuses to run the live check') -and $refused.Text.Contains('Usage: run the canonical')) "The live check did not name the refusal of the engine: $($refused.Text)"
    Assert-PluriBotEqual @([IO.File]::ReadAllLines((Join-Path $folder 'refused.txt'))).Count 1 'The live check asked an engine again that refuses to run it.'
}

Invoke-PluriBotCase 'mission settings tools work on the repository that its origin names' {
    $repository = New-PluriBotMissionRepository -Name 'mission-settings'
    $rules = @(@{ match = '^api --paginate --slurp repos/fixture/Sample-Bot/keys'; stdout = '[[]]' }, @{ match = '^api user$'; stdout = '{"id":1}' }, @{ match = '^api repos/fixture/Sample-Bot/environments$'; stdout = '{"environments":[]}' }, @{ match = '^api repos/fixture/Sample-Bot/rulesets$'; stdout = '[]' }, @{ match = '^api '; exit = 1 })
    $checked = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Test-ReleaseSettings.ps1' -Arguments @('-Root', $repository.Root) -Rules $rules
    Assert-PluriBotTrue ($checked.ExitCode -eq 1 -and $checked.Text.Contains('does not exist or could not be read')) "The settings check did not report the missing settings: $($checked.Text)"
    $preview = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Set-ReleaseSettings.ps1' -Arguments @('-Root', $repository.Root) -Rules $rules
    Assert-PluriBotTrue ($preview.ExitCode -eq 0 -and $preview.Text.Contains('Nothing was changed.')) "The settings preview failed: $($preview.Text)"
    foreach ($result in @($checked, $preview)) { Assert-PluriBotEqual (@($result.Calls | Where-Object { $_.Contains('astenlund/Pluri-Bot') }) -join ' | ') '' 'A settings tool asked about Pluri-Bot instead of the mission repository.' }
    # Git finds the repository around a folder that has none of its own, or only the empty .git that an interrupted git init leaves, and the
    # tools would then work on that one.
    $folder = Join-Path $repository.Root 'mission-sample'
    $terms = Join-Path $repository.Tools.Root 'terms.txt'
    [IO.File]::WriteAllText($terms, "a term`r`n")
    foreach ($state in @('no .git', 'an empty .git')) {
        if ($state -ceq 'an empty .git') { $null = New-Item -ItemType Directory (Join-Path $folder '.git') }
        foreach ($row in @(@('Set-ReleaseSettings.ps1', '-Apply'), @('Invoke-PrivacySweep.ps1', '-TermsPath', $terms, '-Range', 'HEAD'))) {
            $inner = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool $row[0] -Arguments (@('-Root', $folder) + @($row | Select-Object -Skip 1)) -Rules $rules
            Assert-PluriBotTrue ($inner.ExitCode -ne 0 -and $inner.Text.Contains('is not the root of a Git repository') -and ($inner.Calls -join '') -ceq '') "$($row[0]) worked on the repository around a folder with ${state}: $($inner.Text)"
        }
    }
}

Invoke-PluriBotCase 'mission privacy sweep reads the mission repository and says nothing about an engine release' {
    $repository = New-PluriBotMissionRepository -Name 'mission-sweep'
    $terms = Join-Path $repository.Tools.Root 'terms.txt'
    [IO.File]::WriteAllText($terms, "This is version 2`r`n")
    $swept = Invoke-PluriBotReleaseTool -Fixture $repository.Tools -Tool 'Invoke-PrivacySweep.ps1' -Arguments @('-Root', $repository.Root, '-TermsPath', $terms, '-Range', "$($repository.Commit)~1..$($repository.Commit)") -Rules @()
    Assert-PluriBotTrue ($swept.ExitCode -eq 1 -and $swept.Text.Contains('mission-sample/MISSION.md') -and -not $swept.Text.Contains('Notice')) "The sweep missed the term or gave a notice about an engine: $($swept.Text)"
}

Invoke-PluriBotCase 'mission template runs a shared tool from the Pluri-Bot commit that the workflow file names' {
    $repository = New-PluriBotMissionRepository -Name 'mission-template'
    $template = Join-Path $PSScriptRoot '..\tools\mission-template'
    $workflow = Join-Path $repository.Root '.github\workflows\release.yml'
    $null = New-Item -ItemType Directory -Force (Split-Path -Parent $workflow), (Join-Path $repository.Root 'tools')
    Copy-Item -LiteralPath (Join-Path $template 'Invoke-PluriBot.ps1') -Destination (Join-Path $repository.Root 'tools')
    # The tools of this working tree, committed to a repository that Git reaches under the address of Pluri-Bot.
    $source = Join-Path $script:ScratchRoot 'mission-template-source'
    $null = New-Item -ItemType Directory -Force $source
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\tools') -Destination $source -Recurse
    $git = { param([string[]]$Arguments) $text = (& git -C $source -c core.hooksPath=$($repository.Tools.Root)\no-hooks -c commit.gpgsign=false -c core.autocrlf=false -c user.name=fixture -c user.email=fixture@example.invalid @Arguments 2>&1 | Out-String).Trim(); if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $text" }; $text }
    $null = & $git @('init', '-q')
    $null = & $git @('add', '-A')
    $null = & $git @('commit', '--quiet', '-m', 'tools')
    $commit = & $git @('rev-parse', 'HEAD')
    $run = {
        param([string[]]$Arguments, [string]$Address = $source)

        $result = Invoke-PluriBotProcessWithInput -FilePath 'pwsh' -Arguments (@('-NoProfile', '-File', (Join-Path $repository.Root 'tools\Invoke-PluriBot.ps1')) + $Arguments) -InputLines @() -Environment @{ GIT_CONFIG_COUNT = '1'; GIT_CONFIG_KEY_0 = ('url.' + $Address.Replace('\', '/') + '.insteadOf'); GIT_CONFIG_VALUE_0 = 'https://github.com/astenlund/Pluri-Bot.git' }

        return [pscustomobject]@{ ExitCode = $result.ExitCode; Text = (ConvertTo-PluriBotUnwrappedText ($result.StandardError + $result.StandardOutput)) }
    }
    $text = [IO.File]::ReadAllText((Join-Path $template 'release.yml'))
    [IO.File]::WriteAllText($workflow, $text)
    $unset = & $run @('Build-MissionPackage')
    Assert-PluriBotTrue ($unset.ExitCode -ne 0 -and $unset.Text.Contains('at a full commit hash')) "The template ran without a commit: $($unset.Text)"
    [IO.File]::WriteAllText($workflow, $text.Replace('@COMMIT', '@' + $commit))
    $missing = & $run @('Build-MissionPackage') (Join-Path $script:ScratchRoot 'no-such-repository')
    Assert-PluriBotTrue ($missing.ExitCode -ne 0 -and $missing.Text.Contains('could not be fetched') -and @(Get-ChildItem -LiteralPath (Join-Path $repository.Root '.tmp') -Force -ErrorAction Ignore).Count -eq 0) "A failed fetch left something behind or gave another reason: $($missing.Text)"
    Remove-Item -LiteralPath $repository.Package
    $built = & $run @('Build-MissionPackage')
    Assert-PluriBotTrue ($built.ExitCode -eq 0 -and (Test-Path -LiteralPath $repository.Package)) "The template did not run the build: $($built.Text)"
    # The second use needs no repository to fetch from, and it passes the tool's own arguments on.
    $again = & $run @('Build-MissionPackage', '-OutputDirectory', (Join-Path $repository.Root 'build\again')) (Join-Path $script:ScratchRoot 'no-such-repository')
    Assert-PluriBotTrue ($again.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $repository.Root 'build\again\Sample-Bot.cmd'))) "The template did not use its kept commit or dropped an argument: $($again.Text)"
    # GitHub reads the reference in quotes as the same one.
    foreach ($quote in @("'", '"')) {
        [IO.File]::WriteAllText($workflow, ($text -creplace '(?m)^(\s*uses: )(\S+)@COMMIT', ('$1' + $quote + '$2@' + $commit + $quote)))
        $quoted = & $run @('Build-MissionPackage') (Join-Path $script:ScratchRoot 'no-such-repository')
        Assert-PluriBotTrue ([IO.File]::ReadAllText($workflow).Contains($commit + $quote) -and $quoted.ExitCode -eq 0) "The template did not read the reference in ${quote}: $($quoted.Text)"
    }
    $unknown = & $run @('Join-Engine')
    Assert-PluriBotTrue ($unknown.ExitCode -ne 0 -and $unknown.Text.Contains('Name one of Pluri-Bot') -and $unknown.Text.Contains('Invoke-MissionSuite')) "The template ran a tool that takes no mission repository: $($unknown.Text)"
}
