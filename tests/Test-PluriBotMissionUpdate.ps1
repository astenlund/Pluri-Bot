# Loaded by Test-PluriBotEngine.ps1: the cases of updates for a mission other than dlss5, and of the engine vendor that a mission is locked
# to. They use the small mission 'sample', which declares the release repository example/Sample-Bot, on the candidate's engine, on the next
# engine version and on engines of another vendor. Recorded responses stand in for GitHub, so no case reaches the network.
$script:SampleApi = 'https://api.github.com/repos/example/Sample-Bot'
$script:ForkVendor = 'other-owner/Other.Bot'

function New-PluriBotSampleBytes {
    # The sample mission as a release: MissionVersion and the engine's version and vendor as given, and any other PROJECT.json fields.
    param([int]$MissionVersion = 1, [int]$EngineVersion = $script:CandidateVersion, [string]$Vendor = '', [hashtable]$Fields = @{})

    $project = @{ mission_id = 'sample'; mission_version = $MissionVersion; package_file = 'Sample-Bot.cmd'; release_repository = 'example/Sample-Bot' }
    foreach ($name in $Fields.Keys) { $project[$name] = $Fields[$name] }
    $lines = Get-PluriBotPackageLines (New-PluriBotProjectVariantBytes -Fields $project -Bytes (New-PluriBotPlainPackageBytes))
    Set-PluriBotPackageLinesVersion $lines $EngineVersion
    if ($Vendor.Length -gt 0) { Set-PluriBotPackageLinesVendor $lines $Vendor }

    return ,(ConvertTo-PluriBotPackageBytes $lines)
}

function Set-PluriBotPackageLinesVendor {
    param([Parameter(Mandatory=$true)][AllowEmptyString()][Collections.Generic.List[string]]$Lines, [Parameter(Mandatory=$true)][string]$Vendor)

    $declaration = $Lines.FindIndex([Predicate[string]]{ param($line) $line.StartsWith('$script:PluriBot' + 'EngineVendor = ', [StringComparison]::Ordinal) })
    if ($declaration -lt 0) { throw 'The engine''s vendor declaration was not found.' }
    $Lines[$declaration] = '$script:PluriBot' + 'EngineVendor = ''' + $Vendor + ''''
}

function New-PluriBotDlssReleaseBytes {
    # The fixture's DLSS package as a release with the next mission version, or one MissionSteps higher, on the next engine version, or the
    # one given, whose vendor may be another one.
    param([string]$Vendor = '', [int]$EngineVersion = $script:LaterVersion, [int]$MissionSteps = 1)

    $lines = Get-PluriBotPackageLines (New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:CandidateIdentity.MissionVersion + $MissionSteps) })
    Set-PluriBotPackageLinesVersion $lines $EngineVersion
    if ($Vendor.Length -gt 0) { Set-PluriBotPackageLinesVendor $lines $Vendor }

    return ,(ConvertTo-PluriBotPackageBytes $lines)
}

function New-PluriBotBrokenMissionBytes {
    # The package with a mission template that its own engine refuses, as a publisher can upload it without the shared tools.
    param([Parameter(Mandatory=$true)][byte[]]$Bytes)

    return ,(New-PluriBotPackageVariant -Bytes $Bytes -Files ([ordered]@{ 'MISSION.md' = $script:PackageUtf8.GetBytes('No template.' + $script:PackageNewline) }))
}

function Write-PluriBotSampleRelease {
    # The given package as the latest release of the sample mission's repository.
    param([Parameter(Mandatory=$true)][string]$Folder, [Parameter(Mandatory=$true)][byte[]]$Package, [hashtable]$Options = @{})

    Write-PluriBotRecordedRelease -Folder $Folder -Package $Package -Api $script:SampleApi -PackageFile 'Sample-Bot.cmd' @Options
}

function Get-PluriBotSampleCurrent {
    param([Parameter(Mandatory=$true)][byte[]]$Bytes, [string]$Release = 'none')

    $identity = Get-PluriBotBootstrapIdentity -Bytes $Bytes

    return [pscustomobject]@{ Engine = $identity.Version; EngineVendor = $identity.EngineVendor; MissionVersion = [int]$identity.MissionVersion; Release = $Release; PublishedSha256 = $identity.PublishedSha256; Unedited = $true }
}

function Invoke-PluriBotSampleFetch {
    # What the worker does for a copy: reads the latest release and stages it. Returns the staging result, or the refusal as a failed one.
    param([Parameter(Mandatory=$true)][byte[]]$Copy)

    $scope = Get-PluriBotUpdateScope (Get-PluriBotBootstrapIdentity -Bytes $Copy)
    try { return Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate -Scope $scope) -Current (Get-PluriBotSampleCurrent $Copy) }
    catch { return [pscustomobject]@{ State = 'failed'; Reason = (Get-PluriBotInnermostMessage $_.Exception) } }
}

function Write-PluriBotSampleEngineTrust {
    # Records the package's engine as its own launch does, since only the running engine records itself.
    param([Parameter(Mandatory=$true)]$Identity)

    $saved = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    $lock = Enter-PluriBotBootstrapLock
    try {
        $script:PluriBotExecutingEngineSha256 = $Identity.EngineSha256
        Write-PluriBotEngineTrust $Identity
    }
    finally {
        $script:PluriBotExecutingEngineSha256 = $saved
        Exit-PluriBotBootstrapLock $lock
    }
}

function New-PluriBotSampleLaunchFixture {
    # An isolated copy of a sample package whose engine this machine already trusts, with a stub Claude Code. The stub's own output goes to
    # its console, so it records its run in a file, and it stays open for up to 90 seconds until the file it is told to wait for exists.
    param([Parameter(Mandatory=$true)][string]$Name, [Parameter(Mandatory=$true)][byte[]]$Bytes, [switch]$NoTrust)

    $fixture = New-PluriBotIsolatedLaunchFixture -Name $Name -NoReleaseRecord -StubBody @(
        'if defined PLURI_BOT_TEST_RAN_PATH echo ran> "%PLURI_BOT_TEST_RAN_PATH%"'
        'if defined PLURI_BOT_TEST_WAIT_PATH for /l %%i in (1,1,90) do if not exist "%PLURI_BOT_TEST_WAIT_PATH%" ping -n 2 127.0.0.1 >nul'
        'exit /b 0'
    )
    [IO.File]::Delete($fixture.Updater)
    $fixture.Updater = Join-Path $fixture.Game 'Sample-Bot.cmd'
    [IO.File]::WriteAllBytes($fixture.Updater, $Bytes)
    if (-not $NoTrust) {
        $identity = Get-PluriBotBootstrapIdentity -Bytes $Bytes
        Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $identity.Version = $identity.EngineSha256 } -History @{ sample = @($identity.Version) }
    }

    return $fixture
}

Invoke-PluriBotCase 'mission update a project declares its release repository, and dlss5 only its own' {
    $sample = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes) -Strict
    $scope = Get-PluriBotUpdateScope $sample
    Assert-PluriBotTrue ($scope.Repository -ceq 'example/Sample-Bot' -and $scope.PackageFile -ceq 'Sample-Bot.cmd' -and -not $scope.HasSlot -and $scope.StagedPath -ceq 'updates/release-sample/staged.cmd') "The sample mission has another update scope: $($scope | ConvertTo-Json -Compress)"
    $written = $script:PackageUtf8.GetString((ConvertTo-PluriBotProjectConfigBytes $sample.Project))
    Assert-PluriBotTrue $written.Contains('example/Sample-Bot') "A rewritten PROJECT.json lost the release repository: $written"
    $none = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Fields @{ release_repository = $null }) -Strict
    Assert-PluriBotTrue ($null -eq (Get-PluriBotUpdateScope $none) -and $null -eq (Get-PluriBotPairKey $none)) 'A mission without a release repository has an update scope.'
    foreach ($bad in @('example', 'example/..', 'exa_mple/Bot', 'https://github.com/example/Bot', 'example/Bot/more')) {
        $refusal = Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Fields @{ release_repository = $bad }) -Strict }
        Assert-PluriBotTrue $refusal.Contains('release_repository') "The repository '$bad' was not refused by its field: $refusal"
    }
    $unversioned = Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Fields @{ mission_version = $null }) -Strict }
    Assert-PluriBotTrue $unversioned.Contains('needs mission_version') "A repository without a mission version was not refused: $unversioned"
    # The lines of the mission are replaced, because the helpers that change a package read it back, and every reading refuses this one.
    $files = [ordered]@{}
    foreach ($name in $script:ReleaseIdentity.MissionFiles.Keys) { $files[$name] = [byte[]]$script:ReleaseIdentity.MissionFiles[$name] }
    $before = [string[]]@(ConvertTo-PluriBotMissionBody $files)
    $project = $script:PackageUtf8.GetString($files['PROJECT.json']) | ConvertFrom-Json -AsHashtable
    $project['release_repository'] = 'example/Sample-Bot'
    $files['PROJECT.json'] = $script:PackageUtf8.GetBytes(($project | ConvertTo-Json -Compress -Depth 32) + $script:PackageNewline)
    $lines = Get-PluriBotPackageLines $script:ReleaseBytes
    $start = $lines.IndexOf($before[0])
    $lines.RemoveRange($start, $before.Count)
    $lines.InsertRange($start, [string[]]@(ConvertTo-PluriBotMissionBody $files))
    $moved = ConvertTo-PluriBotPackageBytes $lines
    $refusal = Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes $moved -Strict }
    Assert-PluriBotTrue $refusal.Contains('released only from astenlund/DLSS5-Bot') "A dlss5 package declared another repository: $refusal"
    # The release reader uses the other reading, and it must refuse the package too, because the launch of an updated copy would.
    $responses = Join-Path $script:ScratchRoot 'dlss-moved-responses'
    Write-PluriBotRecordedRelease -Folder $responses -Package $script:CandidateBytes
    [IO.File]::WriteAllBytes((Join-Path $responses 'package.bin'), $moved)
    $hash = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($moved))
    [IO.File]::WriteAllText((Join-Path $responses 'sum.bin'), $hash + "  DLSS5-Bot.cmd`n")
    $latest = [IO.File]::ReadAllText((Join-Path $responses 'latest.json')) | ConvertFrom-Json
    $latest.assets[0].size = $moved.Length
    $latest.assets[0].digest = 'sha256:' + $hash
    $latest.assets[1].size = [IO.FileInfo]::new((Join-Path $responses 'sum.bin')).Length
    [IO.File]::WriteAllText((Join-Path $responses 'latest.json'), ($latest | ConvertTo-Json -Depth 5 -Compress))
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'dlss-moved') -Action {
        [IO.Directory]::CreateDirectory((Get-PluriBotStorePath)) | Out-Null
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'test-store.marker'), "isolated test store`r`n")
        $refusal = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Get-PluriBotTestRefusal { Get-PluriBotRemoteCandidate } }
        Assert-PluriBotTrue $refusal.Contains('released only from astenlund/DLSS5-Bot') "The release reader took a dlss5 package of another repository: $refusal"
    }
}

Invoke-PluriBotCase 'mission update an engine names its vendor in its hashed text' {
    $own = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $fork = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Vendor $script:ForkVendor)
    Assert-PluriBotTrue ($own.EngineVendor -ceq 'astenlund/Pluri-Bot' -and $fork.EngineVendor -ceq $script:ForkVendor -and $own.EngineSha256 -cne $fork.EngineSha256) 'The vendor is not read, or is not part of the engine hash.'
    $prefix = '$script:PluriBot' + 'EngineVendor'
    # Only an engine from before the declaration may lack it, and it is then Pluri-Bot's.
    foreach ($version in @(5, 6, $script:LaterVersion)) {
        $lines = Get-PluriBotPackageLines (New-PluriBotPlainPackageBytes)
        Set-PluriBotPackageLinesVersion $lines $version
        Assert-PluriBotEqual $lines.RemoveAll([Predicate[string]]{ param($line) $line.StartsWith($prefix + ' = ', [StringComparison]::Ordinal) }) 1 'The declaration was not removed once.'
        $bare = ConvertTo-PluriBotPackageBytes $lines
        if ($version -eq 5) { Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes $bare).EngineVendor 'astenlund/Pluri-Bot' 'An engine from before the declaration has another vendor.' }
        else { Assert-PluriBotEqual (Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes $bare }) 'Invalid engine vendor declaration.' "An engine of version $version without a vendor was read." }
    }
    # The hash leaves out what a section holds, so a declaration there names no vendor.
    $sectioned = {
        param([switch]$KeepOwn)

        $lines = Get-PluriBotPackageLines (New-PluriBotPlainPackageBytes)
        if (-not $KeepOwn) { $null = $lines.RemoveAll([Predicate[string]]{ param($line) $line.StartsWith($prefix + ' = ', [StringComparison]::Ordinal) }) }
        $lines.InsertRange($lines.IndexOf('### === DLSS5_SECTION_STATE_END ===') + 1, [string[]]@('### === DLSS5_SECTION_EXTRA_BEGIN ===', "$prefix = '$($script:ForkVendor)'", '### === DLSS5_SECTION_EXTRA_END ==='))

        return ,(ConvertTo-PluriBotPackageBytes $lines)
    }
    Assert-PluriBotEqual (Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes (& $sectioned) -Strict }) 'Invalid engine vendor declaration.' 'A vendor that only a section names was read.'
    Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes (& $sectioned -KeepOwn) -Strict).EngineVendor 'astenlund/Pluri-Bot' 'A section changed the vendor that the engine names.'
    foreach ($bad in @(@("$prefix = 'a/b'", "$prefix = 'a/b'"), @("$prefix = 'a'"), @("$prefix = `"a/b`""), @("$prefix='a/b'"), @("$prefix = 'a/b' # note"))) {
        $refusal = Get-PluriBotTestRefusal { Get-PluriBotDeclaredVendor -Lines $bad -Version $script:CandidateVersion }
        Assert-PluriBotEqual $refusal 'Invalid engine vendor declaration.' "A malformed vendor declaration was read: $($bad -join ' | ')"
    }
}

Invoke-PluriBotCase 'mission update engine records are kept per vendor and a mission keeps its first vendor' {
    $own = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $fork = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Vendor $script:ForkVendor)
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'vendor-records') -Action {
        Write-PluriBotSampleEngineTrust $own
        $refusal = Get-PluriBotTestRefusal { Write-PluriBotSampleEngineTrust $fork }
        Assert-PluriBotTrue ($refusal.Contains('comes from ' + $script:ForkVendor) -and $refusal.Contains('only on engines from astenlund/Pluri-Bot')) "The locked mission took another vendor's engine: $refusal"
        # Another mission may run on the fork, whose engine has the same version number and another hash.
        $other = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Vendor $script:ForkVendor -Fields @{ mission_id = 'other' })
        Write-PluriBotSampleEngineTrust $other
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ((Get-PluriBotEngineRecord $own $trust) -ceq $own.EngineSha256 -and (Get-PluriBotEngineRecord $other $trust) -ceq $other.EngineSha256) 'Two vendors'' records of one version number collided.'
        Assert-PluriBotTrue ($trust.EngineEntries.Count -eq 1 -and (Get-PluriBotMissionVendor $trust 'other') -ceq $script:ForkVendor -and (Get-PluriBotMissionVendor $trust 'sample') -ceq 'astenlund/Pluri-Bot') 'The records do not hold each mission''s vendor.'
        Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity $fork -Trust $trust).Action 'refuse' 'Admission let the locked mission run on another vendor''s engine.'
    }
    # A mission that ran before engines recorded a vendor belongs to the original vendor.
    $legacy = (New-PluriBotTrustFixture -Engine @{ 5 = ('a' * 64) } -History @{ sample = @(5) }).Trust
    Assert-PluriBotEqual (Get-PluriBotMissionVendor $legacy 'sample') 'astenlund/Pluri-Bot' 'An earlier mission history does not count as the original vendor''s.'
    Assert-PluriBotEqual (Get-PluriBotMissionVendor $legacy 'new-mission') $null 'A mission that never ran is locked.'
}

Invoke-PluriBotCase 'mission update stages and applies a release, and leaves the DLSS records and the shared copy alone' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $nextIdentity = Get-PluriBotBootstrapIdentity -Bytes $next
    $responses = Join-Path $script:ScratchRoot 'sample-update-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $copy
    Invoke-PluriBotPackageInteraction -Name 'sample-update' -Bytes $copy -Action {
        param($path, $game)

        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy) } finally { Exit-PluriBotBootstrapLock $lock }
        # While the copy's own release is the latest, a session records it, which shows later that the copy is unedited.
        $current = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $current.State 'no-update' "The copy's own release was not recognized: $($current | ConvertTo-Json -Compress)"
        Write-PluriBotSampleRelease -Folder $responses -Package $next
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ($trust.Releases.Count -eq 0 -and $trust.MissionReleases['sample/example/sample-bot'].Count -eq 2 -and $trust.MissionRepositories['sample'] -ceq 'example/Sample-Bot') 'The release was not recorded for its own mission.'
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path)) -Strict
        Assert-PluriBotTrue ($update.Reexecute -and $update.EngineSha256 -ceq $nextIdentity.EngineSha256 -and $after.PublishedSha256 -ceq $nextIdentity.Sha256 -and -not $after.State.Armed) 'The copy did not take the release disarmed.'
        # The next engine derives its trust from the download, so the launch goes on without a question.
        $stage = (Read-PluriBotSharedBootstrapState -Scope (Get-PluriBotUpdateScope $after)).Stage
        Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity $after -Trust $trust -MissionStage $stage.Identity).Action 'derive' 'The downloaded engine is not admitted from its release.'
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath (Get-PluriBotStorePath 'DLSS5-Bot.cmd')) -and -not (Test-Path -LiteralPath (Get-PluriBotStorePath 'Sample-Bot.cmd')) -and -not (Test-Path -LiteralPath (Get-PluriBotStorePath 'updates/stage.json'))) 'The update wrote a shared copy or the DLSS download.'
        # An older copy put back takes the release again, and the release is never replaced by an older one.
        Write-PluriBotSampleRelease -Folder $responses -Package $copy
        $older = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotTrue ($older.State -cne 'staged' -and (Read-PluriBotSharedBootstrapState -Scope (Get-PluriBotUpdateScope $after)).Stage.Identity.Sha256 -ceq $nextIdentity.Sha256) "An older release replaced the download: $($older | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update keeps an edited mission, replaces its engine and offers the release''s mission' {
    $release = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $nextIdentity = Get-PluriBotBootstrapIdentity -Bytes $next
    $responses = Join-Path $script:ScratchRoot 'sample-edited-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $next
    $template = $script:PackageUtf8.GetString((Get-PluriBotBootstrapIdentity -Bytes $release).MissionFiles['MISSION.md'])
    $edited = New-PluriBotPackageVariant -Bytes $release -Files ([ordered]@{ 'MISSION.md' = $script:PackageUtf8.GetBytes($template.Replace('Greet.', 'Greet warmly.')) })
    Invoke-PluriBotPackageInteraction -Name 'sample-edited' -Bytes $edited -Action {
        param($path, $game)

        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $release); Write-PluriBotReleaseTrust (Get-PluriBotBootstrapIdentity -Bytes $release) } finally { Exit-PluriBotBootstrapLock $lock }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $release }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        $console = New-PluriBotSubstitutedConsole @()
        $script:PluriBotConsole = $console
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))
        $text = $script:PackageUtf8.GetString($after.MissionFiles['MISSION.md'])
        Assert-PluriBotTrue ($update.Reexecute -and $after.EngineSha256 -ceq $nextIdentity.EngineSha256 -and $text.Contains('Greet warmly.') -and $after.State.MissionEdited -and -not $after.State.Armed) "The edited copy did not keep its mission on the new engine: $($console.Output -join ' | ')"
        Assert-PluriBotTrue $after.State.Update.KeptMission 'The copy does not record that it kept its mission.'
        $slot = Get-PluriBotOfferedReleaseSlot -Current $after -Offered $nextIdentity.MissionSha256 -State (Read-PluriBotSharedBootstrapState -AllowUnavailable -Scope (Get-PluriBotUpdateScope $after))
        Assert-PluriBotEqual $slot.Sha256 $nextIdentity.Sha256 'The offered mission is not the downloaded release''s.'

        # The user can merge the offered mission into the edit, or take it instead of the edit.
        $updated = [IO.File]::ReadAllBytes($path)
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $path
        $run = Invoke-PluriBotMergeWithAgent -PackagePath $path -Keys @('y', 'Enter') -Write {
            param($Scratch)
            $merged = Join-Path $Scratch 'merged'
            Get-ChildItem -LiteralPath (Join-Path $Scratch 'release') -File | Copy-Item -Destination $merged
            $file = Join-Path $merged 'MISSION.md'
            [IO.File]::WriteAllText($file, [IO.File]::ReadAllText($file).Replace('Greet.', 'Greet warmly and briefly.'), $script:PackageUtf8)
        }
        $merged = Get-PluriBotPackageIdentityAt $path
        Assert-PluriBotTrue ($run.Message.Length -eq 0 -and $script:PackageUtf8.GetString($merged.MissionFiles['MISSION.md']).Contains('Greet warmly and briefly.')) "The merged mission was not written: $($run.Message) $($run.Text)"
        Assert-PluriBotTrue ($merged.State.MissionEdited -and $merged.State.ReplacedMissionHash -ceq $nextIdentity.MissionSha256 -and -not $merged.State.Armed) 'The merge did not leave an edited, disarmed copy with the release''s mission as the replaced one.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.bkp')) -Right $updated) 'The merge did not keep the edited file as the .bkp.'
        [IO.File]::WriteAllBytes($path, $updated)
        Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $merged.State) (Get-PluriBotPairKey $nextIdentity) 'The merge did not keep the copy''s own release.'
        # A merge that gives the copy another mission starts from the version that the result carries, as Absorb does.
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $path
        $script:OtherProject = [byte[]](Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -Fields @{ mission_id = 'moved'; release_repository = 'example/Moved-Bot' })).MissionFiles['PROJECT.json']
        $run = Invoke-PluriBotMergeWithAgent -PackagePath $path -Keys @('y', 'Enter') -Write {
            param($Scratch)
            Get-ChildItem -LiteralPath (Join-Path $Scratch 'release') -File | Copy-Item -Destination (Join-Path $Scratch 'merged')
            [IO.File]::WriteAllBytes((Join-Path $Scratch 'merged\PROJECT.json'), $script:OtherProject)
        }
        $other = Get-PluriBotPackageIdentityAt $path
        Assert-PluriBotEqual $other.MissionId 'moved' "The merged project was not written: $($run.Message) $($run.Text)"
        Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $other.State) 'none' 'The merge gave another mission the release of the earlier one.'
        [IO.File]::WriteAllBytes($path, $updated)
        $script:PluriBotExecutingIdentity = Get-PluriBotPackageIdentityAt $path
        [IO.File]::Delete($path + '.bkp')
        Invoke-PluriBotTakeReleaseMission -Path $path -ExpectMission $after.MissionSha256 -Offered $nextIdentity.MissionSha256
        $taken = Get-PluriBotPackageIdentityAt $path
        Assert-PluriBotTrue ($taken.PublishedSha256 -ceq $nextIdentity.Sha256 -and -not $taken.State.MissionEdited -and -not $taken.State.Armed) 'Take did not leave the downloaded release in its published form, disarmed.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.bkp')) -Right $updated) 'Take did not keep the edited file as the .bkp.'
    }
}

Invoke-PluriBotCase 'mission update refuses a release of another mission, file name, repository or vendor, and an engine its vendor did not publish' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $rows = @(
        [pscustomobject]@{ Name = 'mission'; Package = (New-PluriBotSampleBytes -MissionVersion 2 -Fields @{ mission_id = 'other' }); Options = @{}; Reason = 'is not a package of the mission sample' }
        [pscustomobject]@{ Name = 'file'; Package = (New-PluriBotSampleBytes -MissionVersion 2 -Fields @{ package_file = 'Other-Bot.cmd' }); Options = @{}; Reason = 'declares the file name Other-Bot.cmd, not Sample-Bot.cmd' }
        [pscustomobject]@{ Name = 'repository'; Package = (New-PluriBotSampleBytes -MissionVersion 2 -Fields @{ release_repository = 'example/Moved-Bot' }); Options = @{}; Reason = 'declares the release repository example/Moved-Bot, not example/Sample-Bot' }
        [pscustomobject]@{ Name = 'vendor'; Package = (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion -Vendor $script:ForkVendor); Options = @{}; Reason = 'only on engines from astenlund/Pluri-Bot' }
        [pscustomobject]@{ Name = 'unpublished'; Package = $next; Options = @{ NoVendorRelease = $true; Index = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 404; body = 'latest.json' } } }; Reason = 'has no engine release at its vendor astenlund/Pluri-Bot' }
        [pscustomobject]@{ Name = 'checksum'; Package = $next; Options = @{ VendorEngineSha256 = ('b' * 64) }; Reason = 'is not the engine that its vendor astenlund/Pluri-Bot published' }
        [pscustomobject]@{ Name = 'digest'; Package = $next; Options = @{ VendorDigest = ('sha256:' + 'c' * 64) }; Reason = 'is not the engine that its vendor astenlund/Pluri-Bot published' }
    )
    foreach ($row in $rows) {
        $responses = Join-Path $script:ScratchRoot ('sample-refuse-responses-' + $row.Name)
        Write-PluriBotSampleRelease -Folder $responses -Package $row.Package -Options $row.Options
        Invoke-PluriBotPackageInteraction -Name ('sample-refuse-' + $row.Name) -Bytes $copy -Action {
            param($path, $game)

            $lock = Enter-PluriBotBootstrapLock
            try { Write-PluriBotEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy) } finally { Exit-PluriBotBootstrapLock $lock }
            $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
            Assert-PluriBotTrue ($result.State -cne 'staged' -and ([string]$result.Reason).Contains($row.Reason)) "The $($row.Name) row was not refused for its reason: $($result | ConvertTo-Json -Compress)"
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.MissionReleases.Count -eq 0 -and -not (Test-Path -LiteralPath (Get-PluriBotStorePath 'updates/release-sample/staged.cmd'))) "The refused $($row.Name) release left a record or a download."
        }
    }
    # An engine file without a reported digest is downloaded and hashed instead.
    $responses = Join-Path $script:ScratchRoot 'sample-refuse-responses-none'
    Write-PluriBotSampleRelease -Folder $responses -Package $next -Options @{ VendorDigest = 'none' }
    Invoke-PluriBotPackageInteraction -Name 'sample-refuse-none' -Bytes $copy -Action {
        param($path, $game)

        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "A release whose engine digest GitHub does not report was refused: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update checks the vendor''s release also for an engine that the user approved here' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $responses = Join-Path $script:ScratchRoot 'sample-approved-responses'
    $missing = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 404; body = 'latest.json' } }
    Write-PluriBotSampleRelease -Folder $responses -Package $next -Options @{ NoVendorRelease = $true; Index = $missing }
    Invoke-PluriBotPackageInteraction -Name 'sample-approved' -Bytes $copy -Action {
        param($path, $game)

        # Another mission's package brought the later engine, and the user approved it on its first use.
        $engines = @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256; $script:LaterVersion = (Get-PluriBotBootstrapIdentity -Bytes $next).EngineSha256 }
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Engine $engines -History @{ sample = @($script:CandidateVersion); other = @($script:LaterVersion) }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotTrue ($result.State -cne 'staged' -and ([string]$result.Reason).Contains('has no engine release at its vendor astenlund/Pluri-Bot')) "An approved engine that its vendor did not publish was staged: $($result | ConvertTo-Json -Compress)"
        Write-PluriBotSampleRelease -Folder $responses -Package $next
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The published engine was refused: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update a release that needs no download leaves the mission free to update from another repository' {
    $copy = New-PluriBotSampleBytes -MissionVersion 5
    $responses = Join-Path $script:ScratchRoot 'sample-untied-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $copy
    $moved = @{ release_repository = 'example/Moved-Bot' }
    Invoke-PluriBotPackageInteraction -Name 'sample-untied' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'no-update' "The copy's own release was not recognized: $($result | ConvertTo-Json -Compress)"
        $other = Join-Path $script:ScratchRoot 'sample-untied-moved'
        # The other repository has a release of its own under the same versions, and then one with a lower mission version.
        $twin = New-PluriBotSampleBytes -MissionVersion 5 -Fields $moved
        Write-PluriBotRecordedRelease -Folder $other -Package $twin -Api 'https://api.github.com/repos/example/Moved-Bot' -PackageFile 'Sample-Bot.cmd'
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $other -Action { Invoke-PluriBotSampleFetch $twin }
        Assert-PluriBotEqual $result.State 'no-update' "A release collided with one of another repository: $($result | ConvertTo-Json -Compress)"
        # That release is only recorded, so nothing ties the mission yet, and a third repository has no records to compare with.
        $moved = @{ release_repository = 'example/Third-Bot' }
        Write-PluriBotRecordedRelease -Folder $other -Package (New-PluriBotSampleBytes -MissionVersion 3 -Fields $moved) -Api 'https://api.github.com/repos/example/Third-Bot' -PackageFile 'Sample-Bot.cmd'
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $other -Action { Invoke-PluriBotSampleFetch (New-PluriBotSampleBytes -MissionVersion 2 -Fields $moved) }
        Assert-PluriBotEqual $result.State 'staged' "The first update was refused for a repository that never updated the mission: $($result | ConvertTo-Json -Compress)"
        Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.MissionRepositories['sample'] 'example/Third-Bot' 'The first update did not tie the mission to its repository.'
    }
}

Invoke-PluriBotCase 'mission update a stopped download ties the mission to no repository, and a complete one is tied when it is applied' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-stopped-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    Invoke-PluriBotPackageInteraction -Name 'sample-stopped' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        # Each block replaces one of the engine's functions for the functions that it calls, so the download stops at that write.
        $result = & {
            $replace = ${function:Invoke-PluriBotAtomicReplacement}
            function Invoke-PluriBotAtomicReplacement {
                param([string]$Path, [byte[]]$Bytes, [switch]$GamePath, $ExpectedSnapshot)

                if ($Path.EndsWith('stage.json', [StringComparison]::Ordinal)) { throw [IO.IOException]::new('stopped at the stage record') }
                & $replace @PSBoundParameters
            }
            Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        }
        Assert-PluriBotTrue ($result.State -ceq 'failed' -and $result.Reason -ceq 'stopped at the stage record') "The download did not stop at its record: $($result | ConvertTo-Json -Compress)"
        Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.MissionRepositories.Count 0 'A download that never completed tied the mission.'
        $result = & {
            function Write-PluriBotMissionRepository { throw [IO.IOException]::new('stopped at the repository') }
            Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        }
        Assert-PluriBotEqual $result.Reason 'stopped at the repository' 'The download did not stop after its record.'
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        Assert-PluriBotTrue ($update.Reexecute -and (Read-PluriBotTrustState).Trust.MissionRepositories['sample'] -ceq 'example/Sample-Bot') 'The applied download did not tie the mission to its repository.'
    }
}

Invoke-PluriBotCase 'mission update a complete download without its tie keeps the mission from another repository that finds it first' {
    $moved = New-PluriBotSampleBytes -Fields @{ release_repository = 'example/Moved-Bot' }
    $responses = Join-Path $script:ScratchRoot 'sample-found-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2)
    Write-PluriBotRecordedRelease -Folder ($responses + '-moved') -Package (New-PluriBotSampleBytes -MissionVersion 3 -Fields @{ release_repository = 'example/Moved-Bot' }) -Api 'https://api.github.com/repos/example/Moved-Bot' -PackageFile 'Sample-Bot.cmd'
    foreach ($first in @('launch', 'session')) {
        Invoke-PluriBotPackageInteraction -Name ('sample-found-' + $first) -Bytes $moved -Action {
            param($path, $game)

            Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $moved)
            $result = & {
                function Write-PluriBotMissionRepository { throw [IO.IOException]::new('stopped at the repository') }
                Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch (New-PluriBotSampleBytes) }
            }
            Assert-PluriBotEqual $result.Reason 'stopped at the repository' 'The download did not stop after its record.'
            if ($first -ceq 'launch') {
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
                $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
                Assert-PluriBotTrue (-not $update.Reexecute) 'The copy took a release of another repository.'
                $told = $script:PluriBotConsole.Output -join "`n"
            }
            else {
                $told = (Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder ($responses + '-moved') -Action { Invoke-PluriBotSampleFetch $moved }).Reason
            }
            Assert-PluriBotTrue ($told.Contains('only from example/Sample-Bot') -and -not $told.Contains('Move ')) "The $first did not refuse the copy for its repository: $told"
            $state = Read-PluriBotSharedBootstrapState -Scope (Get-PluriBotUpdateScope (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)))
            Assert-PluriBotTrue ($state.Machine.Trust.MissionRepositories['sample'] -ceq 'example/Sample-Bot' -and $state.Stage.Kind -ceq 'trusted') "The $first did not keep the download and the tie of the first repository."
        }
    }
}

Invoke-PluriBotCase 'mission update a copy that absorbs another release repository starts from the version that it carries' {
    $copy = New-PluriBotSampleBytes -MissionVersion 5
    $responses = Join-Path $script:ScratchRoot 'sample-absorbed-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $copy
    $moved = New-PluriBotSampleBytes -MissionVersion 5 -Fields @{ release_repository = 'example/Moved-Bot' }
    Write-PluriBotRecordedRelease -Folder ($responses + '-moved') -Package $moved -Api 'https://api.github.com/repos/example/Moved-Bot' -PackageFile 'Sample-Bot.cmd'
    Invoke-PluriBotPackageInteraction -Name 'sample-absorbed' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'no-update' 'The copy did not find its own release.'
        $dropped = Join-Path (Split-Path -Parent $game) 'PROJECT.json'
        $rows = @(
            [pscustomobject]@{ Repository = 'Example/sample-bot'; Own = "$($script:CandidateVersion)-5" }
            [pscustomobject]@{ Repository = 'example/Moved-Bot'; Own = 'none' }
        )
        foreach ($row in $rows) {
            $project = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -MissionVersion 4 -Fields @{ release_repository = $row.Repository })).MissionFiles['PROJECT.json']
            [IO.File]::WriteAllBytes($dropped, [byte[]]$project)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $path -Files @($dropped) -Headless) 0 "The project was not absorbed: $($script:PluriBotConsole.Output -join '|')"
            $edited = Read-PluriBotInstalledBootstrap -Path $path -GamePath
            Assert-PluriBotEqual (Get-PluriBotOwnRelease $edited (Read-PluriBotTrustState).Trust) $row.Own "Absorbing the repository $($row.Repository) left another own release."
        }
        $current = [pscustomobject]@{ Engine = $edited.Version; MissionVersion = [int]$edited.MissionVersion; Release = $row.Own; PublishedSha256 = $edited.PublishedSha256; Unedited = $false }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder ($responses + '-moved') -Action { Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate -Scope (Get-PluriBotUpdateScope $edited)) -Current $current }
        Assert-PluriBotEqual $result.State 'staged' "The copy missed a release of its new repository: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update a release whose engine refuses its mission is not downloaded' {
    foreach ($version in @($script:CandidateVersion, $script:LaterVersion)) {
        $copy = New-PluriBotSampleBytes
        $responses = Join-Path $script:ScratchRoot ('sample-broken-responses-' + $version)
        Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotBrokenMissionBytes (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $version))
        Invoke-PluriBotPackageInteraction -Name ('sample-broken-' + $version) -Bytes $copy -Action {
            param($path, $game)

            Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
            $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
            Assert-PluriBotTrue ($result.State -ceq 'failed' -and $result.Reason.Contains("Release v$version-2 was not downloaded: version ${version}'s engine did not accept the release's mission: ") -and $result.Reason.Contains('MISSION.md must start with @@template.')) "The release was not refused for its mission: $($result | ConvertTo-Json -Compress)"
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.MissionReleases.Count -eq 0 -and $trust.MissionRepositories.Count -eq 0 -and -not (Test-Path -LiteralPath (Get-PluriBotStorePath 'updates/release-sample/staged.cmd'))) 'The refused release left a record or a download.'
        }
    }
}

Invoke-PluriBotCase 'mission update another mission''s download does not keep a package on the same published engine from its first use' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-neighbor-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    Invoke-PluriBotPackageInteraction -Name 'sample-neighbor' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not downloaded: $($result | ConvertTo-Json -Compress)"
        $lines = Get-PluriBotPackageLines (ConvertTo-PluriBotUnmarkedBytes (New-PluriBotPlainPackageBytes))
        Set-PluriBotPackageLinesVersion $lines $script:LaterVersion
        $neighbor = ConvertTo-PluriBotPackageBytes $lines
        $trust = (Read-PluriBotTrustState).Trust
        foreach ($package in @($neighbor, (New-PluriBotDlssReleaseBytes))) {
            $identity = Get-PluriBotBootstrapIdentity -Bytes $package
            Assert-PluriBotEqual (Get-PluriBotEngineAdmission -Identity $identity -Trust $trust).Action 'first-use' "The download kept the mission $($identity.MissionId) from its first use."
        }
        # Other bytes at that engine version were not found published, so the download still speaks against them.
        $changed = Get-PluriBotEngineAdmission -Identity (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLocalEngineBytes -Bytes $neighbor -Mark $null)) -Trust $trust
        Assert-PluriBotTrue ($changed.Action -ceq 'refuse' -and $changed.Reason.Contains('is not trusted on this machine yet')) "An engine that nobody published reached its first use: $($changed.Action) $($changed.Reason)"
    }
}

Invoke-PluriBotCase 'mission update the menu tells once of a refusal that came after its session' {
    foreach ($bytes in @((New-PluriBotSampleBytes), $script:CandidateBytes)) {
        $mission = (Get-PluriBotBootstrapIdentity -Bytes $bytes).MissionId
        Invoke-PluriBotPackageInteraction -Name ('menu-told-' + $mission) -Bytes $bytes -Action {
            param($path, $game)

            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath)
            Write-PluriBotRefusalMessage -MissionId $mission -LaunchId ('a' * 32) -Message 'The reason.'
            foreach ($expected in @(1, 0)) {
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('q', 'Enter')
                $null = Invoke-PluriBotMenu -Path $path
                $told = @($script:PluriBotConsole.Output | Where-Object { $_ -ceq 'An earlier check for a newer release ended without an update: The reason.' }).Count
                Assert-PluriBotEqual $told $expected "The menu of $mission told the refusal another number of times: $($script:PluriBotConsole.Output -join '|')"
            }
        }
    }
}

Invoke-PluriBotCase 'mission update a copy that this computer has no record of never takes a release of a lower mission version' {
    $installed = New-PluriBotSampleBytes -MissionVersion 3
    $responses = Join-Path $script:ScratchRoot 'sample-lower-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2)
    Invoke-PluriBotPackageInteraction -Name 'sample-lower' -Bytes $installed -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $installed)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $installed }
        Assert-PluriBotEqual $result.State 'no-update' "A lower release was staged for the copy: $($result | ConvertTo-Json -Compress)"
        # An older copy on the same computer may download that release, which must not reach the higher copy either.
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch (New-PluriBotSampleBytes) }
        Assert-PluriBotEqual $result.State 'staged' "The older copy did not download its release: $($result | ConvertTo-Json -Compress)"
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        Assert-PluriBotTrue (-not $update.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path), [byte[]]$installed)) 'The copy took a release of a lower mission version.'
    }
}

Invoke-PluriBotCase 'mission update a copy that stopped declaring its repository while the launch started is left as it is' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-left-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    $project = $script:PackageUtf8.GetBytes('{"mission_id":"sample","mission_version":1,"package_file":"Sample-Bot.cmd","rerun":false,"approval_mode":"default"}' + $script:PackageNewline)
    $left = New-PluriBotPackageVariant -Bytes $copy -Files ([ordered]@{ 'PROJECT.json' = $project }) -State (New-PluriBotStateLines -MissionEdited $true)
    Invoke-PluriBotPackageInteraction -Name 'sample-left' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        $executing = Read-PluriBotInstalledBootstrap -Path $path -GamePath
        # Another window absorbs a PROJECT.json without the repository after this launch read its own file.
        [IO.File]::WriteAllBytes($path, $left)
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing $executing
        Assert-PluriBotTrue (-not $update.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path), [byte[]]$left)) 'A copy without a release repository was updated.'
    }
}

Invoke-PluriBotCase 'mission update the check of an edited mission works for a package named copy.cmd' {
    $named = @{ package_file = 'copy.cmd' }
    $copy = New-PluriBotSampleBytes -Fields $named
    $next = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion -Fields $named)
    Invoke-PluriBotPackageInteraction -Name 'sample-copy-name' -Bytes $copy -Action {
        param($path, $game)

        $refusal = Invoke-PluriBotReleaseCheck -Bytes (New-PluriBotSampleBytes -EngineVersion $script:LaterVersion -Fields $named) -Chosen $next
        Assert-PluriBotEqual $refusal '' 'The release''s engine could not check a package named copy.cmd.'
    }
}

Invoke-PluriBotCase 'mission update a found release whose engine could not be checked is reported when the session ends' {
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-unchecked' -Bytes (New-PluriBotSampleBytes)
    $responses = Join-Path $fixture.Root 'responses'
    $limited = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 429; body = 'latest.json' } }
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion) -Options @{ NoVendorRelease = $true; Index = $limited }
    $failure = Join-Path $fixture.MachineDirectory 'updates\release-sample\last-failure.json'
    $launch = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses; PLURI_BOT_TEST_WAIT_PATH = $failure }
    Assert-PluriBotTrue ($launch.ExitCode -eq 0 -and (Test-Path -LiteralPath $failure)) "The session did not end with a recorded failure: $($launch.StandardOutput) $($launch.StandardError)"
    Assert-PluriBotTrue $launch.StandardOutput.Contains("The check for a newer release ended without an update: release v$($script:LaterVersion)-2 was found, but its engine could not be checked") "The session did not say why the copy was not updated: $($launch.StandardOutput)"
}

Invoke-PluriBotCase 'mission update a refusal that comes after its session is told once by the next launch, whatever other copies find' {
    $copy = New-PluriBotSampleBytes
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-late' -Bytes $copy
    $responses = Join-Path $fixture.Root 'responses'
    $missing = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 404; body = 'latest.json' } }
    $savedSelf = $script:PluriBotSelfPath
    $savedRecord = $script:PluriBotFailureRecordPath
    $fetch = {
        # A session's check whose console has gone, as after a session that ended before its check did. Returns the state of its channel.
        $channel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease 'none'
        $env:PLURI_BOT_BACKGROUND_PACKAGE = Get-PluriBotPackageKey (Get-PluriBotBootstrapIdentity -Bytes $copy)
        try {
            $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotBackgroundFetch -LaunchId $channel.LaunchId -CompletionToken $channel.CompletionToken }
            (Read-PluriBotChannelStatus $channel)['state']
        }
        finally { $channel.Lease.Dispose() }
    }
    try {
        Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
            $script:PluriBotSelfPath = $fixture.Updater
            Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion) -Options @{ NoVendorRelease = $true; Index = $missing }
            Assert-PluriBotEqual (& $fetch) 'failed' 'The check did not refuse the release.'
            # The check of another copy finds nothing to refuse, which clears the failure record that the copies share.
            Write-PluriBotSampleRelease -Folder $responses -Package $copy
            Assert-PluriBotEqual (& $fetch) 'no-update' 'The check of another copy did not pass.'
        }
    }
    finally {
        $script:PluriBotSelfPath = $savedSelf
        $script:PluriBotFailureRecordPath = $savedRecord
    }
    $told = "An earlier check for a newer release ended without an update: The release's engine version $($script:LaterVersion) has no engine release at its vendor astenlund/Pluri-Bot."
    foreach ($expected in @($true, $false)) {
        $launch = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses }
        Assert-PluriBotTrue ($launch.ExitCode -eq 0 -and $launch.StandardOutput.Contains($told) -eq $expected) "The launch told the earlier refusal wrongly, expected ${expected}: $($launch.StandardOutput) $($launch.StandardError)"
    }
}

Invoke-PluriBotCase 'mission update a DLSS session tells of a release whose engine its vendor did not publish, and of no other failure' {
    $responses = Join-Path $script:ScratchRoot 'dlss-told-responses'
    $missing = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 404; body = 'latest.json' } }
    $rows = @(
        [pscustomobject]@{ Options = @{ NoVendorRelease = $true; Index = $missing }; Told = "The check for a newer release ended without an update: The release's engine version $($script:LaterVersion) has no engine release at its vendor astenlund/Pluri-Bot." }
        [pscustomobject]@{ Options = @{ Draft = $true }; Told = '' }
    )
    $savedSelf = $script:PluriBotSelfPath
    Invoke-PluriBotPackageInteraction -Name 'dlss-told' -Bytes $script:CandidateBytes -Action {
        param($path, $game)

        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $script:PluriBotSelfPath = $path
        try {
            foreach ($row in $rows) {
                $options = $row.Options
                Write-PluriBotRecordedRelease -Folder $responses -Package (New-PluriBotDlssReleaseBytes) @options
                $script:PluriBotChannel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease 'none'
                $channel = $script:PluriBotChannel
                $script:PluriBotWorker = $null
                $script:PluriBotAgentExitProven = $true
                $script:PluriBotAgentStarted = $false
                $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'claude' }
                $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotBackgroundFetch -LaunchId $channel.LaunchId -CompletionToken $channel.CompletionToken }
                Assert-PluriBotEqual (Read-PluriBotChannelStatus $channel)['state'] 'failed' 'The check did not refuse the release.'
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
                Complete-PluriBotAgentNotification
                Assert-PluriBotEqual ($script:PluriBotConsole.Output -join '|') $row.Told 'The session told of another failure than expected.'
            }
        }
        finally {
            $script:PluriBotSelfPath = $savedSelf
            $script:PluriBotChannel = $null
        }
    }
}

function Write-PluriBotEngineV5Release {
    # Leaves a DLSS release in this store as engine v5 does, which records it and does not ask the vendor of its engine: as the download,
    # beside the candidate as the shared copy, or as the shared copy itself. Returns the bytes of the shared copy.
    param([Parameter(Mandatory=$true)][ValidateSet('download', 'shared copy')][string]$Place, [Parameter(Mandatory=$true)][byte[]]$Release)

    $identity = Get-PluriBotBootstrapIdentity -Bytes $Release
    $pair = Get-PluriBotPairKey $identity
    $shared = if ($Place -ceq 'shared copy') { $Release } else { $script:CandidateBytes }
    [IO.File]::WriteAllBytes((Get-PluriBotStorePath 'DLSS5-Bot.cmd'), $shared)
    Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ (Get-PluriBotPairKey $script:CandidateIdentity) = $script:CandidateIdentity.Sha256; $pair = $identity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    if ($Place -ceq 'download') {
        New-Item -ItemType Directory -Force (Get-PluriBotStorePath 'updates') | Out-Null
        [IO.File]::WriteAllBytes((Get-PluriBotStorePath $script:PluriBotStagedPath), $Release)
        $record = [ordered]@{ schema_version = 2; state = 'staged'; release = $pair; tag = 'v' + $pair; sha256 = $identity.Sha256; repository = 'astenlund/DLSS5-Bot'; file_name = 'DLSS5-Bot.cmd'; fetched_at = Get-PluriBotUtcStamp }
        [IO.File]::WriteAllText((Get-PluriBotStorePath $script:PluriBotStageRecordPath), ($record | ConvertTo-Json -Compress) + $script:PackageNewline)
    }

    return ,$shared
}

function Invoke-PluriBotToldStartup {
    # The startup of a DLSS copy, with what it writes to the console.
    param([Parameter(Mandatory=$true)][string]$Path)

    $priorOut = [Console]::Out
    $output = [IO.StringWriter]::new()
    try {
        [Console]::SetOut($output)
        $startup = Invoke-PluriBotStartupReconciliation -Path $Path -Executing (Read-PluriBotInstalledBootstrap -Path $Path -GamePath)
    }
    finally { [Console]::SetOut($priorOut) }

    return [pscustomobject]@{ Reexecute = $startup.Reexecute; Text = $output.ToString() }
}

function Assert-PluriBotLeftOut {
    # The launch left the copy and the shared copy as they were.
    param([Parameter(Mandatory=$true)]$Launch, [Parameter(Mandatory=$true)][string]$Path, [Parameter(Mandatory=$true)][byte[]]$Shared, [Parameter(Mandatory=$true)][string]$Place)

    Assert-PluriBotTrue (-not $Launch.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($Path), [byte[]]$script:CandidateBytes)) "The launch took the engine from the ${Place}: $($Launch.Text)"
    Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes((Get-PluriBotStorePath 'DLSS5-Bot.cmd')), $Shared)) "The launch changed the shared copy beside the ${Place}."
}

Invoke-PluriBotCase 'mission update a DLSS launch leaves out a download and a shared copy on another vendor''s engine' {
    $foreign = New-PluriBotDlssReleaseBytes -Vendor $script:ForkVendor
    foreach ($place in @('download', 'shared copy')) {
        Invoke-PluriBotPackageInteraction -Name ('dlss-foreign-' + $place.Replace(' ', '-')) -Bytes $script:CandidateBytes -Action {
            param($path, $game)

            $shared = Write-PluriBotEngineV5Release -Place $place -Release $foreign
            $launch = Invoke-PluriBotToldStartup $path
            Assert-PluriBotLeftOut -Launch $launch -Path $path -Shared $shared -Place $place
            Assert-PluriBotTrue $launch.Text.Contains('comes from ' + $script:ForkVendor) "The launch did not say why it left out the ${place}: $($launch.Text)"
            if ($place -ceq 'shared copy') { Assert-PluriBotTrue $launch.Text.Contains("Move $(Get-PluriBotStorePath 'DLSS5-Bot.cmd') to ") "The launch did not say how to replace the shared copy: $($launch.Text)" }
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch takes a release that engine v5 left only after a check at the vendor' {
    $release = New-PluriBotDlssReleaseBytes
    $missing = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:LaterVersion) = @{ status = 404; body = 'latest.json' } }
    $current = [pscustomobject]@{ Engine = $script:CandidateVersion; MissionVersion = [int]$script:CandidateIdentity.MissionVersion; Release = (Get-PluriBotPairKey $script:CandidateIdentity); PublishedSha256 = $script:CandidateIdentity.PublishedSha256; Unedited = $true }
    foreach ($place in @('download', 'shared copy')) {
        $responses = Join-Path $script:ScratchRoot ('dlss-unproven-responses-' + $place.Replace(' ', '-'))
        Invoke-PluriBotPackageInteraction -Name ('dlss-unproven-' + $place.Replace(' ', '-')) -Bytes $script:CandidateBytes -Action {
            param($path, $game)

            $shared = Write-PluriBotEngineV5Release -Place $place -Release $release
            $fetch = { Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate) -Current $current }
            $launch = Invoke-PluriBotToldStartup $path
            Assert-PluriBotLeftOut -Launch $launch -Path $path -Shared $shared -Place $place
            Assert-PluriBotTrue $launch.Text.Contains("has not found its engine version $($script:LaterVersion) published at the vendor astenlund/Pluri-Bot") "The launch did not say why it left out the ${place}: $($launch.Text)"
            Write-PluriBotRecordedRelease -Folder $responses -Package $release -NoVendorRelease -Index $missing
            $refusal = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Get-PluriBotTestRefusal $fetch }
            Assert-PluriBotTrue $refusal.Contains('has no engine release at its vendor') "The session did not check the engine in the ${place}: $refusal"
            Assert-PluriBotLeftOut -Launch (Invoke-PluriBotToldStartup $path) -Path $path -Shared $shared -Place $place
            Write-PluriBotRecordedRelease -Folder $responses -Package $release
            $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action $fetch
            Assert-PluriBotEqual $result.State 'no-update' "The check of a release that is here already ended otherwise: $($result | ConvertTo-Json -Compress)"
            $launch = Invoke-PluriBotToldStartup $path
            Assert-PluriBotTrue ($launch.Reexecute -and (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))).Version -eq $script:LaterVersion) "The launch did not take the published engine from the ${place}: $($launch.Text)"
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch takes the shared copy when a newer download is on an engine that was not found published' {
    $published = New-PluriBotDlssReleaseBytes
    $newest = New-PluriBotDlssReleaseBytes -EngineVersion ($script:LaterVersion + 1)
    Invoke-PluriBotPackageInteraction -Name 'dlss-masked' -Bytes $script:CandidateBytes -Action {
        param($path, $game)

        $null = Write-PluriBotEngineV5Release -Place 'download' -Release $newest
        [IO.File]::WriteAllBytes((Get-PluriBotStorePath 'DLSS5-Bot.cmd'), $published)
        $release = Get-PluriBotBootstrapIdentity -Bytes $published
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ (Get-PluriBotPairKey $release) = $release.Sha256 } -Published $release
        $launch = Invoke-PluriBotToldStartup $path
        Assert-PluriBotTrue $launch.Text.Contains("has not found its engine version $($script:LaterVersion + 1) published") "The launch did not say why it left out the download: $($launch.Text)"
        Assert-PluriBotTrue ($launch.Reexecute -and (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))).Version -eq $script:LaterVersion) "The launch did not take the release from the shared copy: $($launch.Text)"
        Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes((Get-PluriBotStorePath 'DLSS5-Bot.cmd')), [byte[]]$published)) 'The launch changed the shared copy.'
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch shares no release whose engine was not found published, whatever copy holds it' {
    $older = New-PluriBotDlssReleaseBytes -EngineVersion ($script:CandidateVersion - 1) -MissionSteps 0
    $olderIdentity = Get-PluriBotBootstrapIdentity -Bytes $older
    $copy = New-PluriBotDlssReleaseBytes -EngineVersion $script:CandidateVersion
    $copyIdentity = Get-PluriBotBootstrapIdentity -Bytes $copy
    $newer = New-PluriBotDlssReleaseBytes -EngineVersion $script:CandidateVersion -MissionSteps 2
    $rows = @(
        [pscustomobject]@{ Name = 'own-release'; Shared = $older; Download = $null; Result = $copy; Questions = 1 }
        [pscustomobject]@{ Name = 'no-shared-copy'; Shared = $null; Download = $null; Result = $copy; Questions = 0 }
        [pscustomobject]@{ Name = 'download-on-the-same-engine'; Shared = $older; Download = $newer; Result = $newer; Questions = 0 }
    )
    foreach ($row in $rows) {
        Invoke-PluriBotPackageInteraction -Name ('dlss-share-' + $row.Name) -Bytes $copy -Action {
            param($path, $game)

            # Engine v5 recorded the releases, and it does not ask the vendor of their engines.
            $null = Write-PluriBotEngineV5Release -Place 'download' -Release $(if ($null -ne $row.Download) { $row.Download } else { $copy })
            $sharedPath = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
            if ($null -eq $row.Shared) { [IO.File]::Delete($sharedPath) } else { [IO.File]::WriteAllBytes($sharedPath, $row.Shared) }
            if ($null -eq $row.Download) { foreach ($file in @($script:PluriBotStagedPath, $script:PluriBotStageRecordPath)) { [IO.File]::Delete((Get-PluriBotStorePath $file)) } }
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ (Get-PluriBotPairKey $copyIdentity) = $copyIdentity.Sha256; (Get-PluriBotPairKey $olderIdentity) = $olderIdentity.Sha256 }
            $script:ShareQuestions = 0
            function Request-PluriBotLocalPromotion { $script:ShareQuestions++; return $true }
            $start = { Invoke-PluriBotCapturedConsole { Invoke-PluriBotStartupReconciliation -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) -CanAsk } }

            $run = & $start
            $kept = if ($null -eq $row.Shared) { -not [IO.File]::Exists($sharedPath) } else { Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($sharedPath)) -Right $row.Shared }
            Assert-PluriBotTrue $kept "The launch shared a release whose engine was not checked, for $($row.Name): $($run.Out)"
            Assert-PluriBotTrue ($script:ShareQuestions -eq 0 -and $run.Out.Contains("has not found its engine version $($script:CandidateVersion) published")) "The launch did not say why it shared nothing, or asked first, for $($row.Name): $($run.Out)"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $copy) "The launch changed the copy, for $($row.Name): $($run.Out)"

            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published $copyIdentity
            $run = & $start
            Assert-PluriBotTrue ([IO.File]::Exists($sharedPath) -and (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($sharedPath))).PublishedSha256 -ceq (Get-PluriBotBootstrapIdentity -Bytes $row.Result).PublishedSha256) "The launch did not share the checked release, for $($row.Name): $($run.Out)"
            Assert-PluriBotEqual $script:ShareQuestions $row.Questions "The launch asked another number of questions, for $($row.Name)."
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch leaves out a release that engine v5 left and whose engine refuses its mission' {
    $broken = New-PluriBotBrokenMissionBytes (New-PluriBotDlssReleaseBytes)
    foreach ($place in @('download', 'shared copy')) {
        Invoke-PluriBotPackageInteraction -Name ('dlss-broken-' + $place.Replace(' ', '-')) -Bytes $script:CandidateBytes -Action {
            param($path, $game)

            $shared = Write-PluriBotEngineV5Release -Place $place -Release $broken
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published (Get-PluriBotBootstrapIdentity -Bytes $broken)
            $launch = Invoke-PluriBotToldStartup $path
            Assert-PluriBotLeftOut -Launch $launch -Path $path -Shared $shared -Place $place
            Assert-PluriBotTrue ($launch.Text.Contains("version $($script:LaterVersion)'s engine did not accept the release's mission: ") -and $launch.Text.Contains('MISSION.md must start with @@template.')) "The launch did not say why it left out the ${place}: $($launch.Text)"
        }
    }
}

Invoke-PluriBotCase 'mission update no DLSS launch puts a release whose engine refuses its mission into the shared copy' {
    $template = $script:PackageUtf8.GetString($script:CandidateIdentity.MissionFiles['MISSION.md'])
    $edited = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'MISSION.md' = $script:PackageUtf8.GetBytes($template + 'An own line.' + $script:PackageNewline) })
    foreach ($engine in @($script:CandidateVersion, $script:LaterVersion)) {
        $broken = New-PluriBotBrokenMissionBytes (New-PluriBotDlssReleaseBytes -EngineVersion $engine)
        foreach ($launched in @('shared', 'edited')) {
            Invoke-PluriBotPackageInteraction -Name "dlss-broken-$launched-$engine" -Bytes $edited -Action {
                param($path, $game)

                $shared = Write-PluriBotEngineV5Release -Place 'download' -Release $broken
                $sharedPath = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
                Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published (Get-PluriBotBootstrapIdentity -Bytes $broken)
                $launch = Invoke-PluriBotToldStartup $(if ($launched -ceq 'shared') { $sharedPath } else { $path })
                Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($sharedPath), [byte[]]$shared)) "The launch of the $launched copy put the release on engine $engine into the shared copy: $($launch.Text)"
                Assert-PluriBotTrue (-not $launch.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path), [byte[]]$edited)) "The launch of the $launched copy changed the edited copy: $($launch.Text)"
                Assert-PluriBotTrue ($launch.Text.Contains('was not installed: ') -and $launch.Text.Contains('MISSION.md must start with @@template.')) "The launch of the $launched copy did not say why it left out the release on engine ${engine}: $($launch.Text)"
            }
        }
    }
}

Invoke-PluriBotCase 'mission update an edited DLSS copy leaves out a shared copy whose engine refuses its mission' {
    $edited = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = $script:PackageUtf8.GetBytes('An edited boundary.' + $script:PackageNewline) })
    $broken = New-PluriBotBrokenMissionBytes (New-PluriBotDlssReleaseBytes)
    Invoke-PluriBotPackageInteraction -Name 'dlss-broken-shared-edited' -Bytes $edited -Action {
        param($path, $game)

        $null = Write-PluriBotEngineV5Release -Place 'shared copy' -Release $broken
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published (Get-PluriBotBootstrapIdentity -Bytes $broken)
        $launch = Invoke-PluriBotToldStartup $path
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $edited) "The launch took the engine of a release whose mission can never be taken: $($launch.Text)"
        Assert-PluriBotTrue $launch.Text.Contains('MISSION.md must start with @@template.') "The launch did not say why it left out the shared copy: $($launch.Text)"
    }
}

Invoke-PluriBotCase 'mission update a first DLSS run on another vendor''s engine also keeps engine v5 from the mission' {
    foreach ($vendor in @('', $script:ForkVendor)) {
        $first = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssReleaseBytes -Vendor $vendor -EngineVersion $script:CandidateVersion)
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot ('dlss-first-run-' + $vendor.Length)) -Action {
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath)
            Write-PluriBotSampleEngineTrust $first
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotEqual (Get-PluriBotMissionVendor $trust 'dlss5') $first.EngineVendor 'The first run did not lock the mission to its vendor.'
            # Engine v5 reads only the mission's history, and it refuses an engine older than the highest version there.
            Assert-PluriBotEqual (Test-PluriBotMissionEngineAdmissible -Trust $trust -MissionId 'dlss5' -Version ($script:CandidateVersion - 1)) ($vendor.Length -eq 0) "After a first run on an engine from $($first.EngineVendor), the history says the wrong thing about an older engine."
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS mission that ran on engine v5 without a found release keeps its vendor' {
    # Engine v5 records only its engine for a DLSS copy whose release it could not check. For any other mission it also records the history.
    $fork = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssReleaseBytes -Vendor $script:ForkVendor -EngineVersion $script:CandidateVersion)
    $ran = (New-PluriBotTrustFixture -Engine @{ 5 = ('a' * 64) } -History @{}).Trust
    Assert-PluriBotEqual (Get-PluriBotMissionVendor $ran 'dlss5') 'astenlund/Pluri-Bot' 'The run on engine v5 did not lock the mission to its vendor.'
    Assert-PluriBotTrue (Get-PluriBotVendorRefusal $fork $ran).Contains('only on engines from astenlund/Pluri-Bot') 'A package on another vendor''s engine was not refused after the run on engine v5.'
    Assert-PluriBotEqual (Get-PluriBotMissionVendor $ran 'sample') $null 'The DLSS run on engine v5 locked another mission.'
    $other = (New-PluriBotTrustFixture -Engine @{ 5 = ('a' * 64) } -History @{ sample = @(5) }).Trust
    Assert-PluriBotEqual (Get-PluriBotMissionVendor $other 'dlss5') $null 'Another mission''s run on engine v5 locked the DLSS mission.'
    # A run on an adopted local engine without a found release leaves only the record of the adoption, so that record counts as a run.
    $adopted = { param([int]$Version) (New-PluriBotTrustFixture -Local @{ ('b' * 64) = $Version } -History @{}).Trust }
    Assert-PluriBotEqual (Get-PluriBotMissionVendor (& $adopted 5) 'dlss5') 'astenlund/Pluri-Bot' 'A local engine adopted on engine v5 did not lock the mission to its vendor.'
    Assert-PluriBotEqual (Get-PluriBotMissionVendor (& $adopted 6) 'dlss5') $null 'A local engine of unknown vendor locked the mission.'
}

Invoke-PluriBotCase 'mission update an edited copy does not take the release that it was made from as an update' {
    $release = New-PluriBotSampleBytes
    $edited = New-PluriBotPackageVariant -Bytes $release -Files ([ordered]@{ 'INSTRUCTIONS.extra.md' = $script:PackageUtf8.GetBytes('An addition.' + $script:PackageNewline) }) -State (New-PluriBotStateLines -Armed $true -MissionEdited $true)
    $identity = Get-PluriBotBootstrapIdentity -Bytes $edited
    $current = [pscustomobject]@{ Engine = $identity.Version; MissionVersion = [int]$identity.MissionVersion; Release = 'none'; PublishedSha256 = $identity.PublishedSha256; Unedited = $false }
    foreach ($latest in @(1, 2)) {
        $responses = Join-Path $script:ScratchRoot "sample-equal-responses-$latest"
        Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion $latest)
        Invoke-PluriBotPackageInteraction -Name "sample-equal-$latest" -Bytes $edited -Action {
            param($path, $game)

            Write-PluriBotSampleEngineTrust $identity
            $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate -Scope (Get-PluriBotUpdateScope $identity)) -Current $current }
            Assert-PluriBotEqual $result.State $(if ($latest -eq 1) { 'no-update' } else { 'staged' }) "The session judged release $latest wrongly: $($result | ConvertTo-Json -Compress)"
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $null = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
            Assert-PluriBotEqual (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $edited) ($latest -eq 1) "The launch after release $latest did the wrong thing to the copy: $(Get-PluriBotConsoleText)"
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch leaves a copy alone that absorbed another mission while its question was open' {
    $edited = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = $script:PackageUtf8.GetBytes('An edited boundary.' + $script:PackageNewline) })
    $absorbed = New-PluriBotSampleBytes -Fields @{ package_file = 'DLSS5-Bot.cmd' }
    $official = New-PluriBotDlssReleaseBytes
    foreach ($place in @('download', 'shared copy')) {
        $script:AbsorbQuestions = 0
        Invoke-PluriBotPackageInteraction -Name ('dlss-absorb-meanwhile-' + $place.Replace(' ', '-')) -Bytes $edited -Action {
            param($path, $game)

            # While the question is open, another window puts another mission into this copy, and another copy finds a newer DLSS release.
            function Request-PluriBotLocalPromotion {
                $script:AbsorbQuestions++
                [IO.File]::WriteAllBytes($path, $absorbed)
                $null = Write-PluriBotEngineV5Release -Place $place -Release $official
                if ($place -ceq 'download') { [IO.File]::Delete((Get-PluriBotStorePath 'DLSS5-Bot.cmd')) }
                Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published (Get-PluriBotBootstrapIdentity -Bytes $official)

                return $true
            }
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath)
            $executing = Read-PluriBotInstalledBootstrap -Path $path -GamePath
            $run = Invoke-PluriBotCapturedConsole { try { $null = Invoke-PluriBotStartupReconciliation -Path $path -Executing $executing -CanAsk; '' } catch { $_.Exception.Message } }
            $message = [string]$run.Result
            Assert-PluriBotEqual $script:AbsorbQuestions 1 "The launch did not ask once whether to trust the package's engine, with the ${place}: $message $($run.Out)"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $absorbed) "The launch replaced the absorbed mission with the ${place}: $message $($run.Out)"
            Assert-PluriBotTrue $message.Contains('now holds the mission sample') "The launch did not say that the mission changed, with the ${place}: $message $($run.Out)"
        }
    }
}

Invoke-PluriBotCase 'mission update a mission that never ran here takes no release on another vendor''s engine than its package has' {
    $copy = New-PluriBotSampleBytes
    $fork = New-PluriBotSampleBytes -Vendor $script:ForkVendor
    $responses = Join-Path $script:ScratchRoot 'sample-unlocked-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion -Vendor $script:ForkVendor)
    Invoke-PluriBotPackageInteraction -Name 'sample-unlocked' -Bytes $copy -Action {
        param($path, $game)

        $reason = 'but this copy runs on an engine from astenlund/Pluri-Bot'
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotTrue ($result.State -ceq 'failed' -and ([string]$result.Reason).Contains($reason)) "The release on another vendor's engine was not refused for its vendor: $($result | ConvertTo-Json -Compress)"
        # A copy on the other vendor's engine may download it, and the first launch of this one must not take that download.
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $fork }
        Assert-PluriBotEqual $result.State 'staged' "The copy on the other vendor's engine did not download the release: $($result | ConvertTo-Json -Compress)"
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue (-not $update.Reexecute -and $text.Contains($reason) -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $copy)) "The launch did not leave the copy and say why: $text"
        Assert-PluriBotTrue ($null -eq (Get-PluriBotMissionVendor (Read-PluriBotTrustState).Trust 'sample')) 'A download tied the mission to an engine vendor before its first run.'
    }
}

Invoke-PluriBotCase 'mission update a DLSS launch without Git or the shared store ties no other mission that replaces its package meanwhile' {
    $sameEngine = New-PluriBotSampleBytes -Fields @{ package_file = 'DLSS5-Bot.cmd' }
    # A launch hands its task to a package on a newer engine that this machine trusts, so the other mission must be found before that.
    $newerEngine = New-PluriBotSampleBytes -Fields @{ package_file = 'DLSS5-Bot.cmd' } -EngineVersion $script:LaterVersion
    foreach ($way in @('diagnosis', 'unavailable', 'newer-engine', 'newer-engine-unavailable')) {
        $newer = $way.StartsWith('newer-engine', [StringComparison]::Ordinal)
        $absorbed = if ($newer) { $newerEngine } else { $sameEngine }
        Invoke-PluriBotPackageInteraction -Name ('dlss-fallback-' + $way) -Bytes $script:CandidateBytes -Action {
            param($path, $game)

            $executing = Read-PluriBotInstalledBootstrap -Path $path -GamePath
            if ($newer) { Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Engine @{ $script:LaterVersion = (Get-PluriBotBootstrapIdentity -Bytes $newerEngine).EngineSha256 } -History @{ sample = @($script:LaterVersion) } }
            Write-PluriBotSampleEngineTrust $executing
            [IO.File]::WriteAllBytes($path, $absorbed)
            # A file where the folder of the downloads belongs makes the shared store unavailable.
            if ($way.EndsWith('unavailable', [StringComparison]::Ordinal)) { [IO.File]::WriteAllText((Get-PluriBotStorePath 'updates'), 'Not a folder.') }
            $message = Get-PluriBotTestRefusal {
                if ($way -ceq 'diagnosis') { Invoke-PluriBotDiagnosisStartup -Path $path -Executing $executing -Diagnosis ([pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' }) -Reexecuted $false }
                else { Invoke-PluriBotStartupReconciliation -Path $path -Executing $executing }
            }
            Assert-PluriBotTrue $message.Contains('now holds the mission sample') "The launch went on with another mission ($way): $message"
            # A mission that ran on the newer engine before is tied already.
            Assert-PluriBotTrue ($newer -or $null -eq (Get-PluriBotMissionVendor (Read-PluriBotTrustState).Trust 'sample')) "The launch tied the other mission to its engine vendor ($way)."
        }
    }
}

Invoke-PluriBotCase 'mission update a file that another program writes during its replacement is never lost' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-written-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    # The package is written before the last time that its bytes are read, or, as 'late', after that.
    foreach ($target in @('package', 'late', 'backup')) {
        Invoke-PluriBotPackageInteraction -Name ('sample-written-' + $target) -Bytes $copy -Action {
            param($path, $game)

            Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
            $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
            Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
            $earlier = $script:PackageUtf8.GetBytes('An earlier backup.')
            [IO.File]::WriteAllBytes($path + '.bkp', $earlier)
            $victim = if ($target -ceq 'backup') { $path + '.bkp' } else { $path }
            $create = ${function:Write-PluriBotGuardedNewFile}
            $inspect = ${function:Get-PluriBotPathSnapshot}
            $script:LateWrites = 0
            # The replacement looks for a free rollback path after it has read the file for the last time.
            function Get-PluriBotPathSnapshot {
                param([string]$Path, [switch]$Directory, [switch]$AllowMissing, [switch]$GamePath)

                if ($target -ceq 'late' -and $script:LateWrites -eq 0 -and $AllowMissing -and [IO.Path]::GetFileName($Path).StartsWith('.Sample-Bot.cmd.rollback-', [StringComparison]::Ordinal)) {
                    $script:LateWrites++
                    [IO.File]::WriteAllText($victim, 'Written by another program.')
                }

                return & $inspect @PSBoundParameters
            }
            # The other program writes in place, so the file keeps its identity, after every check that precedes the replacement.
            function Write-PluriBotGuardedNewFile {
                param([string]$Path, [byte[]]$Bytes, [switch]$GamePath)

                $new = & $create -Path $Path -Bytes $Bytes -GamePath:$GamePath
                $file = [IO.Path]::GetFileName($Path)
                $due = if ($target -cne 'backup') { $target -ceq 'package' -and $file.StartsWith('.Sample-Bot.cmd.candidate-') } else { $file.StartsWith('.Sample-Bot.cmd.bkp.candidate-') -and (Test-PluriBotByteEquality -Left $Bytes -Right $earlier) }
                if ($due) { [IO.File]::WriteAllText($victim, 'Written by another program.') }

                return $new
            }
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $run = Invoke-PluriBotCapturedConsole {
                # An update that Windows refuses at the package is what puts the earlier backup back.
                $hold = if ($target -ceq 'backup') { [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read) } else { $null }
                try { $null = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
                finally { if ($null -ne $hold) { $hold.Dispose() } }
            }
            $text = (Get-PluriBotConsoleText) + $run.Err
            Assert-PluriBotEqual ([IO.File]::ReadAllText($victim)) 'Written by another program.' "The replacement lost what another program wrote to the ${target}: $text"
            Assert-PluriBotTrue $text.Contains('changed after it was read') "The refusal does not name its cause for the ${target}: $text"
            $kept = @(Get-ChildItem -LiteralPath $game -Force -Filter '*.rollback-*')
            Assert-PluriBotTrue ($kept.Count -eq 1 -and [IO.File]::ReadAllText($kept[0].FullName) -ceq 'An earlier backup.' -and $text.Contains($kept[0].FullName)) "The earlier backup was not kept and named for the ${target}: $text"
        }
    }
}

Invoke-PluriBotCase 'mission update an earlier backup that another program writes while an update replaces it is kept' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2
    $responses = Join-Path $script:ScratchRoot 'sample-backup-written-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $next
    Invoke-PluriBotPackageInteraction -Name 'sample-backup-written' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        [IO.File]::WriteAllText($path + '.bkp', 'An earlier backup.')
        $inspect = ${function:Get-PluriBotPathSnapshot}
        $script:LateWrites = 0
        function Get-PluriBotPathSnapshot {
            param([string]$Path, [switch]$Directory, [switch]$AllowMissing, [switch]$GamePath)

            if ($script:LateWrites -eq 0 -and $AllowMissing -and [IO.Path]::GetFileName($Path).StartsWith('.Sample-Bot.cmd.bkp.rollback-', [StringComparison]::Ordinal)) {
                $script:LateWrites++
                [IO.File]::WriteAllText($game + '\Sample-Bot.cmd.bkp', 'Written by another program.')
            }

            return & $inspect @PSBoundParameters
        }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $run = Invoke-PluriBotCapturedConsole { $null = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
        $text = (Get-PluriBotConsoleText) + $run.Err
        Assert-PluriBotEqual $script:LateWrites 1 "The update replaced no backup: $text"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.bkp')) -Right $copy) "The update did not keep the replaced package as its backup: $text"
        $kept = @(Get-ChildItem -LiteralPath $game -Force -Filter '*.rollback-*')
        Assert-PluriBotTrue ($kept.Count -eq 1 -and [IO.File]::ReadAllText($kept[0].FullName) -ceq 'Written by another program.' -and $text.Contains($kept[0].FullName)) "What another program wrote to the earlier backup was not kept and named: $text"
    }
}

Invoke-PluriBotCase 'mission update an answer about one mission''s engine ties no other mission that replaces its package meanwhile' {
    $other = New-PluriBotSampleBytes -Fields @{ mission_id = 'other'; release_repository = 'example/Other-Bot' }
    Invoke-PluriBotPackageInteraction -Name 'sample-answer' -Bytes (New-PluriBotSampleBytes) -Action {
        param($path, $game)

        $script:AnswerQuestions = 0
        function Read-PluriBotConfirmation { $script:AnswerQuestions++; [IO.File]::WriteAllBytes((Join-Path $game 'Sample-Bot.cmd'), $other); return $true }
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath)
        $message = Get-PluriBotTestRefusal { Invoke-PluriBotPlainStartup -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
        Assert-PluriBotEqual $script:AnswerQuestions 1 'The launch did not ask once whether to trust the engine.'
        Assert-PluriBotTrue $message.Contains('now holds the mission other') "The launch went on with another mission: $message"
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ($trust.MissionVendors.Count -eq 0 -and $trust.EngineEntries.Count -eq 0) 'The answer tied a mission or recorded an engine.'
    }
}

Invoke-PluriBotCase 'mission update a copy on a local engine is asked before it takes a release, and keeps its edited mission' {
    $release = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $nextIdentity = Get-PluriBotBootstrapIdentity -Bytes $next
    $responses = Join-Path $script:ScratchRoot 'sample-local-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $next
    $template = $script:PackageUtf8.GetString((Get-PluriBotBootstrapIdentity -Bytes $release).MissionFiles['MISSION.md'])
    $edited = New-PluriBotPackageVariant -Bytes $release -Files ([ordered]@{ 'MISSION.md' = $script:PackageUtf8.GetBytes($template.Replace('Greet.', 'Greet warmly.')) })
    $localBytes = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes $edited) -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease 'none')
    $localIdentity = Get-PluriBotBootstrapIdentity -Bytes $localBytes
    Invoke-PluriBotPackageInteraction -Name 'sample-local' -Bytes $localBytes -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $release)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $release }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        $launch = {
            param([object[]]$Keys, [hashtable]$Options = @{ CanAsk = $true })

            $script:PluriBotConsole = New-PluriBotSubstitutedConsole $Keys
            $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) @Options

            return [pscustomobject]@{ Reexecute = $update.Reexecute; Text = $script:PluriBotConsole.Output -join "`n"; Copy = (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))) }
        }
        # A local engine that was never adopted here is left to its admission.
        $run = & $launch @() @{}
        Assert-PluriBotTrue (-not $run.Reexecute -and $run.Text.Length -eq 0) "A local engine that this computer never adopted was offered a release: $($run.Text)"
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Local @{ $localIdentity.EngineSha256 = $script:CandidateVersion }
        $run = & $launch @() @{}
        Assert-PluriBotTrue (-not $run.Reexecute -and $run.Copy.Sha256 -ceq $localIdentity.Sha256 -and $run.Text.Contains('until an interactive launch offers Take or Keep')) "A launch that cannot ask did not leave the copy as it was and say so: $($run.Text)"
        $run = & $launch @('Enter')
        Assert-PluriBotTrue (-not $run.Reexecute -and $run.Copy.EngineSha256 -ceq $localIdentity.EngineSha256 -and $run.Copy.State.KeptRelease -ceq (Get-PluriBotPairKey $nextIdentity)) "Keep was not recorded: $($run.Text)"
        $run = & $launch @()
        Assert-PluriBotTrue (-not $run.Reexecute -and $run.Text.Length -eq 0) "A kept release was offered again: $($run.Text)"
        # The user copies a file over the package just after the engine backup is written, so the earlier engine backup must stay too.
        [IO.File]::WriteAllBytes($path, $localBytes)
        [IO.File]::WriteAllText($path + '.engine.bkp', 'An earlier engine backup.')
        $copiedOver = $release
        $changed = Invoke-PluriBotCapturedConsole {
            $save = ${function:Save-PluriBotBackup}
            function Save-PluriBotBackup {
                param([string]$Path, [byte[]]$Bytes)

                $saved = & $save -Path $Path -Bytes $Bytes
                if ($Path.EndsWith('.engine.bkp', [StringComparison]::Ordinal)) { [IO.File]::WriteAllBytes((Join-Path $game 'Sample-Bot.cmd'), $copiedOver) }

                return $saved
            }
            & $launch @('y', 'Enter')
        }
        $earlier = @(Get-ChildItem -LiteralPath $game -Force -File | Where-Object { [IO.File]::ReadAllText($_.FullName) -ceq 'An earlier engine backup.' })
        Assert-PluriBotTrue ((Get-PluriBotConsoleText).Contains('The update was not applied: Bootstrap bytes changed after capture: ') -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $release)) "Take did not refuse the changed package: $(Get-PluriBotConsoleText)"
        Assert-PluriBotTrue ($earlier.Count -eq 1 -and $changed.Err.Contains($earlier[0].FullName) -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.engine.bkp')) -Right $localBytes)) "The refused Take did not keep both engine backups and name the earlier one: $($changed.Err)"
        [IO.File]::Delete($earlier[0].FullName)
        [IO.File]::WriteAllBytes($path, $localBytes)
        $run = & $launch @('y', 'Enter')
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $game -Force -Filter '*.rollback-*').Count 0 'Take left a copy of the earlier engine backup behind.'
        $text = $script:PackageUtf8.GetString($run.Copy.MissionFiles['MISSION.md'])
        Assert-PluriBotTrue ($run.Reexecute -and $run.Copy.EngineSha256 -ceq $nextIdentity.EngineSha256 -and $text.Contains('Greet warmly.') -and $run.Copy.State.MissionEdited -and $run.Copy.State.Update.KeptMission) "Take did not keep the edited mission on the release's engine: $($run.Text)"
        Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path + '.engine.bkp'), [byte[]]$localBytes)) 'Take did not keep the local package as its engine backup.'
    }
}

Invoke-PluriBotCase 'mission update a first DLSS run on a local engine locks the mission to the vendor of that engine' {
    # A local engine that was adopted before any other run of the mission here, so no release and no engine history names a vendor.
    $localBytes = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes $script:CandidateBytes) -State (New-PluriBotStateLines -OwnRelease 'none')
    $localIdentity = Get-PluriBotBootstrapIdentity -Bytes $localBytes
    $fork = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotDlssReleaseBytes -Vendor $script:ForkVendor -EngineVersion $script:CandidateVersion)
    Invoke-PluriBotPackageInteraction -Name 'dlss-local-first' -Bytes $localBytes -Action {
        param($path, $game)

        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Local @{ $localIdentity.EngineSha256 = $script:CandidateVersion }
        $script:PluriBotExecutingEngineSha256 = $localIdentity.EngineSha256
        $null = Invoke-PluriBotToldStartup $path
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotEqual (Get-PluriBotMissionVendor $trust 'dlss5') 'astenlund/Pluri-Bot' 'The first run on a local engine did not lock the mission to its vendor.'
        Assert-PluriBotTrue (-not $trust.MissionEngines.ContainsKey('dlss5')) 'A copy without a verified release raised the engine history of the DLSS mission.'
        $admission = Get-PluriBotEngineAdmission -Identity $fork -Trust $trust
        Assert-PluriBotTrue ($admission.Action -ceq 'refuse' -and $admission.Reason.Contains('comes from ' + $script:ForkVendor)) "A package on another vendor's engine was not refused for its vendor: $($admission | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update a download for another package file name neither blocks nor reaches a copy' {
    $copy = New-PluriBotSampleBytes -Fields @{ package_file = 'Sample-New.cmd' }
    $next = New-PluriBotSampleBytes -MissionVersion 3 -Fields @{ package_file = 'Sample-New.cmd' }
    $earlier = Join-Path $script:ScratchRoot 'sample-earlier-name-responses'
    $responses = Join-Path $script:ScratchRoot 'sample-new-name-responses'
    Write-PluriBotSampleRelease -Folder $earlier -Package (New-PluriBotSampleBytes -MissionVersion 2)
    Write-PluriBotRecordedRelease -Folder $responses -Package $next -Api $script:SampleApi -PackageFile 'Sample-New.cmd'
    Invoke-PluriBotPackageInteraction -Name 'sample-renamed' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $earlier -Action { Invoke-PluriBotSampleFetch (New-PluriBotSampleBytes) }
        Assert-PluriBotEqual $result.State 'staged' "The copy under the earlier name did not download its release: $($result | ConvertTo-Json -Compress)"
        $console = New-PluriBotSubstitutedConsole @()
        $script:PluriBotConsole = $console
        $run = Invoke-PluriBotCapturedConsole { Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
        Assert-PluriBotTrue (-not $run.Result.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path), [byte[]]$copy)) 'The copy took a release that declares another file name.'
        Assert-PluriBotEqual ($run.Out + $run.Err + ($console.Output -join "`n")) '' 'The launch told the user to act on a download for another file name.'
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The download for another file name blocked the copy's own release: $($result | ConvertTo-Json -Compress)"
        $null = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        # This computer has no record of the copy's own release, so the copy keeps its mission and is offered the release's.
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))
        Assert-PluriBotEqual (Get-PluriBotStateField $after.State.Update 'OfferedMissionHash') (Get-PluriBotBootstrapIdentity -Bytes $next).MissionSha256 "The copy did not take its own release: $($console.Output -join ' | ')"
    }
}

Invoke-PluriBotCase 'mission update Keep is not recorded in a copy whose Git state blocks a replacement' {
    $release = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-keep-git-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2)
    $localBytes = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes $release) -State (New-PluriBotStateLines -OwnRelease 'none')
    $localIdentity = Get-PluriBotBootstrapIdentity -Bytes $localBytes
    Invoke-PluriBotPackageInteraction -Name 'sample-keep-git' -Bytes $localBytes -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $release)
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Local @{ $localIdentity.EngineSha256 = $script:CandidateVersion }
        $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $release }
        [void](Invoke-PluriBotGit -Repository $game init --initial-branch=main)
        [void](Invoke-PluriBotGit -Repository $game add Sample-Bot.cmd)
        $console = New-PluriBotSubstitutedConsole @('Enter')
        $script:PluriBotConsole = $console
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) -CanAsk
        $text = $console.Output -join "`n"
        Assert-PluriBotTrue (-not $update.Reexecute -and [Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($path), [byte[]]$localBytes)) "Keep changed a copy that Git holds a staged change of: $text"
        Assert-PluriBotTrue ($text.Contains('Keep could not be recorded: ') -and $text.Contains('Updater Git state blocks replacement')) "The launch did not say why it did not record Keep: $text"
    }
}

Invoke-PluriBotCase 'mission update a session on a local engine says that the next interactive launch offers the release' {
    $localBytes = New-PluriBotPackageVariant -Bytes (New-PluriBotLocalEngineBytes (New-PluriBotSampleBytes)) -State (New-PluriBotStateLines -OwnRelease 'none')
    $localIdentity = Get-PluriBotBootstrapIdentity -Bytes $localBytes
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-local-session' -Bytes $localBytes -NoTrust
    Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Local @{ $localIdentity.EngineSha256 = $script:CandidateVersion }
    $responses = Join-Path $fixture.Root 'responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2)
    $launch = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses; PLURI_BOT_TEST_WAIT_PATH = (Join-Path $fixture.MachineDirectory 'updates\release-sample\stage.json') }
    Assert-PluriBotTrue ($launch.ExitCode -eq 0 -and $launch.StandardOutput.Contains("Release v$($script:CandidateVersion)-2 is downloaded. The next interactive launch of Sample-Bot.cmd offers to take it or to keep the local engine.")) "The session did not say what the next launch does: $($launch.StandardOutput) $($launch.StandardError)"
}

Invoke-PluriBotCase 'mission update a DLSS launch takes a checked download beside a shared copy on another vendor''s engine' {
    $foreign = New-PluriBotDlssReleaseBytes -Vendor $script:ForkVendor
    $foreignIdentity = Get-PluriBotBootstrapIdentity -Bytes $foreign
    $corrected = New-PluriBotDlssReleaseBytes -MissionSteps 2
    $correctedIdentity = Get-PluriBotBootstrapIdentity -Bytes $corrected
    Invoke-PluriBotPackageInteraction -Name 'dlss-foreign-shared-corrected' -Bytes $script:CandidateBytes -Action {
        param($path, $game)

        $null = Write-PluriBotEngineV5Release -Place 'download' -Release $corrected
        $sharedPath = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        [IO.File]::WriteAllBytes($sharedPath, $foreign)
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ (Get-PluriBotPairKey $foreignIdentity) = $foreignIdentity.Sha256 } -Published $correctedIdentity
        $launch = Invoke-PluriBotToldStartup $path
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($path))
        Assert-PluriBotTrue ($launch.Reexecute -and $after.PublishedSha256 -ceq $correctedIdentity.Sha256) "The launch did not take the checked download: $($launch.Text)"
        Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([byte[]][IO.File]::ReadAllBytes($sharedPath), [byte[]]$corrected)) 'The checked download did not replace the refused shared copy.'
        Assert-PluriBotTrue ($launch.Text.Contains('comes from ' + $script:ForkVendor) -and -not $launch.Text.Contains("Move $sharedPath to ")) "The launch did not name the refused shared copy, or asked the user to move it although it was replaced: $($launch.Text)"
    }
}

Invoke-PluriBotCase 'mission update a copy that is replaced while its release is checked keeps its earlier backup' {
    $copy = New-PluriBotSampleBytes
    $package = Join-Path $script:ScratchRoot 'sample-replaced\game\Sample-Bot.cmd'
    $flag = Join-Path $script:ScratchRoot 'sample-replaced\replace.txt'
    $replacement = 'A file that the user copied over the package.'
    # While the flag exists, the engine of the release replaces the package, as a user can while that engine reads the release's mission.
    $lines = Get-PluriBotPackageLines (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    $lines.Insert($lines.FindIndex([Predicate[string]]{ param($line) $line.StartsWith('$script:PluriBot' + 'EngineVendor = ', [StringComparison]::Ordinal) }) + 1, "if ([IO.File]::Exists('$flag')) { [IO.File]::WriteAllText('$package', '$replacement') }")
    $responses = Join-Path $script:ScratchRoot 'sample-replaced-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (ConvertTo-PluriBotPackageBytes $lines)
    Invoke-PluriBotPackageInteraction -Name 'sample-replaced' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        [IO.File]::WriteAllText($path + '.bkp', 'An earlier backup.')
        [IO.File]::WriteAllText($flag, 'replace')
        $console = New-PluriBotSubstitutedConsole @()
        $script:PluriBotConsole = $console
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        $text = $console.Output -join "`n"
        Assert-PluriBotTrue (-not $update.Reexecute -and [IO.File]::ReadAllText($path) -ceq $replacement -and $text.Contains('The update was not applied: Bootstrap bytes changed after capture: ' + $path)) "The launch did not leave the replaced file and say so: $text"
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) 'An earlier backup.' 'The refused update replaced the earlier backup.'
    }
}

Invoke-PluriBotCase 'mission update a replacement that Windows refuses leaves the copy and its earlier backup as they were' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $responses = Join-Path $script:ScratchRoot 'sample-held-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $next
    Invoke-PluriBotPackageInteraction -Name 'sample-held' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        [IO.File]::WriteAllText($path + '.bkp', 'An earlier backup.')
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        # Another program that reads the package lets the updater read it too, but Windows then refuses to replace it.
        $hold = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try { $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
        finally { $hold.Dispose() }
        $text = Get-PluriBotConsoleText
        Assert-PluriBotTrue (-not $update.Reexecute -and $text.Contains('The update was not applied: ') -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $copy)) "The launch did not leave the copy and say so: $text"
        # The replacement keeps its candidate file when it fails, which shows that the update got as far as replacing the package.
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $game -Force -Filter '.Sample-Bot.cmd.candidate-*').Count 1 "The update did not stop at the replacement of the package: $text"
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) 'An earlier backup.' 'The failed update replaced the earlier backup.'
        # A backup that another program puts there meanwhile is not the updater's to replace, so it stays beside the earlier one.
        $save = ${function:Save-PluriBotBackup}
        $run = Invoke-PluriBotCapturedConsole {
            function Save-PluriBotBackup {
                param([string]$Path, [byte[]]$Bytes)

                $saved = & $save -Path $Path -Bytes $Bytes
                [IO.File]::WriteAllText($Path, 'A backup from another program.')

                return $saved
            }
            $hold = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            try { $null = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
            finally { $hold.Dispose() }
        }
        $earlier = @(Get-ChildItem -LiteralPath $game -Force -Filter '*.rollback-*')
        Assert-PluriBotEqual ([IO.File]::ReadAllText($path + '.bkp')) 'A backup from another program.' 'The failed update replaced a backup that it did not write.'
        Assert-PluriBotTrue ($earlier.Count -eq 1 -and [IO.File]::ReadAllText($earlier[0].FullName) -ceq 'An earlier backup.' -and $run.Err.Contains($earlier[0].FullName)) "The failed update did not keep the earlier backup and name its file: $($run.Err)"
        [IO.File]::Delete($earlier[0].FullName)
        $update = Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath)
        Assert-PluriBotTrue ($update.Reexecute -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.bkp')) -Right $copy)) "The next launch did not apply the update with its backup: $(Get-PluriBotConsoleText)"
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath $game -Force -Filter '*.rollback-*').Count 0 'The updates left a copy of the earlier backup behind.'
    }
}

Invoke-PluriBotCase 'mission update an earlier backup stays on disk until the package is replaced, also when the package changes meanwhile' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-changed-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion)
    Invoke-PluriBotPackageInteraction -Name 'sample-changed' -Bytes $copy -Action {
        param($path, $game)

        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotEqual $result.State 'staged' "The release was not staged: $($result | ConvertTo-Json -Compress)"
        [IO.File]::WriteAllText($path + '.bkp', 'An earlier backup.')
        $held = { @(Get-ChildItem -LiteralPath $game -Force -File | Where-Object { [IO.File]::ReadAllText($_.FullName) -ceq 'An earlier backup.' }) }
        $save = ${function:Save-PluriBotBackup}
        $script:HeldWhenSaved = $null
        # The user copies a file over the package just after the new backup is written.
        function Save-PluriBotBackup {
            param([string]$Path, [byte[]]$Bytes)

            $saved = & $save -Path $Path -Bytes $Bytes
            $script:HeldWhenSaved = @(& $held).Count
            [IO.File]::WriteAllText((Join-Path $game 'Sample-Bot.cmd'), 'A file that the user copied over the package.')

            return $saved
        }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $run = Invoke-PluriBotCapturedConsole { Invoke-PluriBotMissionUpdate -Path $path -Executing (Read-PluriBotInstalledBootstrap -Path $path -GamePath) }
        $text = (Get-PluriBotConsoleText) + $run.Out + $run.Err
        Assert-PluriBotTrue $text.Contains('The update was not applied: Bootstrap bytes changed after capture: ') "The update did not refuse the changed package: $text"
        # A process that stops here leaves what is on disk now.
        Assert-PluriBotEqual $script:HeldWhenSaved 1 'The earlier backup was on no file while the package was still to be replaced.'
        Assert-PluriBotTrue ([IO.File]::ReadAllText($path) -ceq 'A file that the user copied over the package.' -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path + '.bkp')) -Right $copy)) 'The refused update did not keep the user''s file and the package that it replaced.'
        $files = @(& $held)
        Assert-PluriBotTrue ($files.Count -eq 1 -and $text.Contains($files[0].FullName)) "The refused update did not keep the earlier backup and name its file: $text"
    }
}

Invoke-PluriBotCase 'mission update a release on a lower engine than a recorded release of its repository is refused' {
    $copy = New-PluriBotSampleBytes
    $responses = Join-Path $script:ScratchRoot 'sample-lower-responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 3 -EngineVersion $script:LaterVersion)
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'sample-lower') -Action {
        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes $copy)
        # A session recorded this release and stopped before its download was complete, so no copy ran its engine.
        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotReleaseTrust (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion ($script:LaterVersion + 1))) } finally { Exit-PluriBotBootstrapLock $lock }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $copy }
        Assert-PluriBotTrue ($result.State -ceq 'failed' -and $result.Reason.Contains("is lower than engine version $($script:LaterVersion + 1) of a release")) "The release on a lower engine was not refused: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update a recorded release below another recorded one is neither downloaded nor ties the mission' {
    $lower = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $higher = New-PluriBotSampleBytes -MissionVersion 3 -EngineVersion ($script:LaterVersion + 1)
    $responses = Join-Path $script:ScratchRoot 'sample-withdrawn-responses'
    # The publisher withdrew the higher release, so GitHub names the lower one as the latest again.
    Write-PluriBotSampleRelease -Folder $responses -Package $lower
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'sample-withdrawn') -Action {
        Write-PluriBotSampleEngineTrust (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes))
        $lock = Enter-PluriBotBootstrapLock
        try { foreach ($bytes in @($lower, $higher)) { Write-PluriBotReleaseTrust (Get-PluriBotBootstrapIdentity -Bytes $bytes) } } finally { Exit-PluriBotBootstrapLock $lock }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch (New-PluriBotSampleBytes) }
        $state = Read-PluriBotSharedBootstrapState -Scope (Get-PluriBotUpdateScope (Get-PluriBotBootstrapIdentity -Bytes $lower))
        Assert-PluriBotTrue ($result.State -ceq 'failed' -and $result.Reason.Contains("is lower than engine version $($script:LaterVersion + 1) of a release")) "The withdrawn line was not refused: $($result | ConvertTo-Json -Compress)"
        Assert-PluriBotTrue ($state.Stage.Kind -ceq 'absent' -and $state.Machine.Trust.MissionRepositories.Count -eq 0) 'The refused release was kept or tied the mission to its repository.'
        # A copy that is that release itself has nothing to be refused.
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotSampleFetch $lower }
        Assert-PluriBotEqual $result.State 'no-update' "The copy that holds the release was told of a failure: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update another mission''s release does not change what a DLSS answer was given for' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'dlss-stamp') -Action {
        $sample = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
        Write-PluriBotSampleEngineTrust $sample
        $before = Get-PluriBotSharedStateStamp (Read-PluriBotSharedBootstrapState)
        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotReleaseTrust $sample; Write-PluriBotMissionRepository $sample } finally { Exit-PluriBotBootstrapLock $lock }
        Assert-PluriBotEqual (Get-PluriBotSharedStateStamp (Read-PluriBotSharedBootstrapState)) $before 'The release of another mission changed the state that a DLSS answer is checked against.'
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Published $script:CandidateIdentity
        Assert-PluriBotTrue ((Get-PluriBotSharedStateStamp (Read-PluriBotSharedBootstrapState)) -cne $before) 'A record of a published engine did not change that state.'
    }
}

Invoke-PluriBotCase 'mission update a DLSS package is refused when another window locks the mission to another vendor while its question is open' {
    $foreign = New-PluriBotPackageVariant -Bytes (New-PluriBotDlssReleaseBytes -Vendor $script:ForkVendor -EngineVersion $script:CandidateVersion) -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = $script:PackageUtf8.GetBytes('An edited boundary.' + $script:PackageNewline) })
    $official = New-PluriBotDlssReleaseBytes
    $officialIdentity = Get-PluriBotBootstrapIdentity -Bytes $official
    foreach ($place in @('download', 'shared copy')) {
        $script:LockQuestions = 0
        Invoke-PluriBotPackageInteraction -Name ('dlss-lock-meanwhile-' + $place.Replace(' ', '-')) -Bytes $foreign -Action {
            param($path, $game)

            # While the question is open, a package of Pluri-Bot's locks the mission and leaves a newer release.
            function Request-PluriBotLocalPromotion {
                $script:LockQuestions++
                $null = Write-PluriBotEngineV5Release -Place $place -Release $official
                if ($place -ceq 'download') { [IO.File]::Delete((Get-PluriBotStorePath 'DLSS5-Bot.cmd')) }
                Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -History @{ dlss5 = @($script:CandidateVersion) } -Published $officialIdentity

                return $true
            }
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath)
            $executing = Read-PluriBotInstalledBootstrap -Path $path -GamePath
            $script:PluriBotExecutingEngineSha256 = $executing.EngineSha256
            $run = Invoke-PluriBotCapturedConsole { try { $null = Invoke-PluriBotStartupReconciliation -Path $path -Executing $executing -CanAsk; '' } catch { $_.Exception.Message } }
            $message = [string]$run.Result
            Assert-PluriBotEqual $script:LockQuestions 1 "The launch did not ask once whether to trust the package's engine, with the ${place}: $message $($run.Out)"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($path)) -Right $foreign) "The launch replaced the package with the ${place} instead of refusing it: $message $($run.Out)"
            Assert-PluriBotTrue $message.Contains('comes from ' + $script:ForkVendor) "The launch did not refuse the package for its vendor, with the ${place}: $message $($run.Out)"
        }
    }
}

Invoke-PluriBotCase 'mission update a DLSS copy becomes a verified release only on an engine that its vendor published' {
    $responses = Join-Path $script:ScratchRoot 'dlss-own-responses'
    $missing = @{ ('https://api.github.com/repos/astenlund/Pluri-Bot/releases/tags/v' + $script:CandidateVersion) = @{ status = 404; body = 'latest.json' } }
    # Without the build mark, which no release carries.
    $own = Get-PluriBotBootstrapIdentity -Bytes $script:ReleaseBytes
    $current = [pscustomobject]@{ Engine = $own.Version; MissionVersion = [int]$own.MissionVersion; Release = 'none'; PublishedSha256 = $own.PublishedSha256; Unedited = $true }
    $fetch = { Invoke-PluriBotRemoteStaging -Remote (Get-PluriBotRemoteCandidate) -Current $current }
    Invoke-PluriBotPackageInteraction -Name 'dlss-own' -Bytes $script:ReleaseBytes -Action {
        param($path, $game)

        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        Write-PluriBotRecordedRelease -Folder $responses -Package $script:ReleaseBytes -NoVendorRelease -Index $missing
        $refusal = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Get-PluriBotTestRefusal $fetch }
        Assert-PluriBotTrue ($refusal.Contains('has no engine release at its vendor') -and (Read-PluriBotTrustState).Trust.Releases.Count -eq 0) "A copy on an unpublished engine became a verified release: $refusal"
        Write-PluriBotRecordedRelease -Folder $responses -Package $script:ReleaseBytes
        $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action $fetch
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ($trust.Releases.Count -eq 1 -and (Test-PluriBotEnginePublished $own $trust)) 'The copy on a published engine did not become a verified release.'
    }
    # Engine v5 records the release of a copy without that check, so the copy's own session makes up for it before other copies take it.
    Invoke-PluriBotPackageInteraction -Name 'dlss-own-recorded' -Bytes $script:ReleaseBytes -Action {
        param($path, $game)

        $current.Release = Get-PluriBotPairKey $own
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $current.Release = $own.PublishedSha256 } -Engine @{ $script:CandidateVersion = $own.EngineSha256 }
        $result = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action $fetch
        Assert-PluriBotTrue ($result.State -ceq 'no-update' -and (Test-PluriBotEnginePublished $own (Read-PluriBotTrustState).Trust)) "The session of a recorded copy did not check its engine: $($result | ConvertTo-Json -Compress)"
    }
}

Invoke-PluriBotCase 'mission update a computer keeps a mission on the repository it first updated from' {
    $first = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $moved = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes -MissionVersion 2 -Fields @{ release_repository = 'example/Moved-Bot' })
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'sample-tied') -Action {
        Write-PluriBotSampleEngineTrust $first
        $lock = Enter-PluriBotBootstrapLock
        try {
            Write-PluriBotReleaseTrust $first
            Write-PluriBotMissionRepository $first
            $refusal = Get-PluriBotTestRefusal { Write-PluriBotReleaseTrust $moved }
        }
        finally { Exit-PluriBotBootstrapLock $lock }
        Assert-PluriBotTrue $refusal.Contains('updates the mission sample only from example/Sample-Bot') "The mission moved to another repository: $refusal"
        $trust = (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue (Get-PluriBotRepositoryRefusal (Get-PluriBotUpdateScope $moved) $trust).Contains('example/Moved-Bot') 'A copy with another repository is not refused its updates.'
        Assert-PluriBotEqual (Get-PluriBotRepositoryRefusal (Get-PluriBotUpdateScope $first) $trust) '' 'A copy with the tied repository is refused its updates.'
    }
}

Invoke-PluriBotCase 'mission update a package that replaces the started one does not decide the repository of its mission' {
    $own = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $moved = @{ release_repository = 'example/Moved-Bot' }
    $ownVendor = New-PluriBotSampleBytes -Fields $moved
    $foreign = New-PluriBotSampleBytes -Vendor $script:ForkVendor -Fields $moved
    $wrong = [Collections.Generic.List[string]]::new()
    $savedPackage = $env:PLURI_BOT_BACKGROUND_PACKAGE
    $savedSelf = $script:PluriBotSelfPath
    $savedRecord = $script:PluriBotFailureRecordPath
    foreach ($row in @(
        @{ Name = 'another vendor'; Bytes = $foreign }
        @{ Name = 'an unadopted local engine'; Bytes = (New-PluriBotLocalEngineBytes -Bytes $ownVendor) }
        # The computer would launch this one, but the check still has the release of the package that it replaced.
        @{ Name = 'another repository'; Bytes = $ownVendor }
    )) {
        $fixture = New-PluriBotSampleLaunchFixture -Name ('sample-replaced-' + $row.Name.Replace(' ', '-')) -Bytes $row.Bytes -NoTrust
        # The repository of the new package offers a newer release on the engine that the mission is locked to.
        $responses = Join-Path $fixture.Root 'responses'
        Write-PluriBotRecordedRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion -Fields $moved) -Api $script:SampleApi.Replace('example/Sample-Bot', 'example/Moved-Bot') -PackageFile 'Sample-Bot.cmd'
        try {
            Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
                Write-PluriBotSampleEngineTrust $own
                Assert-PluriBotEqual (Get-PluriBotMissionVendor (Read-PluriBotTrustState).Trust 'sample') 'astenlund/Pluri-Bot' 'The mission is not locked to its engine vendor.'
                # The package was replaced after its launch had been checked, so only the check for a release reads the new one.
                $script:PluriBotSelfPath = $fixture.Updater
                $env:PLURI_BOT_BACKGROUND_PACKAGE = Get-PluriBotPackageKey $own
                $channel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease 'none'
                try {
                    $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotBackgroundFetch -LaunchId $channel.LaunchId -CompletionToken $channel.CompletionToken }
                    $state = (Read-PluriBotChannelStatus $channel)['state']
                }
                finally { $channel.Lease.Dispose() }
                $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
                $null = Show-PluriBotRefusalMessages -MissionId 'sample'
                $text = Get-PluriBotConsoleText
                $tied = Get-PluriBotRepositoryRefusal (Get-PluriBotUpdateScope $own) (Read-PluriBotTrustState).Trust
                if ($state -cne 'failed' -or -not $text.Contains('The package changed after it was started') -or $tied.Length -gt 0) { $wrong.Add("$($row.Name): $state '$text', mission tied: $($tied.Length -gt 0)") }
            }
        }
        finally {
            $script:PluriBotSelfPath = $savedSelf
            $script:PluriBotFailureRecordPath = $savedRecord
            $env:PLURI_BOT_BACKGROUND_PACKAGE = $savedPackage
        }
    }
    Assert-PluriBotEqual ($wrong -join '; ') '' 'The check used a package that replaced the started one, or that package tied the mission.'
}

Invoke-PluriBotCase 'mission update a DLSS package that replaces the started one does not choose the engine vendor of DLSS' {
    $own = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $responses = Join-Path $script:ScratchRoot 'replaced-by-dlss-responses'
    Write-PluriBotRecordedRelease -Folder $responses -Package (New-PluriBotDlssReleaseBytes)
    $savedPackage = $env:PLURI_BOT_BACKGROUND_PACKAGE
    $savedSelf = $script:PluriBotSelfPath
    $savedRecord = $script:PluriBotFailureRecordPath
    Invoke-PluriBotPackageInteraction -Name 'replaced-by-dlss' -Bytes $script:CandidateBytes -Action {
        param($path, $game)

        try {
            Assert-PluriBotEqual (Get-PluriBotMissionVendor (Read-PluriBotTrustState).Trust 'dlss5') $null 'DLSS already has an engine vendor in this store.'
            # A launch of the sample mission started the check, and the published DLSS package took the place of its file.
            $script:PluriBotSelfPath = $path
            $env:PLURI_BOT_BACKGROUND_PACKAGE = Get-PluriBotPackageKey $own
            $channel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease 'none'
            try {
                $null = Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action { Invoke-PluriBotBackgroundFetch -LaunchId $channel.LaunchId -CompletionToken $channel.CompletionToken }
                $state = (Read-PluriBotChannelStatus $channel)['state']
            }
            finally { $channel.Lease.Dispose() }
            Assert-PluriBotEqual (Get-PluriBotMissionVendor (Read-PluriBotTrustState).Trust 'dlss5') $null "A check that ended as '$state' chose the engine vendor of a mission that never ran here."
            Assert-PluriBotEqual $state 'failed' 'The check used the DLSS package that replaced the started one.'
            $record = [IO.File]::ReadAllText((Get-PluriBotStorePath $script:PluriBotFailureRecordPath))
            Assert-PluriBotTrue $record.Contains('The package changed after it was started') "The check failed for another reason: $record"
        }
        finally {
            $script:PluriBotSelfPath = $savedSelf
            $script:PluriBotFailureRecordPath = $savedRecord
            $env:PLURI_BOT_BACKGROUND_PACKAGE = $savedPackage
        }
    }
}

Invoke-PluriBotCase 'mission update a package that starts again after its update refuses the task of another mission' {
    $child = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotSampleBytes)
    $names = @('FROM_ENGINE', 'TO_ENGINE', 'CHILD', 'MISSION', 'ARGS')
    $saved = @{}
    foreach ($name in $names) { $saved[$name] = [Environment]::GetEnvironmentVariable('PLURI_BOT_REEXEC_' + $name) }
    $folder = Join-Path $script:ScratchRoot 'reexec-mission'
    $null = New-Item -ItemType Directory -Force $folder
    try {
        # Engine v5 names no mission, and only its DLSS copies update.
        foreach ($row in @(
            @{ Child = $child; Mission = 'sample'; Refused = $false }
            @{ Child = $child; Mission = 'dlss5'; Refused = $true }
            @{ Child = $child; Mission = $null; Refused = $true }
            @{ Child = $script:CandidateIdentity; Mission = $null; Refused = $false }
        )) {
            $env:PLURI_BOT_REEXEC_FROM_ENGINE = 'a' * 64
            $env:PLURI_BOT_REEXEC_TO_ENGINE = $row.Child.EngineSha256
            $env:PLURI_BOT_REEXEC_CHILD = '1'
            [Environment]::SetEnvironmentVariable('PLURI_BOT_REEXEC_MISSION', $row.Mission)
            if ($row.Refused) { Assert-PluriBotTrue (Get-PluriBotTestRefusal { Read-PluriBotReexecutionGuard $row.Child }).Contains('holds another mission') "The package took over a task that was handed over for the mission '$($row.Mission)'." }
            else { Assert-PluriBotTrue (Read-PluriBotReexecutionGuard $row.Child) "The package refused its own task, handed over for the mission '$($row.Mission)'." }
            Assert-PluriBotEqual ([string]$env:PLURI_BOT_REEXEC_MISSION) '' 'The mission of the handover was not cleared on read.'
        }
        $receiver = Join-Path $folder 'receiver.cmd'
        [IO.File]::WriteAllText($receiver, '@echo %PLURI_BOT_REEXEC_MISSION%>"%~dp0received.txt"' + [char]13 + [char]10)
        $savedTokens = Get-Variable -Name PluriBotLaunchTokens -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        $script:PluriBotLaunchTokens = @()
        try { $null = Invoke-PluriBotBootstrapReexecution -Path $receiver -FromEngine ('a' * 64) -ToEngine $child.EngineSha256 -MissionId 'sample' }
        finally { $script:PluriBotLaunchTokens = $savedTokens }
        Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $folder 'received.txt'))).Trim() 'sample' 'The launch did not hand over its mission.'
    }
    finally { foreach ($name in $names) { [Environment]::SetEnvironmentVariable('PLURI_BOT_REEXEC_' + $name, $saved[$name]) } }
}

Invoke-PluriBotCase 'mission update a launched package downloads the release in one session and the next launch applies it' {
    $copy = New-PluriBotSampleBytes
    $next = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-launch' -Bytes $copy
    # An earlier session recorded the copy's own release while it was the latest.
    Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
        $lock = Enter-PluriBotBootstrapLock
        try { Write-PluriBotReleaseTrust (Get-PluriBotBootstrapIdentity -Bytes $copy -Strict) } finally { Exit-PluriBotBootstrapLock $lock }
    }
    $responses = Join-Path $fixture.Root 'responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $next
    $environment = @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses }
    $ran = Join-Path $fixture.Root 'ran.txt'
    $first = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment ($environment + @{ PLURI_BOT_TEST_RAN_PATH = $ran; PLURI_BOT_TEST_WAIT_PATH = (Join-Path $fixture.MachineDirectory 'updates\release-sample\stage.json') })
    Assert-PluriBotTrue ($first.ExitCode -eq 0 -and (Test-Path -LiteralPath $ran)) "The first launch did not run its session: $($first.StandardOutput) $($first.StandardError)"
    Assert-PluriBotTrue $first.StandardOutput.Contains("Release v$($script:LaterVersion)-2 is downloaded.") "The session did not name the downloaded release: $($first.StandardOutput)"
    $status = Get-PluriBotLaunchStatus -Fixture $fixture -Environment $environment
    $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -Strict
    Assert-PluriBotTrue ($status.version -eq $script:LaterVersion -and $after.PublishedSha256 -ceq (Get-PluriBotBootstrapIdentity -Bytes $next).Sha256 -and -not $after.State.Armed) "The next launch did not apply the release: $($status | ConvertTo-Json -Compress)"
}

Invoke-PluriBotCase 'mission update a package without a release repository never asks for a release' {
    $copy = New-PluriBotSampleBytes -Fields @{ release_repository = $null }
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-no-repository' -Bytes $copy
    $responses = Join-Path $fixture.Root 'responses'
    Write-PluriBotSampleRelease -Folder $responses -Package (New-PluriBotSampleBytes -MissionVersion 2)
    $ran = Join-Path $fixture.Root 'ran.txt'
    $launch = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses; PLURI_BOT_TEST_RAN_PATH = $ran }
    Assert-PluriBotTrue ($launch.ExitCode -eq 0 -and (Test-Path -LiteralPath $ran)) "The launch did not run its session: $($launch.StandardOutput) $($launch.StandardError)"
    Assert-PluriBotTrue (-not $launch.StandardOutput.Contains('newer release') -and -not (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'updates\release-sample'))) "The package looked for a release: $($launch.StandardOutput)"
}

Invoke-PluriBotCase 'mission update a manually replaced package with another vendor''s engine is refused at launch' {
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-foreign' -Bytes (New-PluriBotSampleBytes)
    $null = Get-PluriBotLaunchStatus -Fixture $fixture
    $foreign = New-PluriBotSampleBytes -MissionVersion 2 -EngineVersion $script:LaterVersion -Vendor $script:ForkVendor
    # A package with LF line endings is refused before their repair would write it.
    foreach ($form in @(@{ Name = 'CRLF'; Bytes = $foreign }, @{ Name = 'LF'; Bytes = (ConvertTo-PluriBotTestLfBytes $foreign) })) {
        [IO.File]::WriteAllBytes($fixture.Updater, $form.Bytes)
        $launch = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
        $text = ConvertTo-PluriBotUnwrappedText ($launch.StandardOutput + ' ' + $launch.StandardError)
        Assert-PluriBotTrue ($launch.ExitCode -ne 0 -and $text.Contains('comes from ' + $script:ForkVendor) -and $text.Contains('only on engines from astenlund/Pluri-Bot')) "The foreign engine was not refused for its vendor ($($form.Name)): $text"
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right ([byte[]]$form.Bytes)) "The refused package was changed ($($form.Name)): $text"
    }
}

Invoke-PluriBotCase 'mission update the live check runs for any mission that declares a repository' {
    $package = New-PluriBotSampleBytes
    $fixture = New-PluriBotSampleLaunchFixture -Name 'sample-live' -Bytes $package -NoTrust
    $responses = Join-Path $fixture.Root 'responses'
    Write-PluriBotSampleRelease -Folder $responses -Package $package
    $environment = @{ PLURI_BOT_TEST_RECORDED_RESPONSES = $responses }
    $outside = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment -Arguments @('--internal-live-check')
    Assert-PluriBotTrue ($outside.ExitCode -eq 2 -and $outside.StandardError.StartsWith('Usage: run this package as ', [StringComparison]::Ordinal)) "The live check ran outside the store: $($outside.StandardOutput) $($outside.StandardError)"
    $fixture.Updater = Join-Path $fixture.MachineDirectory 'Sample-Bot.cmd'
    [IO.File]::WriteAllBytes($fixture.Updater, $package)
    $check = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment -Arguments @('--internal-live-check')
    Assert-PluriBotTrue ($check.ExitCode -eq 0 -and $check.StandardOutput.Contains('"outcome":"current"')) "The live check did not find the release current: $($check.StandardOutput) $($check.StandardError)"
    Write-PluriBotSampleRelease -Folder $responses -Package $package -Options @{ VendorEngineSha256 = ('b' * 64) }
    $foreign = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Environment $environment -Arguments @('--internal-live-check')
    Assert-PluriBotTrue ($foreign.ExitCode -ne 0 -and $foreign.StandardOutput.Contains('is not the engine that its vendor')) "The live check accepted an engine its vendor did not publish: $($foreign.StandardOutput)"
}
