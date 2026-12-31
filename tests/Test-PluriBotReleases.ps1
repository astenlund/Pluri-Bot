# Loaded by Test-PluriBotEngine.ps1: the cases of the release reader, the update worker, the release order, the stage writes, the update channel and the live check. The cases that fetch
# read recorded API responses rather than the live API.

function Get-PluriBotReaderOutcome {
    # The reader's verdict on the recorded latest release: the accepted tag, or the refusal's category and message.
    try {
        $remote = Get-PluriBotRemoteCandidate

        return [pscustomobject]@{ Accepted = $true; Tag = $remote.ReleaseTag; Category = ''; Message = '' }
    }
    catch { return [pscustomobject]@{ Accepted = $false; Tag = ''; Category = (Get-PluriBotWorkerFailureCategory $_.Exception); Message = $_.Exception.Message } }
}

Invoke-PluriBotCase 'releases reader accepts the latest release and refuses each broken rule with its own reason' {
    $folder = Join-Path $script:ScratchRoot 'releases-reader'
    $other = 'https://evil.example.com/asset'
    $twice = $script:ReleaseAssetHost + 'twice'
    $tag = 'v' + $script:ReleasePair
    $cases = [ordered]@{
        'valid' = @{ Arguments = @{}; Category = ''; Message = '' }
        'no digest' = @{ Arguments = @{ Digest = 'none' }; Category = ''; Message = '' }
        'other digest algorithm' = @{ Arguments = @{ Digest = ('sha512:' + ('0' * 128)) }; Category = ''; Message = '' }
        'digest mismatch' = @{ Arguments = @{ Digest = ('sha256:' + ('0' * 64)) }; Category = 'parse'; Message = 'does not match the digest GitHub reports' }
        'malformed digest' = @{ Arguments = @{ Digest = 'sha256:zz' }; Category = 'parse'; Message = 'reports a malformed SHA-256 digest' }
        'checksum mismatch' = @{ Arguments = @{ Checksum = (('f' * 64) + "`n") }; Category = 'parse'; Message = 'does not match its checksum asset' }
        'checksum not a line' = @{ Arguments = @{ Checksum = 'not a hash' }; Category = 'parse'; Message = 'is not one SHA-256 line' }
        'no checksum asset' = @{ Arguments = @{ NoChecksumAsset = $true }; Category = 'parse'; Message = 'asset named DLSS5-Bot.cmd.sha256: it has 0' }
        'package name in other case' = @{ Arguments = @{ PackageName = 'dlss5-bot.cmd' }; Category = 'parse'; Message = 'asset named DLSS5-Bot.cmd: it has 0 with that name and 1 differing only in case' }
        'package not uploaded' = @{ Arguments = @{ PackageState = 'open' }; Category = 'parse'; Message = 'is not fully uploaded' }
        'package beyond the size bound' = @{ Arguments = @{ PackageSize = (4MB + 1) }; Category = 'parse'; Message = 'exceeds its size bound' }
        'package size disagrees' = @{ Arguments = @{ PackageSize = ($script:ReleaseBytes.Length + 1) }; Category = 'parse'; Message = 'where GitHub reports' }
        'draft' = @{ Arguments = @{ Draft = $true }; Category = 'parse'; Message = "The latest release $tag is a draft." }
        'prerelease' = @{ Arguments = @{ Prerelease = $true }; Category = 'parse'; Message = "The latest release $tag is a prerelease." }
        'tag without a pair' = @{ Arguments = @{ Tag = 'v1' }; Category = 'parse'; Message = 'The latest release tag v1 does not name a pair.' }
        'tag of another pair' = @{ Arguments = @{ Tag = 'v9-9' }; Category = 'parse'; Message = ('Release v9-9 holds a package that embeds v' + $script:ReleasePair + '.') }
        'redirect to another host' = @{ Arguments = @{ PackageLocation = $other }; Category = 'http'; Message = 'redirected to https://evil.example.com, which is not a GitHub release asset host' }
        'redirect over plain HTTP' = @{ Arguments = @{ PackageLocation = 'http://release-assets.githubusercontent.com/asset' }; Category = 'http'; Message = 'redirected to http://release-assets.githubusercontent.com' }
        'redirect twice' = @{ Arguments = @{ PackageLocation = $twice; Index = @{ $twice = @{ status = 302; location = ($script:ReleaseAssetHost + 'package') } } }; Category = 'http'; Message = 'redirected again' }
        'latest release redirects' = @{
            Arguments = @{ Index = @{
                ($script:ReleaseApi + '/releases/latest') = @{ status = 302; location = ($script:ReleaseAssetHost + 'latest') }
                ($script:ReleaseAssetHost + 'latest') = @{ status = 200; body = 'latest.json' }
            } }
            Category = 'http'
            Message = ('GitHub answered HTTP 302 for ' + $script:ReleaseApi + '/releases/latest.')
        }
        'latest release absent' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 404 } } }; Category = 'http'; Message = 'GitHub answered HTTP 404' }
        'rate limited' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 403; rate_limited = $true } } }; Category = 'rate-limit'; Message = 'GitHub answered HTTP 403' }
        'duplicate package asset' = @{ Arguments = @{ ExtraAssets = @([ordered]@{ id = 14; name = 'DLSS5-Bot.cmd'; size = 1; state = 'uploaded'; digest = $null }) }; Category = 'parse'; Message = 'asset named DLSS5-Bot.cmd: it has 2 with that name and 0 differing only in case' }
        'malformed unrelated assets' = @{ Arguments = @{ ExtraAssets = @('not an object', [ordered]@{ id = 'x'; size = -1 }, [ordered]@{ id = 'x'; name = 'extra.bin'; size = -1; state = 7 }) }; Category = ''; Message = '' }
        'checksum not uploaded' = @{ Arguments = @{ ChecksumState = 'starter' }; Category = 'parse'; Message = ('The asset DLSS5-Bot.cmd.sha256 of release ' + $tag + ' is not fully uploaded.') }
        'checksum beyond its size bound' = @{ Arguments = @{ ChecksumSize = 4097 }; Category = 'parse'; Message = ('The asset DLSS5-Bot.cmd.sha256 of release ' + $tag + ' exceeds its size bound of 4096 bytes.') }
        'redirect without an absolute target' = @{ Arguments = @{ PackageLocation = 'assets/package' }; Category = 'http'; Message = 'redirected without an absolute target' }
        'redirect with user information' = @{ Arguments = @{ PackageLocation = 'https://user@release-assets.githubusercontent.com/asset' }; Category = 'http'; Message = 'with user information in its target' }
        'redirect to another port' = @{ Arguments = @{ PackageLocation = 'https://release-assets.githubusercontent.com:8443/asset' }; Category = 'http'; Message = 'on port 8443, which is not the default HTTPS port' }
        'redirect to the other asset host' = @{ Arguments = @{ PackageLocation = 'https://objects.githubusercontent.com/github-production-release-asset/1/package' }; Category = ''; Message = '' }
        'assets served without a redirect' = @{
            Arguments = @{ Index = @{
                ($script:ReleaseApi + '/releases/assets/11') = @{ status = 200; body = 'package.bin' }
                ($script:ReleaseApi + '/releases/assets/12') = @{ status = 200; body = 'sum.bin' }
            } }
            Category = ''
            Message = ''
        }
        'latest release not JSON' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 200; body = 'not-json.json' } } }; Category = 'parse'; Message = 'The latest release response is not valid JSON.' }
        'latest release not UTF-8' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 200; body = 'not-utf8.json' } } }; Category = 'parse'; Message = 'The latest release response is not valid UTF-8.' }
        'latest release without assets' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 200; body = 'no-assets.json' } } }; Category = 'parse'; Message = 'The latest release response is malformed: Missing JSON array: assets' }
        'latest release beyond its size bound' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/latest') = @{ status = 200; body = 'oversized.json' } } }; Category = 'parse'; Message = ('The response from ' + $script:ReleaseApi + '/releases/latest exceeds its size bound.') }
        'network failure' = @{ Arguments = @{ Index = @{ ($script:ReleaseApi + '/releases/assets/12') = @{ status = 302; location = ($script:ReleaseAssetHost + 'unreachable') } } }; Category = 'network'; Message = ('No recorded response for ' + $script:ReleaseAssetHost + 'unreachable.') }
    }
    $packages = [ordered]@{
        'engine mark' = @{ Bytes = $script:CandidateDevBytes; Message = 'carries the dev build mark' }
        'local mark' = @{ Bytes = (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes 'local'); Message = 'carries the local build mark' }
        'another declared file name' = @{ Bytes = (New-PluriBotProjectVariantBytes @{ package_file = 'Other.cmd' }); Message = 'declares the file name Other.cmd, not DLSS5-Bot.cmd' }
        'not in published form' = @{ Bytes = (ConvertTo-PluriBotUnmarkedBytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))); Message = 'is not a DLSS package in published form' }
        'another mission' = @{ Bytes = (ConvertTo-PluriBotUnmarkedBytes (New-PluriBotPlainPackageBytes)); Message = 'is not a DLSS package in published form' }
        'not a package' = @{ Bytes = $script:PackageUtf8.GetBytes("@echo off`r`n"); Message = 'is not a package this engine reads' }
        'no mission version' = @{ Bytes = (New-PluriBotProjectVariantBytes @{ mission_version = $null }); Message = ('Release ' + $tag + ' holds a package that embeds no mission version.') }
    }
    # The bodies the malformed latest-release rows answer with.
    $bodies = Join-Path $folder 'responses'
    New-Item -ItemType Directory -Force $bodies | Out-Null
    [IO.File]::WriteAllText((Join-Path $bodies 'not-json.json'), 'not json', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllBytes((Join-Path $bodies 'not-utf8.json'), [byte[]](0x22, 0xFF, 0x22))
    [IO.File]::WriteAllText((Join-Path $bodies 'no-assets.json'), ('{"tag_name":"' + $tag + '","draft":false,"prerelease":false}'), [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllBytes((Join-Path $bodies 'oversized.json'), [byte[]]::new(4MB + 1))
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $folder 'localappdata') -Action {
        Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder (Join-Path $folder 'responses') -Action {
            $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach ($name in $cases.Keys) {
                $arguments = $cases[$name].Arguments
                Write-PluriBotRecordedRelease -Folder (Join-Path $folder 'responses') -Package $script:ReleaseBytes @arguments
                $outcome = Get-PluriBotReaderOutcome
                if ($cases[$name].Category.Length -eq 0) {
                    Assert-PluriBotTrue ($outcome.Accepted -and $outcome.Tag -ceq $tag) "The reader refused a valid release ($name): $($outcome.Message)"
                    continue
                }
                Assert-PluriBotTrue (-not $outcome.Accepted -and $outcome.Category -ceq $cases[$name].Category -and $outcome.Message.Contains($cases[$name].Message)) "The reader did not refuse $name with its reason: [$($outcome.Category)] $($outcome.Message)"
                Assert-PluriBotTrue $seen.Add($outcome.Message) "The refusal for $name repeats another refusal's message: $($outcome.Message)"
            }
            foreach ($name in $packages.Keys) {
                Write-PluriBotRecordedRelease -Folder (Join-Path $folder 'responses') -Package $packages[$name].Bytes -Tag $tag
                $outcome = Get-PluriBotReaderOutcome
                Assert-PluriBotTrue (-not $outcome.Accepted -and $outcome.Category -ceq 'parse' -and $outcome.Message.Contains($packages[$name].Message)) "The reader did not refuse a package with $name with its reason: [$($outcome.Category)] $($outcome.Message)"
            }
        }
        # The recorded responses stand in for the network only in a store holding the test-store marker.
        Remove-Item -LiteralPath (Get-PluriBotStorePath 'test-store.marker')
        Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder (Join-Path $folder 'responses') -Action { Assert-PluriBotEqual (Get-PluriBotRecordedResponses) $null 'Recorded responses were honored in a store without the test-store marker.' }
    }
}

Invoke-PluriBotCase 'releases worker saves a refused release''s reason in the failure record' {
    $folder = Join-Path $script:ScratchRoot 'releases-worker'
    $saved = $script:PluriBotSelfPath
    try {
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $folder 'localappdata') -Action {
            $game = Join-Path $folder 'game'
            New-Item -ItemType Directory -Force $game | Out-Null
            $script:PluriBotSelfPath = Join-Path $game 'DLSS5-Bot.cmd'
            [IO.File]::WriteAllBytes($script:PluriBotSelfPath, $script:CandidateBytes)
            Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder (Join-Path $folder 'responses') -Action {
                $latest = $script:ReleaseApi + '/releases/latest'
                $rows = @(
                    , @(@{ Tag = 'v9-9' }, 'parse', 'Release v9-9 holds a package that embeds')
                    , @(@{ Draft = $true }, 'parse', 'is a draft')
                    , @(@{ Index = @{ $latest = @{ status = 404 } } }, 'http', 'GitHub answered HTTP 404')
                    , @(@{ Index = @{ $latest = @{ status = 403; rate_limited = $true } } }, 'rate-limit', 'GitHub answered HTTP 403')
                    , @(@{ Index = @{ ($script:ReleaseApi + '/releases/assets/12') = @{ status = 302; location = ($script:ReleaseAssetHost + 'unreachable') } } }, 'network', 'No recorded response for')
                )
                $messages = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                foreach ($row in $rows) {
                    if ($row -isnot [array] -or $row.Count -ne 3) { throw 'A worker row is not a triple.' }
                    $arguments = $row[0]
                    Write-PluriBotRecordedRelease -Folder (Join-Path $folder 'responses') -Package $script:ReleaseBytes @arguments
                    $channel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease 'none'
                    try {
                        Assert-PluriBotEqual (Invoke-PluriBotBackgroundFetch -LaunchId $channel.LaunchId -CompletionToken $channel.CompletionToken) 0 'The worker did not complete its channel.'
                        $status = Read-PluriBotChannelStatus $channel
                    }
                    finally { $channel.Lease.Dispose() }
                    Assert-PluriBotTrue ($status['state'] -ceq 'failed' -and $status['failure_category'] -ceq $row[1]) "The refused release did not end the channel as a $($row[1]) failure: $($status | ConvertTo-Json -Compress)"
                    $record = ConvertFrom-PluriBotFailureRecord ([IO.File]::ReadAllBytes((Get-PluriBotStorePath 'updates/last-failure.json')))
                    $message = $record['message'].GetString()
                    Assert-PluriBotTrue ($record['category'].GetString() -ceq $row[1] -and $message.Contains($row[2])) "The failure record does not hold the $($row[1]) refusal's reason: $message"
                    Assert-PluriBotTrue $messages.Add($message) "Two different refusals left the same diagnostic: $message"
                    # A refusal leaves the copy and the stage as they were.
                    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($script:PluriBotSelfPath)) -Right $script:CandidateBytes) 'A refused release changed the copy.'
                    Assert-PluriBotEqual (Read-PluriBotStageState (Read-PluriBotTrustState).Trust).Kind 'absent' 'A refused release left a stage.'
                }
            }
        }
    }
    finally { $script:PluriBotSelfPath = $saved }
}

Invoke-PluriBotCase 'releases worker verifies a fresh copy by the latest release, then stages a mission-only release the copy takes whole-file' {
    $folder = Join-Path $script:ScratchRoot 'releases-fresh-copy'
    $saved = @{
        Self = $script:PluriBotSelfPath
        FileName = $script:PluriBotSelfFileName
        Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        Console = $script:PluriBotConsole
        Startup = $script:PluriBotStartup
        Agent = $script:PluriBotSelectedAgent
        Channel = $script:PluriBotChannel
        Worker = (Get-Variable -Name PluriBotWorker -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    }
    $missionOnly = New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:ReleaseIdentity.MissionVersion + 1) }
    $missionOnlyIdentity = Get-PluriBotBootstrapIdentity -Bytes $missionOnly
    $missionOnlyPair = Get-PluriBotPairKey $missionOnlyIdentity
    $toasts = [Collections.Generic.List[string]]::new()
    try {
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $folder 'localappdata') -Action {
            $game = Join-Path $folder 'game'
            New-Item -ItemType Directory -Force $game | Out-Null
            $script:PluriBotSelfPath = Join-Path $game 'DLSS5-Bot.cmd'
            $script:PluriBotSelfFileName = 'DLSS5-Bot.cmd'
            [IO.File]::WriteAllBytes($script:PluriBotSelfPath, $script:ReleaseBytes)
            $script:PluriBotExecutingIdentity = $script:ReleaseIdentity
            $script:PluriBotExecutingEngineSha256 = $script:ReleaseIdentity.EngineSha256
            $console = New-PluriBotSubstitutedConsole @('y', 'Enter')
            try {
                $script:PluriBotConsole = $console
                $startup = Invoke-PluriBotStartupReconciliation -Path $script:PluriBotSelfPath -Executing $script:ReleaseIdentity -CanAsk
            }
            finally { $script:PluriBotConsole = $saved.Console }
            Assert-PluriBotTrue (-not $startup.Reexecute -and ($console.Output -join [Environment]::NewLine).Contains('Trust the engine of game-local')) 'Startup did not reach and accept the first-use engine question.'
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.EngineEntries[[int]$script:ReleaseIdentity.Version] -ceq $script:ReleaseIdentity.EngineSha256 -and $trust.Releases.Count -eq 0) 'First use did not record the engine before the worker verified the release.'
            $script:PluriBotStartup = $startup
            $script:PluriBotExecutingIdentity = $startup.Executing
            $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'claude' }
            $responses = Join-Path $folder 'responses'
            Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action {
                & {
                    # Notification setup creates the channel. The test runs its worker synchronously and captures the toast.
                    function Invoke-PluriBotWindowsToast {
                        param($Message)
                        $toasts.Add($Message)

                        return $true
                    }
                    function Start-PluriBotUpdateWorker {
                        param($Channel, $BootstrapPath)
                        Assert-PluriBotEqual $BootstrapPath $script:PluriBotSelfPath 'Setup dispatched the worker for another copy.'
                        Assert-PluriBotEqual (Invoke-PluriBotBackgroundFetch -LaunchId $Channel.LaunchId -CompletionToken $Channel.CompletionToken) 0 'The worker did not complete its channel.'

                        return [pscustomobject]@{ State = 'started'; Process = $null }
                    }
                    $fetch = {
                        $script:PluriBotChannel = $null
                        try {
                            $notification = Prepare-PluriBotAgentNotification -BootstrapPath $script:PluriBotSelfPath
                            Assert-PluriBotTrue ($null -ne $script:PluriBotChannel) "The fresh copy did not create a channel: $notification"

                            return Read-PluriBotChannelStatus $script:PluriBotChannel
                        }
                        finally {
                            if ($null -ne $script:PluriBotChannel) {
                                Complete-PluriBotLaunchChannel -Channel $script:PluriBotChannel
                                $script:PluriBotChannel = $null
                            }
                        }
                    }
                    # A freshly downloaded copy that is the latest release's verified bytes becomes verified by recording that release.
                    Write-PluriBotRecordedRelease -Folder $responses -Package $script:ReleaseBytes
                    $status = & $fetch
                    Assert-PluriBotEqual $status['state'] 'no-update' 'The worker did not report the fresh copy current.'
                    $trust = (Read-PluriBotTrustState).Trust
                    Assert-PluriBotTrue (Test-PluriBotIdentityTrusted $script:ReleaseIdentity $trust) 'The worker did not record the release the fresh copy matches.'
                    $self = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($script:PluriBotSelfPath))
                    Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $self.State) $null 'The verified copy already carries its own release in STATE.'
                    Assert-PluriBotEqual (Get-PluriBotOwnRelease $self $trust) $script:ReleasePair 'The fresh copy did not take the recorded release as its own.'
                    # The next mission-only release is staged, and the channel and its notice name the current and the staged pairs.
                    Write-PluriBotRecordedRelease -Folder $responses -Package $missionOnly
                    $status = & $fetch
                    Assert-PluriBotTrue ($status['state'] -ceq 'staged' -and $status['staged_release'] -ceq $missionOnlyPair -and $status['current_release'] -ceq $script:ReleasePair) "The worker did not stage the mission-only release: $($status | ConvertTo-Json -Compress)"
                    Assert-PluriBotEqual $toasts.Count 1 'The staged release was not announced once.'
                    $notice = Get-PluriBotUpdateNotice $status
                    Assert-PluriBotTrue $notice.Contains('current release v' + $script:ReleasePair + ', staged release v' + $missionOnlyPair) "The staged notice does not name both pairs: $notice"
                    $stage = Read-PluriBotStageState (Read-PluriBotTrustState).Trust
                    Assert-PluriBotTrue ($stage.Kind -ceq 'trusted' -and $stage.Identity.Sha256 -ceq $missionOnlyIdentity.Sha256) "The mission-only release was not staged: $($stage.Kind)"
                }
            }
            # The next launch takes the staged release whole-file, since the copy's mission is its own release's.
            $priorOut = [Console]::Out
            $output = [IO.StringWriter]::new()
            try {
                [Console]::SetOut($output)
                $result = Invoke-PluriBotStartupReconciliation -Path $script:PluriBotSelfPath -Executing (Read-PluriBotInstalledBootstrap -Path $script:PluriBotSelfPath -GamePath)
            }
            finally { [Console]::SetOut($priorOut) }
            $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($script:PluriBotSelfPath)) -Strict
            Assert-PluriBotTrue ($after.MissionSha256 -ceq $missionOnlyIdentity.MissionSha256 -and $after.PublishedSha256 -ceq $missionOnlyIdentity.Sha256 -and -not $after.State.MissionEdited) "The copy did not take the mission-only release whole-file: $output"
            Assert-PluriBotTrue ($null -ne $after.State.Update -and -not $after.State.Update.KeptMission -and $after.State.Update.FromPair -ceq $script:ReleasePair) 'The whole-file update did not record the pair it came from.'
            Assert-PluriBotTrue (-not $result.Reexecute) 'A mission-only release on the running engine asked to re-execute.'
        }
    }
    finally {
        $script:PluriBotSelfPath = $saved.Self
        $script:PluriBotSelfFileName = $saved.FileName
        $script:PluriBotExecutingEngineSha256 = $saved.Engine
        $script:PluriBotExecutingIdentity = $saved.Identity
        $script:PluriBotStartup = $saved.Startup
        $script:PluriBotSelectedAgent = $saved.Agent
        $script:PluriBotChannel = $saved.Channel
        $script:PluriBotWorker = $saved.Worker
    }
}

Invoke-PluriBotCase 'releases an unmarked draft keeps its mission when its worker discovers the genuine release at its pair' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'releases-draft-own-pair' -NoReleaseRecord
    $draftBytes = New-PluriBotProjectVariantBytes -Bytes $script:ReleaseBytes @{ release_notes = @('Draft notes for this test.') }
    $draft = Get-PluriBotBootstrapIdentity -Bytes $draftBytes -Strict
    Assert-PluriBotTrue ($null -eq $draft.Mark -and $draft.State.Empty -and (Get-PluriBotPairKey $draft) -ceq $script:ReleasePair -and $draft.MissionSha256 -cne $script:ReleaseIdentity.MissionSha256) 'The fixture is not an unmarked, unedited draft at the genuine release pair.'
    [IO.File]::WriteAllBytes($fixture.Updater, $draftBytes)
    $slot = Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'
    $saved = @{
        Self = $script:PluriBotSelfPath
        FileName = $script:PluriBotSelfFileName
        Console = $script:PluriBotConsole
        Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        Startup = $script:PluriBotStartup
        Agent = $script:PluriBotSelectedAgent
        Channel = $script:PluriBotChannel
        Worker = (Get-Variable -Name PluriBotWorker -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    }
    try {
        # The isolated launcher redirects input, so give the first-use answer through the substituted console.
        $script:PluriBotSelfPath = $fixture.Updater
        $script:PluriBotSelfFileName = 'DLSS5-Bot.cmd'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Enter')
        $script:PluriBotExecutingIdentity = $draft
        $script:PluriBotExecutingEngineSha256 = $draft.EngineSha256
        $script:PluriBotSelectedAgent = [pscustomobject]@{ Kind = 'claude' }
        $script:PluriBotChannel = $null
        Invoke-PluriBotWithLocalAppData -Path $fixture.LocalAppData -Action {
            $script:PluriBotStartup = Invoke-PluriBotStartupReconciliation -Path $fixture.Updater -Executing $draft -CanAsk
            $script:PluriBotExecutingIdentity = $script:PluriBotStartup.Executing
            $trust = (Read-PluriBotTrustState).Trust
            Assert-PluriBotTrue ($trust.EngineEntries[[int]$draft.Version] -ceq $draft.EngineSha256 -and $trust.Releases.Count -eq 0) 'First use did not record the draft engine alone.'
            Assert-PluriBotTrue (-not (Test-Path -LiteralPath $slot)) 'First use seeded the canonical slot with the draft.'

            $responses = Join-Path $fixture.Root 'responses'
            Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action {
                Write-PluriBotRecordedRelease -Folder $responses -Package $script:ReleaseBytes
                & {
                    # Production setup creates the channel. Run its worker synchronously and suppress the Windows toast.
                    function Invoke-PluriBotWindowsToast { param($Message) return $true }
                    function Start-PluriBotUpdateWorker {
                        param($Channel, $BootstrapPath)
                        Assert-PluriBotEqual $BootstrapPath $fixture.Updater 'Setup dispatched the worker for another copy.'
                        Assert-PluriBotEqual (Invoke-PluriBotBackgroundFetch -LaunchId $Channel.LaunchId -CompletionToken $Channel.CompletionToken) 0 'The worker did not complete its channel.'

                        return [pscustomobject]@{ State = 'started'; Process = $null }
                    }
                    try {
                        $notification = Prepare-PluriBotAgentNotification -BootstrapPath $fixture.Updater
                        Assert-PluriBotTrue ($null -ne $script:PluriBotChannel) "The draft did not create a channel: $notification"
                        $result = Read-PluriBotChannelStatus $script:PluriBotChannel
                        Assert-PluriBotTrue ($result['state'] -ceq 'staged' -and $result['staged_release'] -ceq $script:ReleasePair -and -not $result.Contains('current_release')) "The draft's worker did not stage the genuine release at its embedded pair: $($result | ConvertTo-Json -Compress)"
                    }
                    finally {
                        if ($null -ne $script:PluriBotChannel) { Complete-PluriBotLaunchChannel -Channel $script:PluriBotChannel }
                    }
                }
            }
        }
    }
    finally {
        $script:PluriBotSelfPath = $saved.Self
        $script:PluriBotSelfFileName = $saved.FileName
        $script:PluriBotConsole = $saved.Console
        $script:PluriBotExecutingIdentity = $saved.Identity
        $script:PluriBotExecutingEngineSha256 = $saved.Engine
        $script:PluriBotStartup = $saved.Startup
        $script:PluriBotSelectedAgent = $saved.Agent
        $script:PluriBotChannel = $saved.Channel
        $script:PluriBotWorker = $saved.Worker
    }

    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $slot)) 'The worker filled the canonical slot before startup applied the stage.'
    $status = Get-PluriBotLaunchStatus $fixture
    $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -Strict
    Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $after.State) $script:ReleasePair 'The draft did not take the genuine release as its own.'
    Assert-PluriBotEqual $after.MissionSha256 $draft.MissionSha256 'Taking the genuine release replaced the draft mission.'
    Assert-PluriBotTrue ($status.update_pending -and $null -ne $after.State.Update -and $after.State.Update.KeptMission -and $after.State.Update.OfferedMissionHash -ceq $script:ReleaseIdentity.MissionSha256) 'Taking the genuine release did not offer its mission for replacement.'
}

Invoke-PluriBotCase 'releases staging orders the latest release by the pair' {
    $release = { param([int]$Engine, [int]$Mission, [string]$Sha = ('a' * 64)) [pscustomobject]@{ MissionId = 'dlss5'; Version = $Engine; MissionVersion = $Mission; Sha256 = $Sha; PublishedSha256 = $Sha; EngineSha256 = ('e' * 64) } }
    $state = { param($Trust, $Canonical = $null, $Stage = $null) [pscustomobject]@{ Machine = [pscustomobject]@{ Trust = $Trust }; Canonical = $Canonical; Stage = $(if ($null -ne $Stage) { $Stage } else { [pscustomobject]@{ Kind = 'absent'; Reason = $null; Identity = $null } }) } }
    $current = { param($Release, [int]$Engine = 1, [string]$Sha = ('0' * 64), [bool]$Unedited = $false) [pscustomobject]@{ Engine = $Engine; Release = $Release; PublishedSha256 = $Sha; Unedited = $Unedited } }
    $recorded = (New-PluriBotTrustFixture -Whole @{ '1-1' = ('a' * 64) }).Trust
    $higher = (New-PluriBotTrustFixture -Whole @{ '1-1' = ('a' * 64); '1-2' = ('b' * 64) }).Trust
    $engineTwo = (New-PluriBotTrustFixture -Engine @{ 2 = ('e' * 64) }).Trust
    $fresh = (New-PluriBotTrustFixture).Trust
    # First use of an unmarked draft at engine version 1 recorded its own engine for that version.
    $otherEngine = (New-PluriBotTrustFixture -Whole @{ '1-1' = ('a' * 64) } -Engine @{ 1 = ('d' * 64) }).Trust
    $rows = @(
        , @('a mission-only release over its own release', (& $release 1 2 ('b' * 64)), (& $state $recorded), (& $current '1-1'), 'staged', $true)
        , @('an engine-only release over its own release', (& $release 2 1 ('c' * 64)), (& $state $recorded), (& $current '1-1'), 'staged', $true)
        , @('its own release', (& $release 1 1), (& $state $recorded), (& $current '1-1'), 'no-update', $false)
        , @('a release lower in one half than the copy', (& $release 2 1 ('c' * 64)), (& $state $higher), (& $current '1-2'), 'refused', $false)
        , @('a release below the DLSS engine maximum', (& $release 1 3 ('d' * 64)), (& $state $engineTwo), (& $current '1-1'), 'refused', $false)
        , @('a release at the engine of a copy without a verified release', (& $release 1 1), (& $state $fresh), (& $current 'none'), 'staged', $true)
        , @('a release below the engine of a copy without a verified release', (& $release 1 1), (& $state $fresh), (& $current 'none' 2), 'no-update', $false)
        , @('a release whose bytes are the unedited copy''s own', (& $release 1 1), (& $state $fresh), (& $current 'none' 1 ('a' * 64) $true), 'own-release', $true)
        , @('a release the slot already holds', (& $release 1 2 ('b' * 64)), (& $state $higher (& $release 1 2 ('b' * 64))), (& $current '1-1'), 'no-update', $false)
        , @('a recorded release with other bytes', (& $release 1 1 ('f' * 64)), (& $state $recorded), (& $current 'none'), 'integrity-collision', $false)
        , @('a release whose engine version this machine records with another engine', (& $release 1 2 ('b' * 64)), (& $state $otherEngine), (& $current '1-1'), 'integrity-collision', $false)
        , @('a release beside a blocked stage', (& $release 1 2 ('b' * 64)), (& $state $recorded $null ([pscustomobject]@{ Kind = 'blocked'; Reason = 'The stage has a staged file but no metadata.'; Identity = $null })), (& $current '1-1'), 'stage-blocked', $false)
        , @('a release beside an unverified slot at its pair, for a copy without a verified release', (& $release 1 1), (& $state $fresh (& $release 1 1 ('f' * 64))), (& $current 'none'), 'no-update', $true)
        , @('a release behind a trusted stage', (& $release 1 2 ('b' * 64)), (& $state $recorded $null ([pscustomobject]@{ Kind = 'trusted'; Reason = $null; Identity = (& $release 1 3 ('d' * 64)) })), (& $current '1-1'), 'no-update', $false)
    )
    foreach ($row in $rows) {
        if ($row -isnot [array] -or $row.Count -ne 6) { throw 'A decision row is not a sextuple.' }
        $decision = Get-PluriBotStageDecision -Remote $row[1] -State $row[2] -Current $row[3]
        Assert-PluriBotTrue ($decision.Action -ceq $row[4] -and [bool]$decision.RecordTrust -eq $row[5]) "$($row[0]): the decision was $($decision.Action) with RecordTrust $($decision.RecordTrust), not $($row[4]) with $($row[5])."
    }
    $engineCollision = Get-PluriBotStageDecision -Remote (& $release 1 2 ('b' * 64)) -State (& $state $otherEngine) -Current (& $current '1-1')
    Assert-PluriBotTrue ($engineCollision.TrustedSha256 -ceq ('d' * 64) -and $engineCollision.RemoteSha256 -ceq ('e' * 64) -and $engineCollision.Reason.Contains('the engine SHA-256 this machine records for engine version 1')) "An engine collision did not name the recorded and fetched engines: $($engineCollision.Reason)"
    $notice = Get-PluriBotUpdateNotice -Status ([ordered]@{ state = 'failed'; failure_category = 'integrity-collision'; remote_release = '1-2'; trusted_sha256 = ('d' * 64); remote_sha256 = ('e' * 64) })
    Assert-PluriBotTrue ($notice.Contains('for that release or for its engine version') -and $notice.Contains('Recorded SHA-256: ' + ('d' * 64)) -and $notice.Contains('Fetched SHA-256: ' + ('e' * 64))) "The integrity notice does not cover an engine collision: $notice"
    $refused = Get-PluriBotStageDecision -Remote (& $release 2 1 ('c' * 64)) -State (& $state $higher) -Current (& $current '1-2')
    Assert-PluriBotTrue $refused.Reason.Contains('Release v2-1 is lower than mission version 2 of a release this machine has recorded.') "A release lower than a recorded one did not say so: $($refused.Reason)"
    $belowMaximum = Get-PluriBotStageDecision -Remote (& $release 1 3 ('d' * 64)) -State (& $state $engineTwo) -Current (& $current '1-1')
    Assert-PluriBotTrue $belowMaximum.Reason.Contains('Release v1-3 is lower than engine version 2, which this machine has admitted for the DLSS mission.') "A release below the DLSS engine maximum did not say so: $($belowMaximum.Reason)"
    $releaseCollision = Get-PluriBotStageDecision -Remote (& $release 1 1 ('f' * 64)) -State (& $state $recorded) -Current (& $current 'none')
    Assert-PluriBotTrue $releaseCollision.Reason.Contains('Release v1-1 does not match the SHA-256 this machine records for it.') "A recorded release with other bytes did not say so: $($releaseCollision.Reason)"
    $blocked = Get-PluriBotStageDecision -Remote (& $release 1 2 ('b' * 64)) -State (& $state $recorded $null ([pscustomobject]@{ Kind = 'blocked'; Reason = 'The stage has a staged file but no metadata.'; Identity = $null })) -Current (& $current '1-1')
    Assert-PluriBotTrue $blocked.Reason.Contains('The staged update cannot be used: The stage has a staged file but no metadata.') "A blocked stage did not say why: $($blocked.Reason)"
    # A copy applies a release only when it is at least as high in both halves and higher in one; without a verified own release only the
    # engine half counts.
    $ahead = @(
        , @('1-2', '1-1', 1, $true)
        , @('2-1', '1-1', 1, $true)
        , @('2-2', '1-1', 1, $true)
        , @('1-1', '1-1', 1, $false)
        , @('2-1', '1-2', 1, $false)
        , @('1-2', '2-1', 2, $false)
        , @('1-1', 'none', 1, $true)
        , @('2-1', 'none', 1, $true)
        , @('1-9', 'none', 2, $false)
    )
    foreach ($row in $ahead) {
        if ($row -isnot [array] -or $row.Count -ne 4) { throw 'An order row is not a quadruple.' }
        Assert-PluriBotEqual (Test-PluriBotReleaseAhead -Release $row[0] -Own $row[1] -OwnEngine $row[2]) $row[3] "Release $($row[0]) over own release $($row[1]) at engine $($row[2]) was not judged $($row[3])."
    }
    $blocked = Get-PluriBotStageDecision -Remote (& $release 1 2 ('b' * 64)) -State (& $state $recorded $null ([pscustomobject]@{ Kind = 'blocked'; Reason = 'The stage has a staged file but no metadata.'; Identity = $null })) -Current (& $current '1-1')
    Assert-PluriBotTrue $blocked.Reason.Contains('The stage has a staged file but no metadata.') "A blocked stage did not give its reason: $($blocked.Reason)"
}

Invoke-PluriBotCase 'releases an interrupted stage write resumes only from a command this machine trusts' {
    $folder = Join-Path $script:ScratchRoot 'releases-stage'
    $later = ConvertTo-PluriBotUnmarkedBytes (New-PluriBotVersionBytes $script:LaterVersion)
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $folder 'localappdata') -Action {
        $responses = Join-Path $folder 'responses'
        Invoke-PluriBotWithRecordedResponses -RecordedResponsesFolder $responses -Action {
            $current = [pscustomobject]@{ Engine = $script:CandidateVersion; Release = 'none'; PublishedSha256 = ('0' * 64); Unedited = $true }
            $kind = { (Read-PluriBotStageState (Read-PluriBotTrustState).Trust) }
            $command = Get-PluriBotStorePath 'updates\DLSS5-Bot.staged.cmd'
            $record = Get-PluriBotStorePath 'updates\stage.json'
            Write-PluriBotRecordedRelease -Folder $responses -Package $script:ReleaseBytes
            $remote = Get-PluriBotRemoteCandidate
            Assert-PluriBotEqual (Invoke-PluriBotRemoteStaging -Remote $remote -Current $current).State 'staged' 'The first fetch did not stage the release.'
            # A stop after the command and before its record leaves a command the release record proves.
            Remove-Item -LiteralPath $record
            Assert-PluriBotEqual (& $kind).Kind 'interrupted' 'A proven command without its record did not read as an interrupted stage write.'
            $resumed = Invoke-PluriBotRemoteStaging -Remote $remote -Current $current
            Assert-PluriBotTrue ($resumed.State -ceq 'staged' -and (& $kind).Kind -ceq 'trusted') 'The interrupted stage write was not resumed and staged again.'
            # A stop after a new command replaced the previous one, beside the previous record.
            Write-PluriBotRecordedRelease -Folder $responses -Package $later
            $next = Get-PluriBotRemoteCandidate
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:LaterVersion = $next.Sha256 } -History @{}
            [IO.File]::WriteAllBytes($command, $later)
            Assert-PluriBotEqual (& $kind).Kind 'interrupted' 'A proven new command beside the previous record did not read as an interrupted stage write.'
            $resumed = Invoke-PluriBotRemoteStaging -Remote $next -Current $current
            $stage = & $kind
            Assert-PluriBotTrue ($resumed.State -ceq 'staged' -and $stage.Kind -ceq 'trusted' -and $stage.Metadata.Release -ceq (Get-PluriBotPairKey $next)) 'The interrupted replacement was not resumed with the new release staged.'
            # A new command this machine cannot prove, beside the previous record, is kept, and the stage stays blocked.
            $unproven = New-PluriBotProjectVariantBytes -Bytes $later @{ mission_version = ([int]$next.MissionVersion + 5) }
            [IO.File]::WriteAllBytes($command, $unproven)
            $mismatch = & $kind
            Assert-PluriBotTrue ($mismatch.Kind -ceq 'blocked' -and $mismatch.Reason -ceq 'The staged file does not match its metadata.') "An unproven new command beside the previous record did not block: $($mismatch.Kind) $($mismatch.Reason)"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($command)) -Right $unproven) 'The unproven new command was not kept.'
            # A leftover the machine cannot prove is kept, and the stage stays blocked with today's reason.
            Remove-Item -LiteralPath $record
            [IO.File]::WriteAllText($command, "not a release`r`n")
            $blocked = & $kind
            Assert-PluriBotTrue ($blocked.Kind -ceq 'blocked' -and $blocked.Reason -ceq 'The stage has a staged file but no metadata.') "An unproven leftover did not block: $($blocked.Kind) $($blocked.Reason)"
            $failed = Invoke-PluriBotRemoteStaging -Remote $next -Current $current
            Assert-PluriBotTrue ($failed.State -ceq 'failed' -and $failed.Category -ceq 'stage-blocked' -and $failed.Reason.Contains('no metadata')) "A blocked stage did not fail the fetch with its reason: $($failed | ConvertTo-Json -Compress)"
            Assert-PluriBotEqual ([IO.File]::ReadAllText($command)) "not a release`r`n" 'The unproven leftover was not kept.'
            # A stage record a legacy engine wrote is blocked with that reason.
            Remove-Item -LiteralPath $command
            [IO.File]::WriteAllText($record, '{"schema_version":1,"state":"staged","version":67}' + "`r`n")
            $legacy = & $kind
            Assert-PluriBotTrue ($legacy.Kind -ceq 'blocked' -and $legacy.Reason.Contains('written by a legacy version')) "A legacy stage record did not block with its reason: $($legacy.Kind) $($legacy.Reason)"
            # The writer records the release before it replaces the command, so a stop before the stage record leaves a command it proves.
            Remove-Item -LiteralPath $record
            $third = New-PluriBotProjectVariantBytes -Bytes $later @{ mission_version = ([int]$next.MissionVersion + 1) }
            Write-PluriBotRecordedRelease -Folder $responses -Package $third
            $thirdRemote = Get-PluriBotRemoteCandidate
            Assert-PluriBotTrue (-not (Test-PluriBotIdentityTrusted $thirdRemote (Read-PluriBotTrustState).Trust)) 'The third release already has a trust record.'
            $realReplace = ${function:Invoke-PluriBotAtomicReplacement}
            $stopped = & {
                function Invoke-PluriBotAtomicReplacement {
                    param([string]$Path, [byte[]]$Bytes)
                    if ([string]::Equals([IO.Path]::GetFullPath($Path), [IO.Path]::GetFullPath($command), [StringComparison]::OrdinalIgnoreCase)) {
                        Assert-PluriBotTrue (Test-PluriBotIdentityTrusted $thirdRemote (Read-PluriBotTrustState).Trust) 'The writer attempted to replace the command before recording the release.'
                    }
                    if ([string]::Equals([IO.Path]::GetFullPath($Path), [IO.Path]::GetFullPath($record), [StringComparison]::OrdinalIgnoreCase)) { throw [IO.IOException]::new('Injected stop before the stage record.') }
                    & $realReplace -Path $Path -Bytes $Bytes
                }
                try { $null = Invoke-PluriBotRemoteStaging -Remote $thirdRemote -Current $current; return '' }
                catch { return $_.Exception.Message }
            }
            Assert-PluriBotEqual $stopped 'Injected stop before the stage record.' 'The injected stop did not end the stage write.'
            Assert-PluriBotTrue (Test-PluriBotIdentityTrusted $thirdRemote (Read-PluriBotTrustState).Trust) 'The writer did not record the release before the stage record.'
            Assert-PluriBotEqual (& $kind).Kind 'interrupted' 'A stop before the stage record did not leave an interrupted stage write.'
            $resumed = Invoke-PluriBotRemoteStaging -Remote $thirdRemote -Current $current
            Assert-PluriBotTrue ($resumed.State -ceq 'staged' -and (& $kind).Kind -ceq 'trusted') 'The stage write stopped before its record was not resumed.'
        }
    }
}

Invoke-PluriBotCase 'releases a startup resumes an interrupted stage write without recovery commands and reports a blocked stage' {
    $root = Join-Path $script:ScratchRoot 'releases-startup-stage'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
    [IO.File]::WriteAllBytes($packagePath, $script:CandidateBytes)
    $localAppData = Join-Path $root 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force (Join-Path $store 'updates') | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $script:CandidateBytes)
    $next = New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:CandidateIdentity.MissionVersion + 1) }
    $nextIdentity = Get-PluriBotBootstrapIdentity -Bytes $next
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ (Get-PluriBotPairKey $script:CandidateIdentity) = $script:CandidateIdentity.Sha256; (Get-PluriBotPairKey $nextIdentity) = $nextIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $command = Join-Path $store 'updates\DLSS5-Bot.staged.cmd'
    $startup = {
        $priorOut = [Console]::Out
        $output = [IO.StringWriter]::new()
        $savedEngine = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        try {
            [Console]::SetOut($output)
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $null = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { Invoke-PluriBotStartupReconciliation -Path $packagePath -Executing (Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath) }
        }
        finally { [Console]::SetOut($priorOut); $script:PluriBotExecutingEngineSha256 = $savedEngine }

        return $output.ToString()
    }
    # A command a stopped stage write left without its record, proven by its release record, is discarded without recovery commands.
    [IO.File]::WriteAllBytes($command, $next)
    $text = & $startup
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $command) -and -not $text.Contains('Move-Item -LiteralPath')) "The startup did not resume the interrupted stage write quietly: $text"
    # A file it cannot prove is kept, and the startup reports the stage's reason and its recovery commands.
    [IO.File]::WriteAllText($command, "not a release`r`n")
    $text = & $startup
    Assert-PluriBotTrue ($text.Contains('The staged update cannot be used: The stage has a staged file but no metadata.') -and $text.Contains('Move-Item -LiteralPath')) "The startup did not report the blocked stage: $text"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($command)) "not a release`r`n" 'The startup did not keep the unproven stage file.'
}

Invoke-PluriBotCase 'releases the update channel names pairs and a legacy channel is stale' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'releases-channel\localappdata') -Action {
        $sessions = Get-PluriBotStorePath 'sessions'
        $legacyId = 'a' * 32
        $legacy = Join-Path $sessions $legacyId
        New-Item -ItemType Directory -Force $legacy | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $legacy 'lease.lock'), [byte[]]::new(0))
        $legacyStatus = '{"schema_version":1,"launch_id":"' + $legacyId + '","state":"pending","created_at":"' + (Get-PluriBotUtcStamp) + '","current_version":67}' + "`r`n"
        [IO.File]::WriteAllText((Join-Path $legacy 'status.json'), $legacyStatus)
        $bytes = [IO.File]::ReadAllBytes((Join-Path $legacy 'status.json'))
        Assert-PluriBotThrows { $null = ConvertFrom-PluriBotChannelStatus -Bytes $bytes -LaunchId $legacyId } ([FormatException]) 'A legacy channel was read as a current one.' 'The notification channel was written by a legacy launch.'
        Assert-PluriBotEqual (ConvertFrom-PluriBotChannelStatus -Bytes $bytes -LaunchId $legacyId -AllowLegacy)['state'] 'stale' 'A legacy channel was not read as stale.'
        # A new launch's channel names its own release, and its session cleanup removes the stale channel at once, whatever its age.
        $channel = New-PluriBotLaunchChannel -CurrentEngine $script:PluriBotEngineVersion -CurrentRelease $script:ReleasePair
        try { $status = Read-PluriBotChannelStatus $channel }
        finally { $channel.Lease.Dispose() }
        Assert-PluriBotTrue ($status['schema_version'] -eq 2 -and $status['current_release'] -ceq $script:ReleasePair -and $status['current_engine'] -eq $script:PluriBotEngineVersion) "The channel does not name the launch's own release: $($status | ConvertTo-Json -Compress)"
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $legacy)) 'The stale legacy channel was not removed.'
    }
    $staged = [ordered]@{ schema_version = 2; launch_id = ('b' * 32); state = 'staged'; created_at = (Get-PluriBotUtcStamp); current_engine = 1; current_release = '1-1'; completed_at = (Get-PluriBotUtcStamp); staged_release = '1-2'; staged_sha256 = ('c' * 64) }
    $notice = Get-PluriBotUpdateNotice $staged
    Assert-PluriBotTrue $notice.Contains('current release v1-1, staged release v1-2, staged SHA-256 ' + ('c' * 64)) "The staged notice does not name both pairs: $notice"
    $staged.Remove('current_release')
    $notice = Get-PluriBotUpdateNotice $staged
    Assert-PluriBotTrue $notice.Contains('current release engine version 1 (no verified release), staged release v1-2') "The staged notice for a copy without a verified release does not name its engine version: $notice"
    # Only a copy on a local engine is asked before it takes the release.
    foreach ($toast in @($false, $true)) {
        $plain = Get-PluriBotUpdateNotice $staged -Toast:$toast
        $local = Get-PluriBotUpdateNotice $staged -Toast:$toast -LocalEngine
        Assert-PluriBotTrue ($plain.Contains('when convenient to activate it') -and -not $plain.Contains('local engine')) "The staged notice does not say how the release is activated, as a toast ${toast}: $plain"
        Assert-PluriBotTrue ($local.Contains('offers to take it or to keep the local engine') -and -not $local.Contains('activate it')) "The staged notice for a local engine does not mention the choice, as a toast ${toast}: $local"
    }
}

Invoke-PluriBotCase 'releases live check reports the latest release current only for the canonical copy''s own bytes, writing nothing' {
    # The canonical copy in an isolated store runs the live check as its own process against recorded responses: its own release, another
    # release and a refused one, then a game copy and an extra argument, which are refused before anything is read.
    $folder = Join-Path $script:ScratchRoot 'releases-live-check'
    $localAppData = Join-Path $folder 'localappdata'
    $responses = Join-Path $folder 'responses'
    $null = New-PluriBotTestStore $localAppData
    $store = Join-Path $localAppData 'Pluri-Bot'
    $canonical = Join-Path $store 'DLSS5-Bot.cmd'
    [IO.File]::WriteAllBytes($canonical, $script:ReleaseBytes)
    $game = Join-Path $folder 'game'
    $null = New-Item -ItemType Directory -Force $game
    [IO.File]::WriteAllBytes((Join-Path $game 'DLSS5-Bot.cmd'), $script:ReleaseBytes)
    $environment = @{ LOCALAPPDATA = $localAppData; PLURI_BOT_TEST_RECORDED_RESPONSES = $responses }
    $run = { param($Path, [string[]]$Arguments) Invoke-PluriBotPackageProcess -Package $Path -Arguments $Arguments -WorkingDirectory $folder -Environment $environment }
    $listing = { @(Get-ChildItem -LiteralPath $store -Recurse -Force -File | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($store.Length) + ' ' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($_.FullName))).ToLowerInvariant() }) -join "`n" }
    $before = & $listing
    $other = New-PluriBotProjectVariantBytes @{ mission_version = ($script:ReleaseIdentity.MissionVersion + 1) }
    $rows = @(
        , @(@{ Package = $script:ReleaseBytes }, 0, 'current', ('v' + $script:ReleasePair))
        , @(@{ Package = $other }, 1, 'other-release', ('v' + $script:ReleaseIdentity.Version + '-' + ($script:ReleaseIdentity.MissionVersion + 1)))
        , @(@{ Package = $script:ReleaseBytes; Draft = $true }, 1, 'refused', $null)
    )
    foreach ($row in $rows) {
        if ($row -isnot [array] -or $row.Count -ne 4) { throw 'A live check row is not a quadruple.' }
        $arguments = $row[0]
        Write-PluriBotRecordedRelease -Folder $responses @arguments
        $result = & $run $canonical @('--internal-live-check')
        $line = @($result.StandardOutput -split "`r?`n" | Where-Object { $_.StartsWith('{', [StringComparison]::Ordinal) })
        Assert-PluriBotTrue ($result.ExitCode -eq $row[1] -and $line.Count -eq 1) "The live check of a $($row[2]) release exited $($result.ExitCode) without one JSON line: $($result.StandardOutput) $($result.StandardError)"
        $report = $line[0] | ConvertFrom-Json
        Assert-PluriBotTrue ($report.outcome -ceq $row[2] -and $report.tag -ceq $row[3] -and $report.copy_sha256 -ceq $script:ReleaseIdentity.Sha256) "The live check did not report the $($row[2]) release: $($line[0])"
        if ($row[2] -ceq 'refused') { Assert-PluriBotTrue ($report.category -ceq 'parse' -and $report.reason.Contains('is a draft')) "The live check did not give the refusal's reason: $($line[0])" }
        else { Assert-PluriBotEqual $report.release_sha256 ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$arguments.Package)).ToLowerInvariant()) "The live check did not name the release's SHA-256: $($line[0])" }
    }
    foreach ($refused in @(@{ Path = (Join-Path $game 'DLSS5-Bot.cmd'); Arguments = @('--internal-live-check') }, @{ Path = $canonical; Arguments = @('--internal-live-check', 'extra') })) {
        $result = & $run $refused.Path $refused.Arguments
        Assert-PluriBotTrue ($result.ExitCode -eq 2 -and $result.StandardError.Contains('with --internal-live-check and no other argument. Nothing was checked.')) "The live check was not refused for $($refused.Path) $($refused.Arguments -join ' '): $($result.StandardError)"
    }
    Assert-PluriBotEqual (& $listing) $before 'The live check wrote to the store.'
}
