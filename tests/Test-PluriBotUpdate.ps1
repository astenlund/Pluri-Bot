# Loaded by Test-PluriBotEngine.ps1: the cases of updates of a package and their plans, stages, adoption, the what's-changed box, the displayed pair and Take.

Invoke-PluriBotCase 'package update sources must be clean published dlss5 packages' {
    $armed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))
    $plain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'PROJECT.json' = $script:PackageUtf8.GetBytes('{"mission_id":"hello-world","rerun":false}') }))
    Assert-PluriBotTrue (Test-PluriBotCleanPublishedPackage $script:CandidateIdentity) 'The release file was not a clean update source.'
    Assert-PluriBotTrue (-not (Test-PluriBotCleanPublishedPackage $armed)) 'An armed copy was accepted as an update source.'
    Assert-PluriBotTrue (-not (Test-PluriBotCleanPublishedPackage $plain)) 'Another mission was accepted as an update source.'
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    Assert-PluriBotTrue (Test-PluriBotPublishable $armed $trust) 'An armed unedited copy could not fill the slot through its published form.'
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -MissionEdited $true))
    Assert-PluriBotTrue (-not (Test-PluriBotPublishable $edited $trust)) 'A copy marked mission_edited could fill the slot.'
    # A locally assembled, unmarked and unedited package this machine records no release for neither fills the slot nor is promoted into it.
    $draft = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:CandidateIdentity.MissionVersion + 1) })
    Assert-PluriBotTrue ((Test-PluriBotCleanPublishedPackage $draft) -and -not (Test-PluriBotPublishable $draft $trust) -and -not (Test-PluriBotPublishable $draft (New-PluriBotTrustFixture).Trust)) 'An unrecorded draft could fill the slot.'
}

Invoke-PluriBotCase 'package a mission-only release updates an unedited copy whole-file and keeps an edited mission on the same engine' {
    $release = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes)
    # The release declares known mission notes, so the case does not depend on the notes of the candidate's mission.
    $missionOnly = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotProjectVariantBytes @{ mission_version = ([int]$release.MissionVersion + 1); release_notes = @('A mission note for the update.') })
    $from = Get-PluriBotPairKey $release
    $to = Get-PluriBotPairKey $missionOnly
    $trust = (New-PluriBotTrustFixture -Whole @{ $from = $release.Sha256; $to = $missionOnly.Sha256 }).Trust
    $box = {
        param($Identity)
        $saved = $script:PluriBotConsole
        try {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Write-PluriBotChangesBox -Identity $Identity -Path 'C:\Games\X\DLSS5-Bot.cmd'

            return $script:PluriBotConsole.Output -join "`n"
        }
        finally { $script:PluriBotConsole = $saved }
    }
    # An unedited copy takes the release whole-file, and only the mission's notes apply.
    $whole = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $release -Chosen $missionOnly -Trust $trust)
    Assert-PluriBotTrue ($whole.MissionSha256 -ceq $missionOnly.MissionSha256 -and $whole.EngineSha256 -ceq $release.EngineSha256 -and -not $whole.State.MissionEdited -and -not $whole.State.Update.KeptMission -and $whole.State.Update.FromPair -ceq $from) 'An unedited copy did not take the mission-only release whole-file.'
    # A launch reads its own copy strictly, and only a strict reading holds the mission's release notes.
    $text = & $box (Get-PluriBotBootstrapIdentity -Bytes $whole.Bytes -Strict)
    Assert-PluriBotTrue ($text.Contains('Updated from v' + $from + ' to v' + $to + '.') -and -not $text.Contains('Release notes for engine version')) "The box of a whole-file mission-only update is wrong: $text"
    Assert-PluriBotTrue ($text.Contains('Release notes for the dlss5 mission, mission version ' + $missionOnly.MissionVersion + ':') -and $text.Contains('    - A mission note for the update.')) "The box of a whole-file mission-only update did not show the mission's notes: $text"
    # Absorb marks the copy as edited even when its published form stays the same. The next release still replaces the copy whole-file,
    # because the engine decides that by the published hash, which still matches the release this machine records.
    $identical = New-PluriBotIsolatedLaunchFixture -Name 'package-absorb-identical' -NoReleaseRecord
    [IO.File]::WriteAllBytes($identical.Updater, $release.Bytes)
    Add-PluriBotStoreReleaseRecord -MachineDirectory $identical.MachineDirectory -PackagePath $identical.Updater
    $status = Get-PluriBotLaunchStatus $identical
    $accept = Invoke-PluriBotIsolatedLaunch -Fixture $identical -Arguments @('--internal-accept', $status.expect)
    Assert-PluriBotEqual $accept.ExitCode 0 "The release's first-use box could not be accepted: $($accept.StandardOutput) $($accept.StandardError)"
    $folder = Join-Path $identical.Root 'edits'
    New-Item -ItemType Directory -Force $folder | Out-Null
    $name = 'INSTRUCTIONS.cleanup-boundary.md'
    [IO.File]::WriteAllBytes((Join-Path $folder $name), $release.MissionFiles[$name])
    $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $identical -Arguments @('--internal-absorb', $status.expect, $folder)
    Assert-PluriBotEqual $absorb.ExitCode 0 "Absorb of the copy's own mission bytes failed: $($absorb.StandardOutput) $($absorb.StandardError)"
    $absorbed = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($identical.Updater)) -Strict
    Assert-PluriBotEqual $absorbed.PublishedSha256 $release.Sha256 'A byte-identical absorb changed the published form.'
    Assert-PluriBotTrue ($absorbed.State.MissionEdited -and $absorbed.State.ReplacedMissionHash -ceq $release.MissionSha256 -and $absorbed.State.OwnRelease -ceq $from) 'A byte-identical absorb did not record the edit against the verified release.'
    Assert-PluriBotEqual (Get-PluriBotDisplayedPair $absorbed) ($from + "'") 'A byte-identical absorb was not shown with a primed mission.'
    $null = Write-PluriBotStageFixture -MachineDirectory $identical.MachineDirectory -Bytes $missionOnly.Bytes
    $status = Get-PluriBotLaunchStatus $identical
    $taken = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($identical.Updater)) -Strict
    Assert-PluriBotTrue ($status.update_pending -and $taken.PublishedSha256 -ceq $missionOnly.Sha256 -and -not $taken.State.MissionEdited -and -not $taken.State.Update.KeptMission) 'The next launch did not take the mission-only release whole-file after a byte-identical absorb.'
    # An edited copy keeps its mission on the unchanged engine, is offered the release's mission, and is shown no notes.
    $editedFiles = [ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes) -Files $editedFiles -State (New-PluriBotStateLines -MissionEdited $true -ReplacedMissionHash $release.MissionSha256 -OwnRelease $from))
    $kept = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $edited -Chosen $missionOnly -Trust $trust)
    Assert-PluriBotTrue ($kept.MissionSha256 -ceq $edited.MissionSha256 -and $kept.EngineSha256 -ceq $release.EngineSha256 -and $kept.State.MissionEdited -and $kept.State.Update.KeptMission -and $kept.State.Update.OfferedMissionHash -ceq $missionOnly.MissionSha256 -and (Get-PluriBotStateOwnRelease $kept.State) -ceq $to) 'An edited copy did not keep its mission over a mission-only release with the release''s mission offered.'
    $text = & $box $kept
    Assert-PluriBotTrue ($text.Contains('Applied release v' + $to + ' without changing the engine. Your mission was kept. Before the update: v' + $from + "'. Current copy: v" + $from + "'.") -and -not $text.Contains('Release notes for')) "The box of a kept-mission update on an unchanged engine is wrong: $text"
}

Invoke-PluriBotCase 'package update record reports against the acknowledged state' {
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    $local = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))
    $state = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $local -Chosen $script:CandidateIdentity -Trust $trust)).State
    Assert-PluriBotTrue (-not $state.Armed -and $state.Update.FromVersion -eq $script:CandidateVersion -and $state.Update.FromMissionHash -ceq $local.MissionSha256 -and -not $state.Update.ReplacedEdit) 'An unedited update record is wrong.'
    # From v59 an edited DLSS copy keeps its mission, its edit marker and its records, and is offered the release's mission unless it is the
    # one the edit replaced.
    $editedFiles = [ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }
    $editedMission = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $editedFiles)).MissionSha256
    $record = [pscustomobject]@{ Name = 'unit'; Verdict = 'pass'; Role = 'dev'; Mission = $editedMission; Time = '20261111T000000Z'; Machine = '00000000-0000-0000-0000-000000000001'; Location = ('1' * 16); Label = 'BOX|C:\Games\Here' }
    $recordState = ConvertTo-PluriBotStateBody ([pscustomobject]@{ Empty = $false; Armed = $true; MissionEdited = $true; ReplacedMissionHash = $local.MissionSha256; Update = $null; Records = [object[]]@($record) })
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $editedFiles -State $recordState)
    $updated = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $edited -Chosen $script:CandidateIdentity -Trust $trust)
    $state = $updated.State
    Assert-PluriBotTrue ($updated.MissionSha256 -ceq $edited.MissionSha256 -and $state.MissionEdited -and $state.ReplacedMissionHash -ceq $local.MissionSha256 -and -not $state.Armed) 'An edited copy did not keep its mission and edit marker, disarmed.'
    $kept = Get-PluriBotStateRecords $state
    Assert-PluriBotTrue ($kept.Count -eq 1 -and $kept[0].Name -ceq 'unit' -and $kept[0].Mission -ceq $editedMission) 'An engine-only update did not keep the test records of the kept mission.'
    Assert-PluriBotTrue ($state.Update.KeptMission -and -not $state.Update.ReplacedEdit -and $null -eq $state.Update.BackupSha256 -and $state.Update.FromMissionHash -ceq $local.MissionSha256 -and $null -eq $state.Update.OfferedMissionHash) 'An edited copy whose replaced mission is the release''s was offered it, or its record is wrong.'
    $handEdited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](66) }))
    $updated = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $handEdited -Chosen $script:CandidateIdentity -Trust $trust)
    $state = $updated.State
    Assert-PluriBotTrue ($updated.MissionSha256 -ceq $handEdited.MissionSha256 -and $state.MissionEdited -and $null -eq $state.ReplacedMissionHash -and $state.Update.KeptMission -and $null -eq $state.Update.FromMissionHash -and $state.Update.OfferedMissionHash -ceq $script:CandidateIdentity.MissionSha256) 'A hand-edited copy did not keep its mission and get the release''s offered.'
    $pending = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update ([pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $true; BackupSha256 = ('f' * 64) })))
    $state = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $pending -Chosen $script:CandidateIdentity -Trust $trust)).State
    Assert-PluriBotTrue ($state.Update.FromVersion -eq $script:CandidateVersion -and $state.Update.FromSha256 -ceq ('d' * 64) -and $state.Update.ReplacedEdit -and $state.Update.BackupSha256 -ceq ('f' * 64)) 'A second update did not merge into the pending record or dropped the backup hash of its kept .bkp.'
    $pendingUnedited = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update ([pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $false }))
    $editedSince = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes ([byte[]]$pendingUnedited) -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](68) }))
    $state = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $editedSince -Chosen $script:CandidateIdentity -Trust $trust)).State
    Assert-PluriBotTrue ($state.Update.FromSha256 -ceq ('d' * 64) -and $state.Update.KeptMission -and -not $state.Update.ReplacedEdit -and $state.Update.OfferedMissionHash -ceq $script:CandidateIdentity.MissionSha256) 'An edit made since an unedited pending update did not keep its mission against the pending record.'
    # A second engine-only update keeps the pending record's from-fields and takes the newest offer.
    $pendingKept = New-PluriBotStateLines -MissionEdited $true -Update ([pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('e' * 64); ReplacedEdit = $false; BackupSha256 = $null; KeptMission = $true; OfferedMissionHash = ('a' * 64) })
    $keptAgain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](69) }) -State $pendingKept)
    $state = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $keptAgain -Chosen $script:CandidateIdentity -Trust $trust)).State
    Assert-PluriBotTrue ($state.Update.FromVersion -eq $script:CandidateVersion -and $state.Update.FromSha256 -ceq ('e' * 64) -and $state.Update.KeptMission -and $state.Update.OfferedMissionHash -ceq $script:CandidateIdentity.MissionSha256) 'A second engine-only update did not keep the pending from-fields with the newest offer.'
}

Invoke-PluriBotCase 'package engine-only update state keys round trip and refuse other combinations' {
    $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = ('b' * 64); FromSha256 = ('a' * 64); ReplacedEdit = $false; BackupSha256 = $null; KeptMission = $true; OfferedMissionHash = ('c' * 64) }
    $lines = New-PluriBotStateLines -MissionEdited $true -ReplacedMissionHash ('b' * 64) -Update $update
    Assert-PluriBotEqual ($lines -join '|') ('state_schema: 1|armed: false|mission_edited: true|replaced_mission_hash: ' + ('b' * 64) + '|update_from_version: ' + $script:CandidateVersion + '|update_from_mission_hash: ' + ('b' * 64) + '|update_from_sha256: ' + ('a' * 64) + '|update_replaced_edit: false|update_kept_mission: true|update_offered_mission_hash: ' + ('c' * 64)) 'Engine-only state lines changed shape.'
    $read = ConvertFrom-PluriBotStateBody $lines
    Assert-PluriBotTrue ($read.Update.KeptMission -and $read.Update.OfferedMissionHash -ceq ('c' * 64) -and -not $read.Update.ReplacedEdit) 'An engine-only record did not round trip.'
    $noOffer = @($lines | Where-Object { -not $_.StartsWith('update_offered_mission_hash') })
    Assert-PluriBotTrue ((ConvertFrom-PluriBotStateBody $noOffer).Update.KeptMission -and $null -eq (ConvertFrom-PluriBotStateBody $noOffer).Update.OfferedMissionHash) 'An engine-only record without an offer did not read.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @($lines | Where-Object { -not $_.StartsWith('update_kept_mission') }) } ([FormatException]) 'An offer without a kept mission was accepted.' 'update_offered_mission_hash requires update_kept_mission.'
    $replaced = @($noOffer | ForEach-Object { if ($_ -ceq 'update_replaced_edit: false') { 'update_replaced_edit: true'; 'update_backup_sha256: ' + ('d' * 64) } else { $_ } })
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody $replaced } ([FormatException]) 'A kept mission beside a replaced edit was accepted.' 'update_kept_mission cannot come with update_replaced_edit: true.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @($noOffer | ForEach-Object { if ($_ -ceq 'update_kept_mission: true') { 'update_kept_mission: false' } else { $_ } }) } ([FormatException]) 'A false kept-mission key was accepted.' 'update_kept_mission must be true when present.'
}

Invoke-PluriBotCase 'package engine-only plan checks the kept mission with the release engine and ignores a tracked .bkp' {
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true))
    $trackedBackup = [pscustomobject]@{ Tracked = $true; Backup = $false; BackupTracked = $true; State = 'x' }
    $untracked = [pscustomobject]@{ Tracked = $false; Backup = $true; BackupTracked = $false; State = 'x' }
    $savedEngine = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    try {
        # The candidate is the release here, so its own engine reads the kept mission in-process, as an adoption does.
        $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
        $plan = Get-PluriBotCopyUpdatePlan -Local $edited -Gate $trackedBackup -Trust $trust -Chosen $script:CandidateIdentity
        Assert-PluriBotTrue ($plan.EngineOnly -and -not $plan.Skip -and -not $plan.Backup -and $null -ne $plan.Bytes) 'A tracked .bkp blocked an engine-only update, or it planned a .bkp the gate did not ask for.'
        Assert-PluriBotTrue (Get-PluriBotCopyUpdatePlan -Local $edited -Gate $untracked -Trust $trust -Chosen $script:CandidateIdentity).Backup 'An untracked copy got no .bkp of its previous file.'
        $published = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))
        Assert-PluriBotTrue (-not (Get-PluriBotCopyUpdatePlan -Local $published -Gate $untracked -Trust $trust -Chosen $script:CandidateIdentity).EngineOnly) 'An unedited copy was planned engine-only.'
        # A kept mission that fits the copy but makes the updated copy larger than a package may be skips the update instead of failing it.
        $limit = 4MB
        # Base64 and its line breaks grow a file by about 1.37, so the size starts below the limit and approaches it from below.
        $size = [int](($limit - $script:CandidateBytes.Length) * 0.7)
        for ($attempt = 0; $attempt -lt 12; $attempt++) {
            $bigBytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.extra.md' = [byte[]]::new($size) }) -State (New-PluriBotStateLines -MissionEdited $true)
            $gap = ($limit - 100) - $bigBytes.Length
            if ($gap -ge 0 -and $gap -lt 60) { break }
            $size += [int]($gap * 0.72)
        }
        Assert-PluriBotTrue ($bigBytes.Length -le $limit - 100 -and $bigBytes.Length -gt $limit - 160) "The near-limit fixture is $($bigBytes.Length) bytes."
        $big = Get-PluriBotBootstrapIdentity -Bytes $bigBytes
        $plan = Get-PluriBotCopyUpdatePlan -Local $big -Gate $untracked -Trust $trust -Chosen $script:CandidateIdentity
        Assert-PluriBotTrue ($plan.Skip -and $plan.Reason.Contains('cannot be carried into version') -and $plan.Reason.Contains('Bootstrap size is invalid.')) "An updated copy over the size limit did not skip the update for its size: $($plan.Reason)"
    }
    finally { $script:PluriBotExecutingEngineSha256 = $savedEngine }
}

Invoke-PluriBotCase 'package release check runs a newer engine on a scratch copy, and its command refuses what it should' {
    $root = Join-Path $script:ScratchRoot 'package-release-check'
    $later = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLaterVersionBytes)
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true))
    $stricter = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLaterVersionBytes -RefuseAutoApproval)
    $refused = Get-PluriBotBootstrapIdentity -Strict -Bytes (New-PluriBotPackageVariant -Bytes (New-PluriBotProjectVariantBytes @{ approval_mode = 'auto' }) -State (New-PluriBotStateLines -MissionEdited $true))
    $savedEngine = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    try {
        $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
            New-Item -ItemType Directory -Force (Get-PluriBotStorePath) | Out-Null
            $accepted = Invoke-PluriBotReleaseCheck -Bytes (New-PluriBotUpdatedCopyBytes -Local $edited -Chosen $later -Trust $trust) -Chosen $later
            Assert-PluriBotEqual $accepted '' 'The newer engine did not accept a copy carrying its engine and an edited mission.'
            $reason = Invoke-PluriBotReleaseCheck -Bytes (New-PluriBotUpdatedCopyBytes -Local $refused -Chosen $stricter -Trust $trust) -Chosen $stricter
            Assert-PluriBotTrue ($reason.Contains('engine did not accept this copy''s edited mission') -and $reason.Contains('Invalid JSON field: approval_mode')) "The newer engine's refusal did not come back with its reason: $reason"
            # A check that cannot finish is not a pass: with no time allowed, the process is stopped and the check reports it could not check.
            $savedTimeout = $script:PluriBotPackageCheckTimeout
            try {
                $script:PluriBotPackageCheckTimeout = [TimeSpan]::Zero
                $reason = Invoke-PluriBotReleaseCheck -Bytes (New-PluriBotUpdatedCopyBytes -Local $edited -Chosen $later -Trust $trust) -Chosen $later
            }
            finally { $script:PluriBotPackageCheckTimeout = $savedTimeout }
            Assert-PluriBotTrue ($reason.Contains('could not check this copy''s edited mission') -and $reason.Contains('did not finish')) "A check that could not finish did not say so: $reason"
            Assert-PluriBotEqual @(Get-ChildItem -LiteralPath (Get-PluriBotStorePath 'updates') -Force).Count 0 'The check left scratch files in the updates folder.'
            # The command itself, run by this engine: only a copy.cmd in a package-check folder, carrying this engine, is accepted.
            $folder = Join-Path (Get-PluriBotStorePath 'updates') ('package-check-' + ('0' * 32))
            New-Item -ItemType Directory -Force $folder | Out-Null
            $copy = Join-Path $folder 'copy.cmd'
            $priorOut = [Console]::Out
            $output = [IO.StringWriter]::new()
            try {
                [Console]::SetOut($output)
                [IO.File]::WriteAllBytes($copy, [byte[]]$edited.Bytes)
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path $copy) 0 'The check refused a copy carrying its engine.'
                $outside = Join-Path (Get-PluriBotStorePath) 'copy.cmd'
                [IO.File]::WriteAllBytes($outside, [byte[]]$edited.Bytes)
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path $outside) 6 'The check read a file outside a package-check folder.'
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path 'copy.cmd') 6 'The check read a relative path.'
                $other = Join-Path $folder 'other.cmd'
                [IO.File]::WriteAllBytes($other, [byte[]]$edited.Bytes)
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path $other) 6 'The check read a file of another name in a package-check folder.'
                [IO.File]::WriteAllBytes($copy, [byte[]]$later.Bytes)
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path $copy) 6 'The check accepted another engine.'
                [IO.File]::WriteAllBytes($copy, [Text.Encoding]::ASCII.GetBytes("not a package`r`n"))
                Assert-PluriBotEqual (Invoke-PluriBotPackageCheck -Path $copy) 6 'The check accepted a malformed file.'
            }
            finally { [Console]::SetOut($priorOut) }
            $lines = @($output.ToString().Split([string[]]@("`r`n", "`n"), [StringSplitOptions]::RemoveEmptyEntries))
            $path = 'refused: the path is not a package check file in the updates folder.'
            $expected = @('accepted', $path, $path, $path, 'refused: the file does not carry this engine.', 'refused: Bootstrap first line is invalid.')
            Assert-PluriBotEqual ($lines -join '|') (@($expected | ForEach-Object { 'package check: ' + $_ }) -join '|') 'The check did not print the verdict of each file.'
        }
    }
    finally { $script:PluriBotExecutingEngineSha256 = $savedEngine }
}

Invoke-PluriBotCase 'package startup updates an edited copy engine-only once the release engine accepts it, and skips it otherwise' {
    foreach ($kind in @('accepted', 'refused')) {
        $root = Join-Path $script:ScratchRoot ('package-engine-only-' + $kind)
        $game = Join-Path $root 'game'
        New-Item -ItemType Directory -Force $game | Out-Null
        $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
        # The refused copy uses an approval mode that the candidate knows and the staged later engine does not.
        $source = if ($kind -ceq 'accepted') { New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) } else { New-PluriBotProjectVariantBytes @{ approval_mode = 'auto' } }
        $editedBytes = New-PluriBotPackageVariant -Bytes $source -State (New-PluriBotStateLines -MissionEdited $true -ReplacedMissionHash ('e' * 64))
        [IO.File]::WriteAllBytes($packagePath, $editedBytes)
        $edited = Get-PluriBotBootstrapIdentity -Bytes $editedBytes -Strict
        $localAppData = Join-Path $root 'localappdata'
        $store = Join-Path $localAppData 'Pluri-Bot'
        New-Item -ItemType Directory -Force $store | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $script:CandidateBytes)
        Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        $laterBytes = New-PluriBotLaterVersionBytes -RefuseAutoApproval:($kind -ceq 'refused')
        $later = Get-PluriBotBootstrapIdentity -Bytes $laterBytes
        $null = Write-PluriBotStageFixture -MachineDirectory $store -Bytes $laterBytes
        $priorOut = [Console]::Out
        $output = [IO.StringWriter]::new()
        $savedEngine = Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        try {
            [Console]::SetOut($output)
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $result = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
                $local = Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath

                return Invoke-PluriBotStartupReconciliation -Path $packagePath -Executing $local
            }
        }
        finally { [Console]::SetOut($priorOut); $script:PluriBotExecutingEngineSha256 = $savedEngine }
        if ($kind -ceq 'refused') {
            Assert-PluriBotTrue ($output.ToString().Contains('engine did not accept this copy''s edited mission') -and $output.ToString().Contains('Invalid JSON field: approval_mode') -and $output.ToString().Contains('next launch tries again') -and -not $result.Reexecute) "The refused update was not skipped with its reason: $output"
            Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($packagePath)) -Right $editedBytes) 'The skipped copy was changed.'
            continue
        }
        Assert-PluriBotTrue $result.Reexecute "The accepted update did not ask to re-execute: $output"
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
        Assert-PluriBotTrue ($after.Version -eq $script:LaterVersion -and $after.EngineSha256 -ceq $later.EngineSha256 -and $after.MissionSha256 -ceq $edited.MissionSha256) 'The copy did not take the release engine with its own mission.'
        Assert-PluriBotTrue ($after.State.MissionEdited -and $after.State.ReplacedMissionHash -ceq ('e' * 64) -and -not $after.State.Armed -and $after.State.Update.KeptMission -and $after.State.Update.OfferedMissionHash -ceq $later.MissionSha256 -and $after.State.Update.FromSha256 -ceq $edited.Sha256) 'The engine-only record is wrong.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($packagePath + '.bkp')) -Right $editedBytes) 'An untracked copy got no .bkp of its previous file.'
        Assert-PluriBotEqual @(Get-ChildItem -LiteralPath (Join-Path $store 'updates') -Directory -Filter 'package-check-*').Count 0 'The release check left its scratch folder.'
    }
}

Invoke-PluriBotCase 'package update plan keeps edits recoverable' {
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    $clean = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))
    $tracked = [pscustomobject]@{ Tracked = $true; Backup = $false; BackupTracked = $false; State = 'x' }
    $successor = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:CandidateIdentity.MissionVersion + 1) })
    $both = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256; (Get-PluriBotPairKey $successor) = $successor.Sha256 }).Trust
    $plan = Get-PluriBotCopyUpdatePlan -Local $clean -Gate $tracked -Trust $both -Chosen $successor
    Assert-PluriBotTrue (-not $plan.Skip -and -not $plan.EngineOnly -and -not $plan.Backup) "A tracked unedited copy did not plan a whole-file update without a backup: $($plan | ConvertTo-Json -Compress -Depth 2)"
    $pending = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update ([pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $true; BackupSha256 = ('f' * 64) })))
    $untracked = [pscustomobject]@{ Tracked = $false; Backup = $true; BackupTracked = $false; State = 'x' }
    Assert-PluriBotTrue (Get-PluriBotCopyUpdatePlan -Local $pending -Gate $untracked -Trust $trust -Chosen $script:CandidateIdentity).KeepBackup 'A pending replaced edit did not keep its backup.'
    $editedAgain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes ([byte[]](New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update $pending.State.Update))) -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](67) }))
    $plan = Get-PluriBotCopyUpdatePlan -Local $editedAgain -Gate $untracked -Trust $trust -Chosen $script:CandidateIdentity
    Assert-PluriBotTrue ($plan.Skip -and $plan.Reason.Contains('acknowledge')) 'An edit made while a replaced edit was pending could be overwritten without a backup.'
}

Invoke-PluriBotCase 'package what''s-changed box shows its record and the release notes of each half that changed' {
    $saved = $script:PluriBotConsole
    $savedNotes = $script:PluriBotReleaseNotesByVersion
    $game = Join-Path $script:ScratchRoot 'package-box-notes'
    New-Item -ItemType Directory -Force $game | Out-Null
    $path = Join-Path $game 'DLSS5-Bot.cmd'
    $localPackage = New-PluriBotLocalEngineBytes -Bytes $script:CandidateBytes
    [IO.File]::WriteAllBytes((Get-PluriBotEngineBackupPath $path), $localPackage)
    # Known notes for each half, so the case does not depend on the notes a release declares.
    $project = $script:PackageUtf8.GetString($script:CandidateIdentity.MissionFiles['PROJECT.json']) | ConvertFrom-Json -AsHashtable
    $project['release_notes'] = @('A mission note for the box.')
    # The mission is one version above the candidate's, so the box's two pairs differ whatever the candidate's mission version is.
    $project['mission_version'] = [int]$script:CandidateIdentity.MissionVersion + 1
    $raisedMission = [ordered]@{ 'PROJECT.json' = $script:PackageUtf8.GetBytes(($project | ConvertTo-Json -Compress -Depth 32) + $script:PackageNewline) }
    try {
        # The notes table is keyed by engine version, and an integer in square brackets would select an entry by position, so the case
        # replaces the whole table with one entry under the key of the engine version under test.
        $script:PluriBotReleaseNotesByVersion = [ordered]@{ ([int]$script:PluriBotEngineVersion) = [string[]]@('An engine note for the box.') }
        # The update was a whole-file Take over a local engine, as its record of the engine backup says, so it replaced no mission edit, and
        # the previous published mission differs. FromPair primes only the engine half: the copy before the update ran a local engine on an
        # unedited mission.
        $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromPair = ([string]$script:CandidateVersion + "'-" + [string]$script:CandidateIdentity.MissionVersion); FromMissionHash = ('e' * 64); FromSha256 = ('d' * 64); ReplacedEdit = $false; BackupSha256 = $null; EngineBackupSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($localPackage)) }
        $identity = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateDevBytes -Files $raisedMission -State (New-PluriBotStateLines -Update $update)) -Strict
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotChangesBox -Identity $identity -Path $path
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue $text.Contains('Updated from v' + $update.FromPair + ' to v' + [string]$script:CandidateVersion + "'-" + [string]$identity.MissionVersion + '.') "The box did not name both pairs: $text"
        Assert-PluriBotTrue $text.Contains('The local package this update replaced is kept as ' + (Get-PluriBotEngineBackupPath $path) + '.') "The box did not name the engine backup that holds the local package: $text"
        Assert-PluriBotTrue $text.Contains('THE MISSION CHANGED') 'A changed mission was not called out.'
        Assert-PluriBotTrue (-not $text.Contains('A local mission edit was replaced') -and -not $text.Contains($path + '.bkp')) "The box reported a replaced mission edit that the update did not make: $text"
        Assert-PluriBotTrue ($text.Contains('Release notes for engine version ' + $script:PluriBotEngineVersion + ':') -and $text.Contains('    - An engine note for the box.')) "The engine's notes were not shown: $text"
        Assert-PluriBotTrue ($text.Contains('Release notes for the dlss5 mission, mission version ' + $identity.MissionVersion + ':') -and $text.Contains('    - A mission note for the box.')) "The mission's notes were not shown: $text"
        # The whole box, so a line that a real Take does not produce fails the case even when the checks above hold.
        $expected = @(
            '',
            "What's changed",
            ('  Updated from v' + $update.FromPair + ' to v' + [string]$script:CandidateVersion + "'-" + [string]$identity.MissionVersion + '.'),
            ('  The local package this update replaced is kept as ' + (Get-PluriBotEngineBackupPath $path) + '.'),
            '  THE MISSION CHANGED. Review it before arming.',
            ('  Release notes for engine version ' + $script:PluriBotEngineVersion + ':'),
            '    - An engine note for the box.',
            ('  Release notes for the dlss5 mission, mission version ' + $identity.MissionVersion + ':'),
            '    - A mission note for the box.')
        Assert-PluriBotEqual $text ($expected -join "`n") 'The box of a whole-file Take over a local engine printed other lines.'
        # An engine backup that no longer holds the local package is not named.
        [IO.File]::WriteAllBytes((Get-PluriBotEngineBackupPath $path), $script:CandidateBytes)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotChangesBox -Identity $identity -Path $path
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue (-not $text.Contains('The local package this update replaced')) "The box named an engine backup that no longer holds the local package: $text"
        # The box suppresses both sets of notes when the previous engine is unmarked and the engine version and mission hash match.
        $same = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromPair = ([string]$script:CandidateVersion + '-' + [string]$identity.MissionVersion); FromMissionHash = $identity.MissionSha256; FromSha256 = ('d' * 64); ReplacedEdit = $false; BackupSha256 = $null }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotChangesBox -Identity (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateDevBytes -Files $raisedMission -State (New-PluriBotStateLines -Update $same)) -Strict) -Path $path
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains('The mission did not change.') -and -not $text.Contains('Release notes for')) "Notes of an unchanged half were shown: $text"
    }
    finally { $script:PluriBotConsole = $saved; $script:PluriBotReleaseNotesByVersion = $savedNotes }
}

Invoke-PluriBotCase 'package the displayed pair primes a marked engine and an edited mission, and shows ? for a mission without a version' {
    $engine = [string]$script:CandidateVersion
    $mission = [string]$script:CandidateIdentity.MissionVersion
    $edited = New-PluriBotStateLines -MissionEdited $true
    $plain = ConvertTo-PluriBotUnmarkedBytes (New-PluriBotPlainPackageBytes)
    $rows = @(
        , @('a release', (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes), ($engine + '-' + $mission))
        , @('a dev build', $script:CandidateDevBytes, ($engine + "'-" + $mission))
        , @('a local build', (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes 'local'), ($engine + "'-" + $mission))
        , @('an edited release', (New-PluriBotPackageVariant -Bytes (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes) -State $edited), ($engine + '-' + $mission + "'"))
        , @('an edited dev build', (New-PluriBotPackageVariant -Bytes $script:CandidateDevBytes -State $edited), ($engine + "'-" + $mission + "'"))
        , @('a mission without a version', $plain, ($engine + '-?'))
        , @('an edited mission without a version on a local build', (New-PluriBotPackageVariant -Bytes (ConvertTo-PluriBotUnmarkedBytes $plain 'local') -State $edited), ($engine + "'-?'"))
    )
    foreach ($row in $rows) {
        if ($row -isnot [array] -or $row.Count -ne 3) { throw 'A display row is not a triple.' }
        Assert-PluriBotEqual (Get-PluriBotDisplayedPair (Get-PluriBotBootstrapIdentity -Bytes $row[1])) $row[2] "$($row[0]) was not shown as v$($row[2])."
    }
    # The menu header shows the pair.
    $game = Join-Path $script:ScratchRoot 'package-display-header'
    New-Item -ItemType Directory -Force $game | Out-Null
    $saved = $script:PluriBotConsole
    try {
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotHeader -Identity (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateDevBytes -State $edited)) -Path (Join-Path $game 'DLSS5-Bot.cmd')
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue $text.Contains(' package v' + $engine + "'-" + $mission + "', mission dlss5") "The header did not show the pair: $text"
    }
    finally { $script:PluriBotConsole = $saved }
}

Invoke-PluriBotCase 'package re-execution handoff is one-use and strict' {
    $saved = @{ ARGS = $env:PLURI_BOT_REEXEC_ARGS; PROMPT = $env:PLURI_BOT_REEXEC_PROMPT }
    try {
        $env:PLURI_BOT_REEXEC_ARGS = ConvertTo-PluriBotReexecArguments @('--internal-status', 'a b & c')
        $tokens = Read-PluriBotReexecHandoff -Tokens @() -Child $true
        Assert-PluriBotEqual ($tokens -join '|') '--internal-status|a b & c' 'Carried arguments changed.'
        Assert-PluriBotEqual ([string]$env:PLURI_BOT_REEXEC_ARGS) '' 'The handoff was not cleared on read.'
        $env:PLURI_BOT_REEXEC_PROMPT = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('a task'))
        Assert-PluriBotEqual ((Read-PluriBotReexecHandoff -Tokens @() -Child $true) -join '|') 'a task' 'A task handoff was not accepted.'
        $env:PLURI_BOT_REEXEC_PROMPT = ''
        $tokens = Read-PluriBotReexecHandoff -Tokens @() -Child $true
        Assert-PluriBotEqual $tokens.Count 0 'An empty task handoff did not read as no arguments.'
        # A legacy parent's handoff names are no longer read, so outside the re-execution guard they are neither refused nor carried.
        $env:DLSS5_REEXEC_ARGS = ConvertTo-PluriBotReexecArguments @('legacy')
        $env:DLSS5_REEXEC_PROMPT = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('legacy task'))
        try {
            $tokens = Read-PluriBotReexecHandoff -Tokens @() -Child $false
            Assert-PluriBotEqual $tokens.Count 0 'A legacy parent''s handoff was read.'
        }
        finally { $env:DLSS5_REEXEC_ARGS = $null; $env:DLSS5_REEXEC_PROMPT = $null }
        $env:PLURI_BOT_REEXEC_ARGS = ConvertTo-PluriBotReexecArguments @('x')
        $env:PLURI_BOT_REEXEC_PROMPT = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('task'))
        Assert-PluriBotThrows { Read-PluriBotReexecHandoff -Tokens @() -Child $true } ([ArgumentException]) 'Both handoffs together were accepted.' 'Invalid re-execution handoff.'
        $env:PLURI_BOT_REEXEC_ARGS = ConvertTo-PluriBotReexecArguments @('x')
        Assert-PluriBotThrows { Read-PluriBotReexecHandoff -Tokens @('real') -Child $true } ([ArgumentException]) 'A handoff beside real arguments was accepted.' 'Invalid re-execution handoff.'
        $env:PLURI_BOT_REEXEC_ARGS = ConvertTo-PluriBotReexecArguments @('x')
        Assert-PluriBotThrows { Read-PluriBotReexecHandoff -Tokens @() -Child $false } ([ArgumentException]) 'A handoff outside the re-execution guard was accepted.' 'Invalid re-execution handoff.'
    }
    finally { $env:PLURI_BOT_REEXEC_ARGS = $saved.ARGS; $env:PLURI_BOT_REEXEC_PROMPT = $saved.PROMPT }
}

Invoke-PluriBotCase 'package a blocked stage says why before its recovery commands' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'package-stage-reason\localappdata') -Action {
        $updates = Get-PluriBotStorePath 'updates'
        New-Item -ItemType Directory -Force $updates | Out-Null
        $staged = Join-Path $updates 'DLSS5-Bot.staged.cmd'
        # A published DLSS package this machine records no release for is no more proven than a file that is not a package.
        [IO.File]::WriteAllBytes($staged, (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes))
        $unrecorded = Read-PluriBotStageState (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ($unrecorded.Kind -ceq 'blocked' -and $unrecorded.Reason -ceq 'The stage has a staged file but no metadata.') "An unrecorded release staged without metadata did not read as blocked: $($unrecorded.Kind) $($unrecorded.Reason)"
        [IO.File]::WriteAllText($staged, "staged`r`n")
        $stage = Read-PluriBotStageState (Read-PluriBotTrustState).Trust
        Assert-PluriBotTrue ($stage.Kind -ceq 'blocked' -and $stage.Reason -ceq 'The stage has a staged file but no metadata.') "A staged file without metadata did not read as blocked: $($stage.Kind) $($stage.Reason)"
        foreach ($reason in @($stage.Reason, $null)) {
            $writer = [IO.StringWriter]::new()
            $prior = [Console]::Out
            try {
                [Console]::SetOut($writer)
                Show-PluriBotStageRecovery -Reason $reason
            }
            finally { [Console]::SetOut($prior) }
            $output = $writer.ToString()
            Assert-PluriBotTrue $output.Contains('Move-Item -LiteralPath') "The recovery commands were not printed: $output"
            $expected = $null -ne $reason
            Assert-PluriBotEqual $output.StartsWith('The staged update cannot be used: The stage has a staged file but no metadata.' + [Environment]::NewLine, [StringComparison]::Ordinal) $expected "The stage reason was not printed exactly when there is one: $output"
        }
    }
}

Invoke-PluriBotCase 'package stages and adopts a later version that reads the state this version wrote' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-later-version'
    $status = Get-PluriBotLaunchStatus $fixture
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect))
    $later = New-PluriBotLaterVersionBytes
    $laterIdentity = Write-PluriBotStageFixture -MachineDirectory $fixture.MachineDirectory -Bytes $later
    $child = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotEqual ([int]$child.version) $script:LaterVersion 'The later version was not adopted, or the re-executed child did not carry --internal-status.'
    Assert-PluriBotTrue ($child.update_pending -and -not $child.armed) 'The later version did not read the update record this version wrote.'
    $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    Assert-PluriBotTrue ($after.State.Update.FromVersion -eq $script:CandidateVersion -and $after.State.Update.FromMissionHash -ceq $script:CandidateIdentity.MissionSha256 -and -not $after.State.Update.ReplacedEdit) 'The update record is wrong.'
    $engine = Get-PluriBotTrustMap (Read-PluriBotNotesFile -Path (Join-Path $fixture.MachineDirectory 'engine\ENGINE.md') -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker)
    Assert-PluriBotEqual $engine.EngineEntries[[int]$script:LaterVersion] $laterIdentity.EngineSha256 'The later version did not derive its own engine entry.'
    Assert-PluriBotTrue $engine.MissionEngines['dlss5'].Contains([int]$script:LaterVersion) 'The later version did not join the DLSS engine history.'
}

Invoke-PluriBotCase 'package real Git gate refuses a modified tracked copy without engine trust and notices the .bkp becoming tracked' {
    $fixture = New-PluriBotGitFixture 'package-tracked-backup'
    [IO.File]::WriteAllBytes($fixture.Updater, $script:CandidateBytes)
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track package')
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)))
    $untrusted = Join-Path $fixture.Root 'LocalAppDataUntrusted'
    Write-PluriBotMachineTrustFixture -MachineDirectory (Join-Path $untrusted 'Pluri-Bot') -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }
    Invoke-PluriBotWithLocalAppData -Path $untrusted -Action {
        $local = Read-PluriBotInstalledBootstrap -Path $fixture.Updater -GamePath
        Assert-PluriBotThrows { $null = Get-PluriBotUpdaterGitGate -Local $local -Trust (Read-PluriBotTrustState).Trust } ([IO.InvalidDataException]) 'A modified tracked copy without engine trust passed the gate.' 'Updater Git state blocks replacement:  M Game/DLSS5-Bot.cmd'
    }
    $trusted = Join-Path $fixture.Root 'LocalAppData'
    Write-PluriBotMachineTrustFixture -MachineDirectory (Join-Path $trusted 'Pluri-Bot') -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $result = Invoke-PluriBotWithLocalAppData -Path $trusted -Action {
        $trust = (Read-PluriBotTrustState).Trust
        $local = Read-PluriBotInstalledBootstrap -Path $fixture.Updater -GamePath
        $before = Get-PluriBotUpdaterGitGate -Local $local -Trust $trust
        [IO.File]::WriteAllText($fixture.Backup, "an older copy`r`n")
        [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd.bkp')
        [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track backup')
        $after = Get-PluriBotUpdaterGitGate -Local $local -Trust $trust

        return [pscustomobject]@{ Before = $before; After = $after }
    }
    Assert-PluriBotTrue ($result.Before.Tracked -and -not $result.Before.BackupTracked -and $result.After.BackupTracked) 'The gate did not report the .bkp tracking.'
    Assert-PluriBotTrue ($result.Before.State -cne $result.After.State) 'A .bkp becoming tracked left the gate state unchanged.'
}

Invoke-PluriBotCase 'package update never rewrites the .bkp that a pending replaced edit owns' {
    $kept = [Text.Encoding]::ASCII.GetBytes("the replaced edit`r`n")
    $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $true; BackupSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($kept)) }
    foreach ($backupState in @('kept', 'changed', 'missing')) {
        $root = Join-Path $script:ScratchRoot ('package-keep-backup-' + $backupState)
        $game = Join-Path $root 'game'
        New-Item -ItemType Directory -Force $game | Out-Null
        $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
        $backupPath = $packagePath + '.bkp'
        [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update $update)))
        $backupBytes = switch ($backupState) { 'kept' { $kept } 'changed' { [Text.Encoding]::ASCII.GetBytes("something else`r`n") } default { $null } }
        if ($null -ne $backupBytes) { [IO.File]::WriteAllBytes($backupPath, $backupBytes) }
        Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
            $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
            $local = Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath
            $plan = Get-PluriBotCopyUpdatePlan -Local $local -Gate ([pscustomobject]@{ Tracked = $false; Backup = $true; BackupTracked = $false; State = 'x' }) -Trust $trust -Chosen $script:CandidateIdentity
            Assert-PluriBotTrue ($plan.Backup -and $plan.KeepBackup) 'A pending replaced edit did not plan to keep its backup.'
            # From v52 a game copy is written only under its folder's single-instance guard, as reconciliation and adoption take it.
            $guard = if ($null -ne (Get-Command Enter-PluriBotFolderGuard -ErrorAction SilentlyContinue)) { Enter-PluriBotFolderGuard -Path $packagePath -Operation 'update' } else { $null }
            $lock = Enter-PluriBotBootstrapLock
            try { $null = Invoke-PluriBotGameCopyUpdate -Path $packagePath -Local $local -Chosen $script:CandidateIdentity -Plan $plan -Trust $trust }
            finally {
                Exit-PluriBotBootstrapLock $lock
                if ($null -ne $guard) { Exit-PluriBotFolderGuard $guard }
            }
        }
        if ($null -ne $backupBytes) { Assert-PluriBotTrue ([Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes($backupPath), [byte[]]$backupBytes)) 'The .bkp a pending replaced edit owns was rewritten.' }
        else { Assert-PluriBotTrue (-not (Test-Path -LiteralPath $backupPath)) 'A missing .bkp was recreated from a copy that does not hold the replaced edit.' }
        $saved = $script:PluriBotConsole
        try {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Write-PluriBotChangesBox -Identity (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath))) -Path $packagePath
            $text = $script:PluriBotConsole.Output -join "`n"
        }
        finally { $script:PluriBotConsole = $saved }
        $claim = switch ($backupState) {
            'kept' { 'is kept as ' + $backupPath + '.' }
            'changed' { $backupPath + ' has changed since the update and no longer holds the previous file, so the edit survives only where you saved or committed it yourself' }
            default { 'is no longer there, so the edit survives only where you saved or committed it yourself' }
        }
        if ($backupState -cne 'kept') { Assert-PluriBotTrue (-not $text.Contains('is kept as')) 'The box named a .bkp that does not hold the replaced edit.' }
        Assert-PluriBotTrue (-not $text.Contains('Git history')) 'The box pointed to Git history, which need not hold the replaced edit.'
        Assert-PluriBotTrue $text.Contains($claim) "The box did not say where the replaced edit is: $text"
    }
}

Invoke-PluriBotCase 'package adoption refuses the shared slot as its target' {
    $localAppData = Join-Path (Join-Path $script:ScratchRoot 'package-adopt-slot') 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force $store | Out-Null
    $slot = Join-Path $store 'DLSS5-Bot.cmd'
    # A local engine is adopted into a game copy only, so the slot stays the published release whatever the candidate.
    [IO.File]::WriteAllBytes($slot, $script:CandidateBytes)
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $localBytes = New-PluriBotLocalEngineBytes $script:CandidateBytes
    $candidatePath = Join-Path $store 'DLSS5-Bot.candidate.cmd'
    [IO.File]::WriteAllBytes($candidatePath, $localBytes)
    $hash = (Get-PluriBotBootstrapIdentity -Bytes $localBytes).Sha256
    $priorOut = [Console]::Out
    $priorError = [Console]::Error
    $output = [IO.StringWriter]::new()
    $errors = [IO.StringWriter]::new()
    try {
        [Console]::SetOut($output)
        [Console]::SetError($errors)
        $code = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { Invoke-PluriBotBootstrapAdoption -CandidatePath $candidatePath -TargetPath $slot -ExpectedHash $hash }
        $trust = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { (Read-PluriBotTrustState).Trust }
    }
    finally {
        [Console]::SetOut($priorOut)
        [Console]::SetError($priorError)
    }
    Assert-PluriBotTrue ($code -eq 6 -and $errors.ToString().Contains('A local engine is adopted into a game copy only')) "Adoption into the slot was not refused with its reason: $code $output $errors"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($slot)) -Right $script:CandidateBytes) 'A refused slot adoption changed the slot.'
    Assert-PluriBotEqual $trust.LocalEngines.Count 0 'A refused slot adoption wrote a local engine record.'
}

Invoke-PluriBotCase 'package a skipped game-copy update still promotes the slot from a newer stage' {
    $kept = [Text.Encoding]::ASCII.GetBytes("the replaced edit`r`n")
    $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $true; BackupSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($kept)) }
    $root = Join-Path $script:ScratchRoot 'package-skip-promotes-slot'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
    $editedBytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -Update $update)
    [IO.File]::WriteAllBytes($packagePath, $editedBytes)
    [IO.File]::WriteAllBytes($packagePath + '.bkp', $kept)
    $localAppData = Join-Path $root 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force $store | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $script:CandidateBytes)
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $laterBytes = New-PluriBotLaterVersionBytes
    $null = Write-PluriBotStageFixture -MachineDirectory $store -Bytes $laterBytes
    $priorOut = [Console]::Out
    $output = [IO.StringWriter]::new()
    try {
        [Console]::SetOut($output)
        $result = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
            $local = Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath

            return Invoke-PluriBotStartupReconciliation -Path $packagePath -Executing $local
        }
    }
    finally { [Console]::SetOut($priorOut) }
    Assert-PluriBotTrue ($output.ToString().Contains('This copy was edited after an update that replaced an earlier edit') -and -not $result.Reexecute) "The game-copy update was not skipped: $output"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($packagePath)) -Right $editedBytes) 'The skipped game copy was changed.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $store 'DLSS5-Bot.cmd'))) -Right $laterBytes) 'The slot was not promoted from the newer trusted stage.'
}

Invoke-PluriBotCase 'package a skipped update refuses with the full admission remedy' {
    $kept = [Text.Encoding]::ASCII.GetBytes("the replaced edit`r`n")
    $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $true; BackupSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($kept)) }
    $root = Join-Path $script:ScratchRoot 'package-skip-admission'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
    # A copy edited again under a pending replaced-edit record, on a machine whose trust records already reach a newer version.
    [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -Update $update)))
    [IO.File]::WriteAllBytes($packagePath + '.bkp', $kept)
    $laterBytes = New-PluriBotLaterVersionBytes
    $localAppData = Join-Path $root 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    New-Item -ItemType Directory -Force $store | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $laterBytes)
    $laterIdentity = Get-PluriBotBootstrapIdentity -Bytes $laterBytes
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:LaterVersion = $laterIdentity.Sha256 } -Engine @{ $script:LaterVersion = $laterIdentity.EngineSha256 }
    $message = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
        $local = Read-PluriBotInstalledBootstrap -Path $packagePath -GamePath
        try { $null = Invoke-PluriBotStartupReconciliation -Path $packagePath -Executing $local; return '' }
        catch [IO.InvalidDataException] { return $_.Exception.Message }
    }
    Assert-PluriBotTrue $message.Contains('This copy was edited after an update that replaced an earlier edit') "The skipped update did not refuse with its reason: $message"
    Assert-PluriBotTrue $message.Contains('older than this machine''s trust records') "The skipped update did not give the full admission remedy: $message"
}

Invoke-PluriBotCase 'package box offers the release''s mission after an engine-only update, and Take keeps the edit as the .bkp' {
    $edit = [ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }
    $offered = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $false; BackupSha256 = $null; KeptMission = $true; OfferedMissionHash = $script:CandidateIdentity.MissionSha256 }
    # The update left a local engine, so the engine changed at the same engine version, and its record names the engine backup.
    $game = Join-Path $script:ScratchRoot 'package-box-engine-only'
    New-Item -ItemType Directory -Force $game | Out-Null
    $path = Join-Path $game 'DLSS5-Bot.cmd'
    $localPackage = New-PluriBotLocalEngineBytes -Bytes $script:CandidateBytes
    [IO.File]::WriteAllBytes((Get-PluriBotEngineBackupPath $path), $localPackage)
    # FromPair primes both halves: the copy before the update ran a local engine and held the edited mission the update kept. The
    # what's-changed case primes only the engine half, because its copy's mission was unedited.
    $quiet = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromPair = ([string]$script:CandidateVersion + "'-1'"); FromMissionHash = ('e' * 64); FromSha256 = ('d' * 64); ReplacedEdit = $false; BackupSha256 = $null; KeptMission = $true; OfferedMissionHash = $null; EngineBackupSha256 = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($localPackage)) }
    # Known notes for each half: the engine changed, so the box shows the engine's notes, and the kept mission is the user's own, so the
    # box never shows its notes.
    $project = $script:PackageUtf8.GetString($script:CandidateIdentity.MissionFiles['PROJECT.json']) | ConvertFrom-Json -AsHashtable
    $project['release_notes'] = @('A kept mission note the box must not show.')
    $editWithNotes = [ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65); 'PROJECT.json' = $script:PackageUtf8.GetBytes(($project | ConvertTo-Json -Compress -Depth 32) + $script:PackageNewline) }
    $saved = @{ Console = $script:PluriBotConsole; Notes = $script:PluriBotReleaseNotesByVersion }
    try {
        $script:PluriBotReleaseNotesByVersion = [ordered]@{ ([int]$script:PluriBotEngineVersion) = [string[]]@('An engine note for the box.') }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotChangesBox -Identity (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $editWithNotes -State (New-PluriBotStateLines -MissionEdited $true -ReplacedMissionHash ('e' * 64) -Update $quiet))) -Path $path
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains('Updated the engine from v' + $quiet.FromPair + ' to ') -and $text.Contains('Your edited mission was kept.') -and $text.Contains('The release did not change the mission your edit replaced.') -and -not $text.Contains('THE MISSION CHANGED')) "The box did not describe an engine-only update without an offer: $text"
        Assert-PluriBotTrue $text.Contains('The local package this update replaced is kept as ' + (Get-PluriBotEngineBackupPath $path) + '.') "The box did not name the engine backup that holds the local package: $text"
        Assert-PluriBotTrue ($text.Contains('  Release notes for engine version ' + $script:PluriBotEngineVersion + ':') -and $text.Contains('    - An engine note for the box.')) "The box did not show the changed engine's notes: $text"
        Assert-PluriBotTrue (-not $text.Contains('Release notes for the dlss5 mission') -and -not $text.Contains('A kept mission note the box must not show.')) "The box showed the notes of the kept mission: $text"
    }
    finally { $script:PluriBotConsole = $saved.Console; $script:PluriBotReleaseNotesByVersion = $saved.Notes }
    $bytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $edit -State (New-PluriBotStateLines -MissionEdited $true -Update $offered)
    $result = Invoke-PluriBotPackageInteraction -Name 'package-take-mission' -Bytes $bytes -Action {
        param($PackagePath, $Game)
        $slot = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
        # With no shared copy holding the offered mission, Take refuses and changes nothing.
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('m', 'Enter', 'q', 'Enter')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $refusal = $script:PluriBotConsole.Output -join "`n"
        $unchanged = Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $bytes
        [IO.File]::WriteAllBytes($slot, $script:CandidateBytes)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('m', 'Enter', 'q', 'Enter')
        $null = Invoke-PluriBotMenu -Path $PackagePath

        return [pscustomobject]@{ Refusal = $refusal; Unchanged = $unchanged; Text = ($script:PluriBotConsole.Output -join "`n"); After = [IO.File]::ReadAllBytes($PackagePath); Backup = [IO.File]::ReadAllBytes($PackagePath + '.bkp'); Path = $PackagePath }
    }
    Assert-PluriBotTrue ($result.Refusal.Contains('Take the release''s mission') -and $result.Refusal.Contains('the mission your edit replaced is not known')) "The box did not offer the release's mission with an unknown replaced mission: $($result.Refusal)"
    Assert-PluriBotTrue ($result.Refusal.Contains('not available from the shared AppData copy any more') -and $result.Unchanged) "Take without the offered mission in the shared copy did not refuse, or changed the copy: $($result.Refusal)"
    $after = Get-PluriBotBootstrapIdentity -Bytes $result.After -Strict
    Assert-PluriBotTrue ($after.PublishedSha256 -ceq $script:CandidateIdentity.Sha256 -and -not $after.State.MissionEdited -and $null -eq $after.State.Update -and -not $after.State.Armed -and (Get-PluriBotStateRecords $after.State).Count -eq 0) 'Take did not leave the published form, disarmed, without a record.'
    Assert-PluriBotTrue ((Test-PluriBotByteEquality -Left $result.Backup -Right $bytes) -and $result.Text.Contains('Took the release''s mission')) "Take did not keep the edited file as the .bkp: $($result.Text)"
}

Invoke-PluriBotCase 'package Take refuses when Git tracks the .bkp of an untracked copy' {
    $fixture = New-PluriBotGitFixture 'package-take-tracked-backup'
    $offered = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $false; BackupSha256 = $null; KeptMission = $true; OfferedMissionHash = $script:CandidateIdentity.MissionSha256 }
    $bytes = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true -Update $offered)
    $backup = [Text.Encoding]::ASCII.GetBytes("a committed backup`r`n")
    [IO.File]::WriteAllBytes($fixture.Backup, $backup)
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd.bkp')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track only the backup')
    [IO.File]::WriteAllBytes($fixture.Updater, $bytes)
    $localAppData = Join-Path $fixture.Root 'LocalAppData'
    $store = Join-Path $localAppData 'Pluri-Bot'
    Write-PluriBotMachineTrustFixture -MachineDirectory $store -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    [IO.File]::WriteAllBytes((Join-Path $store 'DLSS5-Bot.cmd'), $script:CandidateBytes)
    $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Engine = (Get-Variable -Name PluriBotExecutingEngineSha256 -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    try {
        $message = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
            $script:PluriBotExecutingEngineSha256 = $script:CandidateIdentity.EngineSha256
            $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes $bytes -Strict
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
            try { Invoke-PluriBotTakeReleaseMission -Path $fixture.Updater -ExpectMission $script:PluriBotExecutingIdentity.MissionSha256 -Offered $script:CandidateIdentity.MissionSha256; return '' }
            catch [InvalidOperationException] { return $_.Exception.Message }
        }
    }
    finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotStartup = $saved.Startup; $script:PluriBotExecutingEngineSha256 = $saved.Engine }
    Assert-PluriBotTrue $message.Contains('Git tracks that .bkp file') "Take beside a tracked .bkp did not refuse: $message"
    Assert-PluriBotTrue ((Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $bytes) -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Backup)) -Right $backup)) 'A refused Take changed the copy or the tracked .bkp.'
}

Invoke-PluriBotCase 'package reconciliation decisions cover continue, coexistence, the malformed slot and promotion answers' {
    $published = $script:CandidateIdentity
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $published.Sha256 }).Trust
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)) -Strict
    $armed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)) -Strict
    $decide = { param($Local, $Canonical = $null, [switch]$Malformed, $Approval = $null) Get-PluriBotReconciliationDecision -Executing $Local -Local $Local -Canonical $Canonical -Stage $null -Trust $trust -CanonicalMalformed:$Malformed -Approval $Approval }
    $decision = & $decide $edited
    Assert-PluriBotEqual $decision.Action 'continue' 'An edited copy with no slot did not continue.'
    $decision = & $decide $published
    Assert-PluriBotEqual $decision.Action 'seed' 'An unedited recorded release with no slot did not seed it.'
    # A copy without a release record never fills the slot; it is only asked about its engine.
    Assert-PluriBotEqual (Get-PluriBotReconciliationDecision -Executing $published -Local $published -Canonical $null -Stage $null -Trust (New-PluriBotTrustFixture).Trust -Approval $null).Action 'prompt-engine' 'A copy without a release record was offered the slot.'
    $fresh = (New-PluriBotTrustFixture).Trust
    $decideFresh = { param($Approval) Get-PluriBotReconciliationDecision -Executing $edited -Local $edited -Canonical $null -Stage $null -Trust $fresh -Approval $Approval }
    Assert-PluriBotEqual (& $decideFresh $null).Action 'prompt-engine' 'An edited copy on a fresh machine was trusted on first use without being asked.'
    Assert-PluriBotThrows { $null = & $decideFresh $false } ([IO.InvalidDataException]) 'A declined engine question on a fresh machine did not refuse.' 'Trusting this package''s engine was declined.'
    $decision = & $decideFresh $true
    Assert-PluriBotTrue ($decision.Action -ceq 'continue' -and $decision.Scope -ceq 'full') 'An approved engine question on a fresh machine did not continue to first-use admission.'
    # A slot of the same version whose trust records were lost asks the same question.
    $sameVersion = Get-PluriBotReconciliationDecision -Executing $edited -Local $edited -Canonical $published -Stage $null -Trust $fresh -Approval $null
    Assert-PluriBotEqual $sameVersion.Action 'prompt-engine' 'An edited copy beside a same-version slot without trust records was trusted on first use without being asked.'
    Assert-PluriBotThrows { $null = Get-PluriBotReconciliationDecision -Executing $edited -Local $edited -Canonical $published -Stage $null -Trust $fresh -Approval $false } ([IO.InvalidDataException]) 'A declined engine question beside a same-version slot did not refuse.' 'Trusting this package''s engine was declined.'
    # A copy whose own release is the slot's coexists with it whatever its state or mission; an edited copy without a verified own release
    # compares only the engine half, so it takes the slot's release at its own engine version.
    $pair = [string]$script:CandidateVersion + '-' + [string]$published.MissionVersion
    $editedOwn = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease $pair)) -Strict
    foreach ($local in @($armed, $editedOwn)) {
        $decision = & $decide $local $published
        Assert-PluriBotEqual $decision.Action 'continue' 'An equal-release copy differing in state or mission did not coexist with the slot.'
    }
    Assert-PluriBotEqual (& $decide $edited $published).Action 'adopt' 'An edited copy without a verified own release did not take the slot''s release at its engine version.'
    $decision = & $decide $published -Malformed
    Assert-PluriBotTrue ($decision.Action -ceq 'disabled' -and $decision.Scope -ceq 'executing-only') 'A malformed slot did not limit admission to the executing copy.'
    Assert-PluriBotThrows { $null = & $decide $edited -Malformed } ([IO.InvalidDataException]) 'A malformed slot authorized an edited copy without an engine entry.' 'Malformed canonical cannot authorize an untrusted local launch.'
    $later = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLaterVersionBytes)
    # A newer copy without a release record is asked only about its engine; with one, about filling the slot.
    Assert-PluriBotEqual (& $decide $later $published).Action 'prompt-engine' 'A newer copy without a release record was offered the slot.'
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $published.Sha256; $script:LaterVersion = $later.Sha256 }).Trust
    Assert-PluriBotEqual (& $decide $later $published).Action 'prompt' 'A newer recorded release over the slot was not asked about.'
    $declined = & $decide $later $published -Approval $false
    Assert-PluriBotTrue ($declined.Action -ceq 'continue' -and $declined.Scope -ceq 'derive') 'A declined promotion of a recorded release did not continue on its derived engine.'
    $decision = & $decide $later $published -Approval $true
    Assert-PluriBotEqual $decision.Action 'promote-local' 'An approved promotion did not promote the local copy.'
}

Invoke-PluriBotCase 'package concurrent adoption accepts a game-local file with a state section' {
    $laterBytes = New-PluriBotLaterVersionBytes
    $laterPublished = Get-PluriBotBootstrapIdentity -Bytes $laterBytes
    $laterArmed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $laterBytes -State (New-PluriBotStateLines -Armed $true))
    $trust = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256; $script:LaterVersion = $laterPublished.Sha256 }).Trust
    Assert-PluriBotEqual (Assert-PluriBotExecutingLocalIdentity -Executing $script:CandidateIdentity -Local $laterArmed -Canonical $laterPublished -Trust $trust) 'adopted' 'A newer game-local copy with a state section was not accepted as concurrently adopted.'
    $armed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true))
    Assert-PluriBotEqual (Assert-PluriBotExecutingLocalIdentity -Executing $script:CandidateIdentity -Local $armed -Canonical $null -Trust $trust) 'sections' 'A section-only change by another window was not re-captured.'
    $untrusted = (New-PluriBotTrustFixture -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }).Trust
    Assert-PluriBotThrows { $null = Assert-PluriBotExecutingLocalIdentity -Executing $script:CandidateIdentity -Local $laterArmed -Canonical $laterPublished -Trust $untrusted } ([IO.InvalidDataException]) 'An untrusted newer game-local copy was accepted.' 'Executing and game-local bootstrap identities disagree without trusted concurrent adoption. No bootstrap trust or executable was changed.'
}

Invoke-PluriBotCase 'package own release is set at the first content write and carried by later writes and updates' {
    $pair = [string]$script:CandidateVersion + '-' + [string]$script:CandidateIdentity.MissionVersion
    # The STATE record holds a pair or none, and nothing else.
    foreach ($value in @($pair, 'none')) {
        $state = ConvertFrom-PluriBotStateBody (New-PluriBotStateLines -MissionEdited $true -OwnRelease $value)
        Assert-PluriBotEqual $state.OwnRelease $value "The own release $value did not round trip."
    }
    foreach ($bad in @('1', '0-1', '1-0', 'None', '1-2147483648')) {
        Assert-PluriBotThrows { $null = ConvertFrom-PluriBotStateBody @('state_schema: 1', 'armed: false', 'mission_edited: true', ('own_release: ' + $bad)) } ([FormatException]) "A malformed own release was accepted: $bad" 'own_release must be a pair or none.'
    }
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'package-own-release\localappdata') -Action {
        # Without a release record the copy has no verified own DLSS release; with one, its first write records the pair it embeds.
        Assert-PluriBotEqual (Get-PluriBotMissionEditState $script:CandidateIdentity).OwnRelease 'none' 'An unverified copy recorded a pair as its own release.'
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -History @{}
        Assert-PluriBotEqual (Get-PluriBotMissionEditState $script:CandidateIdentity).OwnRelease $pair 'A verified copy''s first write did not record its own release.'
        # A later write keeps the record, and a write that turns another mission into a DLSS one records none.
        $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease '1-7'))
        Assert-PluriBotEqual (Get-PluriBotMissionEditState $edited).OwnRelease '1-7' 'A later write did not keep the own release.'
        $plain = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes (New-PluriBotPlainPackageBytes) -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease 'none'))
        Assert-PluriBotEqual (Get-PluriBotMissionEditState $plain -NewMissionId 'dlss5').OwnRelease 'none' 'A write that made another mission a DLSS one kept another value.'
        Assert-PluriBotEqual (Get-PluriBotMissionEditState $plain).OwnRelease 'none' 'A write that kept another mission changed its record.'
        # An update that keeps an edited mission makes a recorded release it applied the copy's own; an applied candidate without a release
        # record, as adoption applies, leaves the copy's own release as it was; a whole-file update drops the record.
        $edit = [ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }
        $local = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $edit -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease 'none'))
        $later = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLaterVersionBytes)
        foreach ($own in @('none', $pair)) {
            $copy = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $edit -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease $own))
            $unrecorded = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $copy -Chosen $later -Trust (Read-PluriBotTrustState).Trust)
            Assert-PluriBotEqual $unrecorded.State.OwnRelease $own "An applied candidate without a release record replaced the own release $own."
        }
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:LaterVersion = $later.Sha256 } -History @{}
        $trust = (Read-PluriBotTrustState).Trust
        $kept = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $local -Chosen $later -Trust $trust)
        Assert-PluriBotEqual $kept.State.OwnRelease ([string]$script:LaterVersion + '-' + [string]$later.MissionVersion) 'An engine-only update did not record the release it applied.'
        $whole = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $script:CandidateIdentity -Chosen $later -Trust $trust)
        Assert-PluriBotEqual $whole.State.OwnRelease $null 'A whole-file update kept an own-release record.'
        # A local draft edited before any release reached it, so recorded without a verified own release, is offered the mission of a recorded
        # release one mission version above its own pair.
        $draft = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $edit -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease 'none'))
        $genuine = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotProjectVariantBytes @{ mission_version = ([int]$script:CandidateIdentity.MissionVersion + 1) })
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ (Get-PluriBotPairKey $genuine) = $genuine.Sha256 } -History @{}
        $offered = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotUpdatedCopyBytes -Local $draft -Chosen $genuine -Trust (Read-PluriBotTrustState).Trust)
        Assert-PluriBotTrue ($offered.State.Update.KeptMission -and $offered.State.Update.OfferedMissionHash -ceq $genuine.MissionSha256 -and $offered.MissionSha256 -ceq $draft.MissionSha256) 'A local draft edited before its genuine release was not offered that release''s mission.'
    }
}

Invoke-PluriBotCase 'package an open promotion question survives another window''s state write' {
    Invoke-PluriBotPackageInteraction -Name 'package-approval-stamp' -Bytes $script:CandidateBytes -Action {
        $state = Read-PluriBotSharedBootstrapState
        $laterBytes = New-PluriBotLaterVersionBytes
        $later = Get-PluriBotBootstrapIdentity -Bytes $laterBytes
        $stamp = Get-PluriBotApprovalStamp -Local $later -State $state
        $armed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $laterBytes -State (New-PluriBotStateLines -Armed $true))
        Assert-PluriBotEqual (Get-PluriBotApprovalStamp -Local $armed -State $state) $stamp 'A state-only write reset an open promotion question.'
        $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $laterBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }))
        Assert-PluriBotTrue ((Get-PluriBotApprovalStamp -Local $edited -State $state) -cne $stamp) 'A mission edit kept an open promotion question.'
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }
        Assert-PluriBotTrue ((Get-PluriBotApprovalStamp -Local $later -State (Read-PluriBotSharedBootstrapState)) -cne $stamp) 'A shared trust change kept an open promotion question.'
    }
}

Invoke-PluriBotCase 'package update box for an unknown published mission' {
    $unknown = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Update ([pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('d' * 64); ReplacedEdit = $false })))
    $saved = $script:PluriBotConsole
    try {
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Write-PluriBotChangesBox -Identity $unknown -Path 'C:\Games\X\DLSS5-Bot.cmd'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Whether the mission changed is unknown') 'The box did not say that the previous mission is unknown.'
    }
    finally { $script:PluriBotConsole = $saved }
}

Invoke-PluriBotCase 'package the shared copy updated from a newer stage stays in published form with no .bkp' {
    $localAppData = Join-Path (Join-Path $script:ScratchRoot 'package-slot-stage') 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-slot-stage' -GameDirectory $store
    $environment = @{ LOCALAPPDATA = $localAppData }
    $null = Get-PluriBotLaunchStatus $fixture -Environment $environment
    $laterBytes = New-PluriBotLaterVersionBytes
    $null = Write-PluriBotStageFixture -MachineDirectory $store -Bytes $laterBytes
    $status = Get-PluriBotLaunchStatus $fixture -Environment $environment
    Assert-PluriBotEqual ([int]$status.version) $script:LaterVersion 'The shared copy did not take the newer stage.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $laterBytes) 'The updated shared copy is not the published form.'
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath ($fixture.Updater + '.bkp'))) 'The shared copy got a .bkp.'
}

Invoke-PluriBotCase 'package a carried state-changing argument refuses after an update' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-carried-arm'
    $status = Get-PluriBotLaunchStatus $fixture
    $null = Write-PluriBotStageFixture -MachineDirectory $fixture.MachineDirectory -Bytes (New-PluriBotLaterVersionBytes)
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $status.expect)
    Assert-PluriBotProcessRefused $process 8 'A carried Arm was not refused after the update.' 'Refused: the package is not the one this command expected.'
    $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))
    Assert-PluriBotTrue ($after.Version -eq $script:LaterVersion -and -not $after.State.Armed -and $null -ne $after.State.Update) 'The update did not leave a disarmed copy with a pending record.'
}
