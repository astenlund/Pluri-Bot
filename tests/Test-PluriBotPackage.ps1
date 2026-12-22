# Loaded by Test-PluriBotEngine.ps1: the cases of the package format and its identity, engine admission and trust, launches, headless items, the menu and the drops.

# The legacy packages the suite keeps as fixtures, which the engine refuses rather than reads.
$script:LegacyFixtures = [ordered]@{ '22' = 'fixtures\DLSS5-ADDER.v22.cmd'; '49' = 'fixtures\DLSS5-ADDER.v49.cmd'; '67' = 'fixtures\DLSS5-ADDER.v67.cmd' }

# The candidate with the given build mark, or with none for $null.
function New-PluriBotMarkedBytes {
    param([AllowNull()]$Mark)

    return ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes $Mark
}

Invoke-PluriBotCase 'package legacy packages are refused as legacy in both readings' {
    foreach ($version in $script:LegacyFixtures.Keys) {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $script:LegacyFixtures[$version]))
        foreach ($strict in @($false, $true)) {
            $message = $null
            try { $null = Get-PluriBotBootstrapIdentity -Bytes $bytes -Strict:$strict }
            catch [FormatException] { $message = $_.Exception.Message }
            Assert-PluriBotEqual $message $script:PluriBotLegacyPackageMessage "Legacy v$version was not refused as a legacy package (strict: $strict)."
        }
        # A legacy copy an editor or a checkout converted is still named as a legacy package, not as a damaged file.
        $text = [Text.Encoding]::UTF8.GetString($bytes)
        $crlf = [string][char]13 + [char]10
        $converted = [ordered]@{
            'LF line endings' = [Text.Encoding]::UTF8.GetBytes($text.Replace($crlf, [string][char]10))
            'bare CR line endings' = [Text.Encoding]::UTF8.GetBytes($text.Replace($crlf, [string][char]13))
            'a byte-order mark' = [byte[]](@([byte]239, [byte]187, [byte]191) + $bytes)
        }
        foreach ($form in $converted.Keys) {
            $message = $null
            try { $null = Get-PluriBotBootstrapIdentity -Bytes ([byte[]]$converted[$form]) }
            catch [FormatException] { $message = $_.Exception.Message }
            Assert-PluriBotEqual $message $script:PluriBotLegacyPackageMessage "Legacy v$version with $form was not refused as a legacy package."
        }
    }
}

Invoke-PluriBotCase 'package declarations and the build mark follow their grammar' {
    $lines = Get-PluriBotPackageLines $script:CandidateBytes
    $declaration = $lines.FindIndex([Predicate[string]]{ param($line) $line.StartsWith('rem PLURI_BOT_' + 'ENGINE_VERSION=', [StringComparison]::Ordinal) })
    $mark = 'rem PLURI_BOT_' + 'BUILD='
    $present = $lines.FindIndex([Predicate[string]]{ param($line) $line.StartsWith($mark, [StringComparison]::Ordinal) })
    if ($present -ge 0) { $lines.RemoveAt($present) }
    $unmarked = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotPackageBytes $lines) -Strict
    Assert-PluriBotTrue ($null -eq $unmarked.Mark) 'An unmarked package reports a mark.'
    foreach ($kind in @('dev', 'local')) {
        $copy = [Collections.Generic.List[string]]::new([string[]]$lines)
        $copy.Insert($declaration + 1, $mark + $kind)
        $marked = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotPackageBytes $copy) -Strict
        Assert-PluriBotEqual $marked.Mark $kind "The $kind mark was not read."
        Assert-PluriBotEqual $marked.EngineSha256 $unmarked.EngineSha256 "The $kind mark changed the engine hash."
        Assert-PluriBotTrue ($marked.PublishedSha256 -cne $unmarked.PublishedSha256 -and $marked.Sha256 -ceq $marked.PublishedSha256) "The $kind mark is not part of the published form."
    }
    # Each case is (edit, the refusal it must give).
    $cases = [ordered]@{
        'a mark with an unknown value' = @({ param($l) $l.Insert($declaration + 1, $mark + 'release') }, 'The build mark is invalid or misplaced.')
        'a mark away from the declaration' = @({ param($l) $l.Insert($declaration + 2, $mark + 'dev') }, 'The build mark is invalid or misplaced.')
        'two marks' = @({ param($l) $l.InsertRange($declaration + 1, [string[]]@(($mark + 'dev'), ($mark + 'local'))) }, 'A package carries at most one build mark.')
        'a second batch declaration' = @({ param($l) $l.Insert($declaration + 1, $l[$declaration]) }, 'Invalid batch version declaration.')
        'disagreeing declarations' = @({ param($l) $l[$declaration] = 'rem PLURI_BOT_' + 'ENGINE_VERSION=' + ($script:CandidateVersion + 1) }, 'Invalid payload version declaration.')
        'a version with a leading zero' = @({ param($l) $l[$declaration] = 'rem PLURI_BOT_' + 'ENGINE_VERSION=0' + $script:CandidateVersion }, 'Invalid batch version declaration.')
        'an added legacy declaration' = @({ param($l) $l.Insert($declaration + 1, 'rem DLSS5_' + 'BOOTSTRAP_VERSION=67') }, $script:PluriBotLegacyPackageMessage)
    }
    foreach ($name in $cases.Keys) {
        $copy = [Collections.Generic.List[string]]::new([string[]]$lines)
        & $cases[$name][0] $copy
        $message = $null
        try { $null = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotPackageBytes $copy) }
        catch [FormatException] { $message = $_.Exception.Message }
        Assert-PluriBotEqual $message $cases[$name][1] "The framing reading did not refuse $name for its reason."
    }
}

Invoke-PluriBotCase 'package engine form runs only assembly and matches the engine hash' {
    $form = ConvertTo-PluriBotEngineFormBytes $script:CandidateBytes
    $identity = Get-PluriBotBootstrapIdentity -Bytes $form -EngineForm
    Assert-PluriBotEqual $identity.Sha256 $script:CandidateIdentity.EngineSha256 'The engine form does not hash to the package''s engine hash.'
    Assert-PluriBotTrue ($identity.EngineForm -and $null -eq $identity.Mark) 'The engine form did not read as an unmarked engine form.'
    $message = $null
    try { $null = Get-PluriBotBootstrapIdentity -Bytes $form }
    catch [FormatException] { $message = $_.Exception.Message }
    Assert-PluriBotEqual $message $script:PluriBotEngineFormMessage 'The engine form was not refused as a package.'
    Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $script:CandidateBytes -EngineForm } ([FormatException]) 'A package read as an engine form.' 'The file is not an engine form: it carries a mission, state or a build mark.'
}

Invoke-PluriBotCase 'package engine form written by a package assembles each kind and refuses every other mode' {
    $root = Join-Path $script:ScratchRoot 'package-engine-assembly'
    $mission = Join-Path $root 'mission'
    New-Item -ItemType Directory -Force $mission, (Join-Path $root 'localappdata') | Out-Null
    foreach ($name in $script:CandidateIdentity.MissionFiles.Keys) { [IO.File]::WriteAllBytes((Join-Path $mission $name), [byte[]]$script:CandidateIdentity.MissionFiles[$name]) }
    $environment = @{ LOCALAPPDATA = (Join-Path $root 'localappdata') }
    $run = { param($Path, [string[]]$Arguments) Invoke-PluriBotPackageProcess -Package $Path -Arguments $Arguments -WorkingDirectory $root -Environment $environment }
    # A release package and a local-marked one each write the same engine form, whose SHA-256 is their engine hash.
    $forms = @{}
    foreach ($source in @('release', 'local')) {
        $package = Join-Path $root "$source-source.cmd"
        [IO.File]::WriteAllBytes($package, (New-PluriBotMarkedBytes $(if ($source -ceq 'local') { 'local' } else { $null })))
        $forms[$source] = Join-Path $root "engine-from-$source.cmd"
        $result = & $run $package @('--internal-write-engine', $forms[$source])
        Assert-PluriBotEqual $result.ExitCode 0 "The $source package did not write its engine form: $($result.StandardError)"
        Assert-PluriBotEqual ([Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($forms[$source])))) $script:CandidateIdentity.EngineSha256 "The engine form the $source package wrote does not hash to its engine hash."
    }
    foreach ($kind in @('release', 'dev', 'local')) {
        $output = Join-Path $root "$kind.cmd"
        $result = & $run $forms['local'] @('--internal-assemble', $mission, $kind, $output)
        Assert-PluriBotEqual $result.ExitCode 0 "The engine form did not assemble the $kind kind: $($result.StandardError)"
        $bytes = [IO.File]::ReadAllBytes($output)
        $expected = New-PluriBotMarkedBytes $(if ($kind -ceq 'release') { $null } else { $kind })
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left $bytes -Right $expected) "The $kind assembly is not the candidate with that kind's mark."
        $identity = Get-PluriBotBootstrapIdentity -Bytes $bytes -Strict
        Assert-PluriBotTrue ($identity.EngineSha256 -ceq $script:CandidateIdentity.EngineSha256 -and $identity.Sha256 -ceq $identity.PublishedSha256 -and $identity.State.Empty) "The $kind assembly is not a published package of this engine."
    }
    $before = [IO.File]::ReadAllBytes((Join-Path $root 'release.cmd'))
    $existing = & $run $forms['release'] @('--internal-assemble', $mission, 'release', (Join-Path $root 'release.cmd'))
    Assert-PluriBotTrue ($existing.ExitCode -ne 0 -and $existing.StandardError.Contains('already exists') -and (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $root 'release.cmd'))) -Right $before)) "Assembly over an existing output was not refused, or changed it: $($existing.StandardError)"
    $otherModes = [ordered]@{
        'a package check' = @('--internal-check-package', (Join-Path $root 'release.cmd'))
        'a payload dump' = @('--dump-payload', (Join-Path $root 'dump'))
        'an engine form write' = @('--internal-write-engine', (Join-Path $root 'engine-again.cmd'))
        'a launch without arguments' = @()
    }
    foreach ($name in $otherModes.Keys) {
        $other = & $run $forms['release'] ([string[]]$otherModes[$name])
        Assert-PluriBotTrue ($other.ExitCode -eq 2 -and $other.StandardError.Contains($script:PluriBotEngineFormMessage)) "The engine form ran $($name): $($other.StandardError)"
    }
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath (Join-Path $root 'dump')) -and -not (Test-Path -LiteralPath (Join-Path $root 'engine-again.cmd'))) 'A refused mode on the engine form wrote its output.'
    $fromPackage = & $run (Join-Path $root 'release.cmd') @('--internal-assemble', $mission, 'release', (Join-Path $root 'from-package.cmd'))
    Assert-PluriBotTrue ($fromPackage.ExitCode -eq 2 -and $fromPackage.StandardError.Contains('Only the engine file assembles packages') -and -not (Test-Path -LiteralPath (Join-Path $root 'from-package.cmd'))) "A package assembled: $($fromPackage.StandardError)"
    # An engine form whose line endings were converted to LF is named as such before any mode runs, so no guard or lock is taken.
    $lineFeedForm = Join-Path $root 'engine-lf.cmd'
    [IO.File]::WriteAllBytes($lineFeedForm, [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($forms['release'])).Replace([string][char]13 + [char]10, [string][char]10)))
    foreach ($arguments in @(, @()) + @(, @('--internal-assemble', $mission, 'release', (Join-Path $root 'from-lf.cmd')))) {
        $converted = & $run $lineFeedForm ([string[]]$arguments)
        Assert-PluriBotTrue ($converted.ExitCode -eq 2 -and $converted.StandardError.Contains('CRLF line endings converted to LF')) "An LF engine form was not named as one ($($arguments.Count) arguments): $($converted.StandardError)"
    }
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath (Join-Path $root 'from-lf.cmd'))) 'An LF engine form assembled.'
    # Writing the engine form and assembling read no trust, take no guard and write nothing outside their output.
    $written = @(Get-ChildItem -LiteralPath (Join-Path $root 'localappdata') -Recurse -Force | ForEach-Object { $_.FullName })
    Assert-PluriBotEqual ($written -join '|') '' 'Writing the engine form or assembling wrote under LocalAppData.'
}

Invoke-PluriBotCase 'package malformed sections are refused in both readings' {
    $lines = Get-PluriBotPackageLines $script:CandidateBytes
    $missionBegin = $lines.IndexOf('### === DLSS5_SECTION_' + 'MISSION_BEGIN ===')
    $stateBegin = $lines.IndexOf('### === DLSS5_SECTION_' + 'STATE_BEGIN ===')
    $payloadBegin = $lines.IndexOf('### === POWERSHELL_PAYLOAD_' + 'BEGIN ===')
    $cases = [ordered]@{
        'a section marker after the payload begin marker' = @({ param($l) $l.Insert($payloadBegin + 1, '### === DLSS5_SECTION_' + 'EXTRA_BEGIN ===') }, 'An embedded section lies outside the section region.')
        'a section marker before the batch block closes' = @({ param($l) $l.Insert(2, '### === DLSS5_SECTION_' + 'EXTRA_BEGIN ===') }, 'An embedded section lies outside the section region.')
        'a repeated STATE section' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'STATE_BEGIN ==='), ('### === DLSS5_SECTION_' + 'STATE_END ==='))) }, 'Duplicate embedded section: STATE')
        'a line outside any section in the region' = @({ param($l) $l.Insert($stateBegin, 'stray') }, 'The section region holds a line outside any section.')
        # The line rules are the only guard for an unknown section's body, which the framing reading otherwise accepts.
        'a body line starting with a colon' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), ' ;:label', ('### === DLSS5_SECTION_' + 'CARGO_END ==='))) }, 'Embedded section line breaks the section line rules.')
        'a body line holding the payload marker text' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), 'x ### === POWERSHELL_PAYLOAD_ y', ('### === DLSS5_SECTION_' + 'CARGO_END ==='))) }, 'Embedded section line breaks the section line rules.')
        'a body line starting with the version declaration prefix' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), ('rem PLURI_BOT_' + 'ENGINE_VERSION and more'), ('### === DLSS5_SECTION_' + 'CARGO_END ==='))) }, 'Invalid batch version declaration.')
        'a body line starting with the build mark prefix' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), ('rem PLURI_BOT_' + 'BUILD and more'), ('### === DLSS5_SECTION_' + 'CARGO_END ==='))) }, $(if ($null -eq $script:CandidateIdentity.Mark) { 'The build mark is invalid or misplaced.' } else { 'A package carries at most one build mark.' }))
        'a body line starting with the payload version prefix' = @({ param($l) $l.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), '$script:PluriBotEngineVersion and more', ('### === DLSS5_SECTION_' + 'CARGO_END ==='))) }, 'Invalid payload version declaration.')
        'a mission base64 line shorter than 76 characters before the last' = @({ param($l) $l[$missionBegin + 2] = $l[$missionBegin + 2].Substring(0, 75) }, 'Mission file base64 layout is invalid: INSTRUCTIONS.bootstrap-changes.md')
        'state with an unknown key' = @({ param($l) $l.InsertRange($stateBegin + 1, [string[]]@('state_schema: 1', 'armed: false', 'mission_edited: false', 'colour: blue')) }, 'Unknown state key: colour')
        'state with keys out of order' = @({ param($l) $l.InsertRange($stateBegin + 1, [string[]]@('state_schema: 1', 'mission_edited: false', 'armed: false')) }, 'State keys are out of order.')
        'state with a repeated key' = @({ param($l) $l.InsertRange($stateBegin + 1, [string[]]@('state_schema: 1', 'armed: false', 'armed: false', 'mission_edited: false')) }, 'State key is repeated: armed')
        'state with an empty value' = @({ param($l) $l.InsertRange($stateBegin + 1, [string[]]@('state_schema: 1', 'armed: ', 'mission_edited: false')) }, 'State line is invalid.')
        'state not starting with its schema' = @({ param($l) $l.InsertRange($stateBegin + 1, [string[]]@('armed: false', 'state_schema: 1', 'mission_edited: false')) }, 'State must start with state_schema.')
    }
    foreach ($name in $cases.Keys) {
        $copy = [Collections.Generic.List[string]]::new([string[]]$lines)
        $change, $expected = $cases[$name]
        & $change $copy
        $bytes = ConvertTo-PluriBotPackageBytes $copy
        Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $bytes } ([FormatException]) "The framing reading accepted $name." $expected
        Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $bytes -Strict } ([FormatException]) "The strict reading accepted $name." $expected
    }
    # The declaration and mark prefixes are also refused by the file readings' own counts, so each line rule is checked directly as well.
    foreach ($line in @(' ;:label', 'x ### === POWERSHELL_PAYLOAD_ y', ('rem PLURI_BOT_' + 'ENGINE_VERSION and more'), ('rem PLURI_BOT_' + 'BUILD and more'), ('rem DLSS5_' + 'BOOTSTRAP_VERSION and more'), '$script:PluriBotEngineVersion and more', ('### === DLSS5_SECTION_' + 'X'))) {
        Assert-PluriBotTrue (-not (Test-PluriBotSectionLine $line)) "The section line rule accepted [$line]."
    }
    Assert-PluriBotTrue (Test-PluriBotSectionLine 'plain text: with a colon later') 'The section line rule refused an ordinary line.'
}

Invoke-PluriBotCase 'package mission file grammar refuses unsafe names and noncanonical layout' {
    foreach ($name in @('.hidden', 'CON.md', 'nul', 'COM0.md', 'lpt0', 'trailing.', 'Mission.md ', 'a/b.md')) { Assert-PluriBotTrue (-not (Test-PluriBotMissionFileName $name)) "An unsafe mission file name was accepted: [$name]" }
    foreach ($name in @('MISSION.md', 'INSTRUCTIONS.a-b.md', 'x_1.json')) { Assert-PluriBotTrue (Test-PluriBotMissionFileName $name) "A safe mission file name was refused: $name" }
    $caseVariants = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    $caseVariants.Add('MISSION.md', [byte[]](1))
    $caseVariants.Add('mission.md', [byte[]](2))
    Assert-PluriBotThrows { ConvertTo-PluriBotMissionBody $caseVariants } ([FormatException]) 'Case-variant mission names were accepted.' 'Mission file name is invalid or repeated: mission.md'
    $body = ConvertTo-PluriBotMissionBody ([ordered]@{ 'b.md' = [byte[]](1); 'a.md' = [byte[]]::new(0) })
    Assert-PluriBotEqual ($body -join '|') '@file a.md|@file b.md|AQ==' 'Mission files were not ordered ordinally, or an empty file got base64 lines.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotMissionBody @('@file b.md', 'AQ==', '@file a.md') } ([FormatException]) 'Unordered mission files were accepted.' 'Mission files are not in ordinal order.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotMissionBody @('@file a.md', 'AR==') } ([FormatException]) 'Noncanonical base64 was accepted.' 'Mission file base64 is not canonical: a.md'
    $long = [byte[]]::new(57)
    $encoded = ConvertTo-PluriBotMissionBody ([ordered]@{ 'a.md' = $long })
    Assert-PluriBotEqual $encoded[1].Length 76 'A last base64 line of exactly 76 characters was not produced.'
    Assert-PluriBotEqual ([byte[]](ConvertFrom-PluriBotMissionBody $encoded)['a.md']).Length 57 'A 76-character last line did not round trip.'
}

Invoke-PluriBotCase 'package framing reading accepts later sections keys and files that the strict reading refuses' {
    $lines = Get-PluriBotPackageLines $script:CandidateBytes
    $payloadBegin = $lines.IndexOf('### === POWERSHELL_PAYLOAD_' + 'BEGIN ===')
    $lines.InsertRange($payloadBegin, [string[]]@(('### === DLSS5_SECTION_' + 'CARGO_BEGIN ==='), 'cargo-line', ('### === DLSS5_SECTION_' + 'CARGO_END ===')))
    $later = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotPackageBytes $lines)
    $withCargoEmpty = [Collections.Generic.List[string]]::new([string[]]$lines)
    $withCargoEmpty.RemoveAt($payloadBegin + 1)
    Assert-PluriBotEqual $later.EngineSha256 (Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotPackageBytes $withCargoEmpty)).EngineSha256 'An unknown section body changed the engine hash.'
    Assert-PluriBotTrue ($later.PublishedSha256 -cne $later.Sha256) 'An unknown section body stayed in the published form.'
    $unknown = [ordered]@{
        'PROJECT.json has an unknown field: unknown_later_field' = [ordered]@{ 'PROJECT.json' = [Text.Encoding]::UTF8.GetBytes('{"mission_id":"dlss5","rerun":true,"unknown_later_field":1}' + $script:PackageNewline) }
        'Unknown mission file: TESTS.json' = [ordered]@{ 'TESTS.json' = [byte[]](123, 125) }
    }
    foreach ($reason in $unknown.Keys) {
        $variant = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files $unknown[$reason]
        Assert-PluriBotEqual (Get-PluriBotBootstrapIdentity -Bytes $variant).MissionId 'dlss5' "The framing reading lost the mission id of a later package. The strict reason: $reason"
        Assert-PluriBotEqual (Get-PluriBotTestRefusal { Get-PluriBotBootstrapIdentity -Bytes $variant -Strict }) $reason 'The strict reading did not refuse a later package for its own reason.'
    }
}

Invoke-PluriBotCase 'package engine and mission hashes are stable across state and change with the mission' {
    $base = $script:CandidateIdentity
    $armed = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)) -Strict
    Assert-PluriBotEqual $armed.EngineSha256 $base.EngineSha256 'Arming changed the engine hash.'
    Assert-PluriBotEqual $armed.MissionSha256 $base.MissionSha256 'Arming changed the mission hash.'
    Assert-PluriBotEqual $armed.PublishedSha256 $base.Sha256 'The armed copy''s published form is not the release file.'
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65, 13, 10) })) -Strict
    Assert-PluriBotEqual $edited.EngineSha256 $base.EngineSha256 'A mission edit changed the engine hash.'
    Assert-PluriBotTrue ($edited.MissionSha256 -cne $base.MissionSha256) 'A mission edit kept the mission hash.'
    Assert-PluriBotTrue (-not (Test-PluriBotSameVersionConflict $base $armed)) 'Copies differing only in state conflict.'
    Assert-PluriBotTrue (-not (Test-PluriBotSameVersionConflict $base $edited)) 'Copies differing only in mission conflict.'
}

Invoke-PluriBotCase 'package mission hash follows its fixed serialization' {
    $files = [ordered]@{ 'b.md' = [byte[]](1, 2); 'a.md' = [byte[]](3) }
    $stream = [IO.MemoryStream]::new()
    foreach ($entry in @(@('a.md', [byte[]](3)), @('b.md', [byte[]](1, 2)))) {
        $name = [Text.Encoding]::UTF8.GetBytes($entry[0])
        $stream.Write([byte[]](0, 0, 0, $name.Length), 0, 4)
        $stream.Write($name, 0, $name.Length)
        $stream.Write([byte[]](0, 0, 0, 0, 0, 0, 0, $entry[1].Length), 0, 8)
        $stream.Write($entry[1], 0, $entry[1].Length)
    }
    Assert-PluriBotEqual (Get-PluriBotMissionHash $files) ([Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($stream.ToArray()))) 'The mission hash serialization changed.'
}

Invoke-PluriBotCase 'package state schema round trips and an empty body reads as never written' {
    $empty = ConvertFrom-PluriBotStateBody @()
    Assert-PluriBotTrue ($empty.Empty -and -not $empty.Armed -and -not $empty.MissionEdited -and $null -eq $empty.Update) 'An empty state body did not read as never written.'
    $update = [pscustomobject]@{ FromVersion = $script:CandidateVersion; FromMissionHash = $null; FromSha256 = ('a' * 64); ReplacedEdit = $true; BackupSha256 = ('c' * 64) }
    $lines = New-PluriBotStateLines -Armed $false -MissionEdited $true -ReplacedMissionHash ('b' * 64) -Update $update
    Assert-PluriBotEqual ($lines -join '|') ('state_schema: 1|armed: false|mission_edited: true|replaced_mission_hash: ' + ('b' * 64) + '|update_from_version: ' + $script:CandidateVersion + '|update_from_sha256: ' + ('a' * 64) + '|update_replaced_edit: true|update_backup_sha256: ' + ('c' * 64)) 'State lines changed shape.'
    $read = ConvertFrom-PluriBotStateBody $lines
    Assert-PluriBotTrue ((-not $read.Empty) -and $read.MissionEdited -and $read.Update.FromVersion -eq $script:CandidateVersion -and $null -eq $read.Update.FromMissionHash -and $read.Update.ReplacedEdit -and $read.Update.BackupSha256 -ceq ('c' * 64)) 'State did not round trip.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @($lines | Where-Object { -not $_.StartsWith('update_backup_sha256') }) } ([FormatException]) 'A replaced edit without its backup hash was accepted.' 'update_backup_sha256 must be present exactly when update_replaced_edit is true.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @(($lines | Select-Object -SkipLast 2) + 'update_replaced_edit: false' + $lines[-1]) } ([FormatException]) 'A backup hash without a replaced edit was accepted.' 'update_backup_sha256 must be present exactly when update_replaced_edit is true.'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @('state_schema: 3', 'armed: false') } ([NotSupportedException]) 'A later state schema was not reported as unknown.' 'Unknown state schema: 3'
    Assert-PluriBotThrows { ConvertFrom-PluriBotStateBody @('state_schema: 2', 'armed: false', 'mission_edited: false') } ([FormatException]) 'State schema 2 without test records was accepted.' 'State schema 2 is used exactly when test records are present.'
    Assert-PluriBotEqual ((New-PluriBotStateLines) -join '|') 'state_schema: 1|armed: false|mission_edited: false' 'A disarmed acknowledgement did not write an explicit body.'
    # The previous pair takes any mission version the project reading accepts, ten digits included, and the engine backup's hash travels
    # with the record.
    $record = New-PluriBotUpdateRecord -FromVersion $script:CandidateVersion -FromPair ([string]$script:CandidateVersion + "'-2026112701'") -FromMissionHash $null -FromSha256 ('a' * 64)
    $record.EngineBackupSha256 = 'e' * 64
    $read = ConvertFrom-PluriBotStateBody (New-PluriBotStateLines -MissionEdited $true -Update $record)
    Assert-PluriBotTrue ($read.Update.FromPair -ceq $record.FromPair -and $read.Update.EngineBackupSha256 -ceq ('e' * 64)) 'A ten-digit previous pair or the engine backup hash did not round trip.'
}

Invoke-PluriBotCase 'package template validation refuses broken missions' {
    $files = $script:CandidateIdentity.MissionFiles
    $text = $script:PackageUtf8.GetString([byte[]]$files['MISSION.md'])
    $cases = [ordered]@{
        'an unknown placeholder' = @(($text.Replace('{{package_dir}}', '{{no_such_value}}')), 'The template names a placeholder outside its set: no_such_value')
        'a missing diagnosis mode' = @(($text.Substring(0, $text.IndexOf('@@mode diagnosis:git-unavailable', [StringComparison]::Ordinal))), 'MISSION.md lacks mode diagnosis:git-unavailable')
        'task_text outside a request part' = @(($text.Replace('{{package_dir}}', '{{task_text}}')), 'task_text belongs in a request part only.')
        'a request part without task_text' = @(($text.Replace('USER REQUEST' + $script:PackageNewline + '{{task_text}}', 'USER REQUEST')), 'The request part of mode task must place task_text exactly once.')
        'a missing notification slot' = @(($text.Replace('### PLURI_BOT_NOTIFICATION_SLOT ###', '')), 'The DLSS template must hold the notification slot exactly once.')
        'a notification slot in a mode part' = @(($text.Replace('USER REQUEST' + $script:PackageNewline + '{{task_text}}', 'USER REQUEST' + $script:PackageNewline + '{{task_text}}' + $script:PackageNewline + '### PLURI_BOT_NOTIFICATION_SLOT ###')), 'Part request of mode task holds the notification slot, which belongs in the template only.')
        'a content line starting with @@' = @(($text.Replace('{{part:task_instructions}}', '@@ note' + $script:PackageNewline + '{{part:task_instructions}}')), 'MISSION.md has an invalid directive: @@ note')
        'stray placeholder braces' = @(($text.Replace('{{package_dir}}', '{{Package Dir}}')), 'The template holds stray placeholder braces.')
        'a missing instruction file' = @(($text.Replace('{{instruction:cleanup-boundary}}', '{{instruction:absent}}')), 'The template names a missing instruction file: instruction:absent')
    }
    foreach ($name in $cases.Keys) {
        $copy = [ordered]@{}
        foreach ($key in $files.Keys) { $copy[$key] = $files[$key] }
        $mission, $reason = $cases[$name]
        $copy['MISSION.md'] = $script:PackageUtf8.GetBytes($mission)
        Assert-PluriBotEqual (Get-PluriBotTestRefusal { Get-PluriBotMissionTemplate -Files $copy -MissionId 'dlss5' }) $reason "The template validation did not refuse $name for its own reason."
    }
    # A placeholder outside the store slots, because a plain mission without stores also refuses the placeholders of undeclared stores.
    $plainFiles = (Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPlainPackageBytes)).MissionFiles
    $plainText = $script:PackageUtf8.GetString([byte[]]$plainFiles['MISSION.md'])
    $dlssOnly = [ordered]@{ '{{gpu}}' = 'The template names a placeholder outside its set: gpu'; '### PLURI_BOT_NOTIFICATION_SLOT ###' = 'Only the DLSS template may hold the notification slot.' }
    foreach ($addition in $dlssOnly.Keys) {
        $copy = [ordered]@{}
        foreach ($key in $plainFiles.Keys) { $copy[$key] = $plainFiles[$key] }
        $copy['MISSION.md'] = $script:PackageUtf8.GetBytes($plainText.Replace('{{part:task_instructions}}', $addition + $script:PackageNewline + '{{part:task_instructions}}'))
        Assert-PluriBotEqual (Get-PluriBotTestRefusal { Get-PluriBotMissionTemplate -Files $copy -MissionId 'hello-world' }) $dlssOnly[$addition] "A plain mission did not refuse $addition for its own reason."
    }
}

Invoke-PluriBotCase 'package prompt rendering is single pass and keeps task text intact' {
    $files = [ordered]@{
        'MISSION.md' = $script:PackageUtf8.GetBytes(('@@template', 'host={{host}} dir={{package_dir}}', '{{part:task_instructions}}|{{part:startup_instructions}}{{part:request}}', '@@mode default', '@@part task_instructions', 'D', '@@part startup_instructions', 'S', '@@mode task', '@@part task_instructions', 'T', '@@part startup_instructions', 'U', '@@part request', '', 'REQ:{{task_text}}:END', '') -join $script:PackageNewline)
        'PROJECT.json' = $script:PackageUtf8.GetBytes('{"mission_id":"hello-world","rerun":false}')
    }
    $template = Get-PluriBotMissionTemplate -Files $files -MissionId 'hello-world'
    $values = [ordered]@{ host = '{{package_dir}}'; model = ''; effort = ''; package_path = 'p'; package_dir = 'd' }
    Assert-PluriBotEqual (Format-PluriBotMissionPrompt -Template $template -Mode 'default' -Values $values) ('host={{package_dir}} dir=d' + $script:PackageNewline + 'D|S') 'A substituted value was scanned again.'
    Assert-PluriBotEqual (Format-PluriBotMissionPrompt -Template $template -Mode 'task' -Values $values -Task 'do {{host}} now') ('host={{package_dir}} dir=d' + $script:PackageNewline + 'T|U' + $script:PackageNewline + 'REQ:do {{host}} now:END') 'Task text was not placed verbatim.'
    $game = Get-PluriBotMissionTemplate -Files $script:CandidateIdentity.MissionFiles -MissionId 'dlss5'
    Assert-PluriBotTrue $game.Modes['diagnosis:git-unavailable']['request'].Contains('{{task_text}}') 'The diagnosis mode cannot carry a task.'
}

Invoke-PluriBotCase 'package engine admission follows its order' {
    $identity = $script:CandidateIdentity
    $version = [int]$identity.Version
    $edited = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)) -Strict
    $check = {
        param($Identity, $Trust, $Scope = 'full', $Canonical = $null, $Stage = $null)
        $admission = Get-PluriBotEngineAdmission -Identity $Identity -Trust $Trust.Trust -Canonical $Canonical -Stage $Stage -Scope $Scope

        return $(if ($admission.Action -ceq 'refuse') { 'refuse: ' + $admission.Reason } else { $admission.Action })
    }
    $older = 'refuse: This package is older than this machine''s trust records and must be replaced by the current version.'
    $unrecorded = "refuse: This package's engine is not trusted on this machine yet. Run an unedited published copy of version $version first."
    Assert-PluriBotEqual (& $check $identity (New-PluriBotTrustFixture -Engine @{ $version = $identity.EngineSha256 })) 'trusted' 'An existing engine entry was not used.'
    Assert-PluriBotThrows { & $check $identity (New-PluriBotTrustFixture -Engine @{ $version = ('f' * 64) }) } ([IO.InvalidDataException]) 'An engine collision was not refused.' 'Engine checksum collision: this package''s engine differs from the one recorded for its version. The record was preserved.'
    Assert-PluriBotEqual (& $check $identity (New-PluriBotTrustFixture -Engine @{ ($version + 1) = ('f' * 64) })) $older 'A version below the engine maximum was admitted.'
    Assert-PluriBotEqual (& $check $identity (New-PluriBotTrustFixture -Whole @{ $version = $identity.PublishedSha256 })) 'derive' 'An unedited published copy did not derive its entry.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture -Whole @{ $version = $identity.PublishedSha256 }) 'executing-only') 'refuse: This package''s engine is not trusted on this machine yet, and it cannot be established while the shared copy is unusable.' 'An edited copy derived its entry from itself.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture -Whole @{ $version = $identity.PublishedSha256 }) 'derive' $identity) 'derive' 'The slot did not supply the entry.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture -Whole @{ $version = $identity.PublishedSha256 }) 'derive' $null $identity) 'derive' 'The stage did not supply the entry.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture)) 'first-use' 'A fresh machine did not trust on first use.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture) 'derive') $unrecorded 'The derive scope trusted on first use.'
    # A release recorded at a higher engine does not refuse an engine its mission's history does not hold.
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture -Whole @{ ($version + 1) = ('c' * 64) })) 'first-use' 'A higher release refused an engine its mission''s history does not hold.'
    Assert-PluriBotEqual (& $check $edited (New-PluriBotTrustFixture -Whole @{ $version = ('c' * 64) })) $unrecorded 'A version with a mismatched whole-file entry was trusted on first use.'
    # Below its mission's engine maximum and outside its history, every scope gives the remedy that can work: replace the package.
    foreach ($scope in @('full', 'derive', 'executing-only')) {
        $reason = (Get-PluriBotEngineAdmission -Identity $identity -Trust (New-PluriBotTrustFixture -Engine @{ ($version + 1) = ('c' * 64) }).Trust -Scope $scope).Reason
        Assert-PluriBotTrue $reason.Contains('older than this machine''s trust records') "An older package was given another remedy in the $scope scope: $reason"
    }
}

Invoke-PluriBotCase 'package trust-holding writes keep every trust record' {
    $root = Join-Path $script:ScratchRoot 'package-notes-engine'
    Invoke-PluriBotWithLocalAppData -Path $root -Action {
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = ('a' * 64) } -Engine @{ $script:CandidateVersion = ('b' * 64) }
        $lock = Enter-PluriBotBootstrapLock
        try {
            # An engine file write that would drop or change a record, or shrink a mission's history, is refused.
            $changes = [ordered]@{
                'Engine file update would change an engine trust record.' = { param($notes) $notes.Remove('engine_trust.' + $script:CandidateVersion) }
                'Engine file update would change a release trust record.' = { param($notes) $notes['release_trust.' + $script:CandidateVersion + '-' + $script:CandidateIdentity.MissionVersion] = ('c' * 64) }
                'Engine file update would remove a mission engine history.' = { param($notes) $notes.Remove('mission_engines.dlss5') }
            }
            foreach ($expected in $changes.Keys) {
                $current = Read-PluriBotEngineFile
                & $changes[$expected] $current.Notes
                Assert-PluriBotThrows { Write-PluriBotEngineFileNotes -Notes $current.Notes -Current (Read-PluriBotEngineFile) } ([IO.InvalidDataException]) 'An engine file rewrite lost a trust record.' $expected
            }
            # The machine notes hold no v1 trust, and a rewrite of them keeps a legacy record as it is.
            $path = Get-PluriBotStorePath 'DLSS5_MACHINE_NOTES.md'
            [IO.File]::WriteAllText($path, "$MachineNotesBeginMarker`r`n### schema_version: 1`r`n### bootstrap_highest_version_seen: 67`r`n### bootstrap_checksum.67: $('a' * 64)`r`n$MachineNotesEndMarker`r`n", [Text.UTF8Encoding]::new($false))
            $notes = Read-PluriBotNotesFile -Path $path -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker
            $notes.Remove('bootstrap_checksum.67')
            Assert-PluriBotThrows { Write-PluriBotNotesFileAtomically -Path $path -Notes $notes -BeginMarker $MachineNotesBeginMarker -EndMarker $MachineNotesEndMarker -KnownOrder $MachineNotesOrder } ([IO.InvalidDataException]) 'A machine-notes rewrite dropped a legacy trust record.' 'Machine-notes update would change a legacy trust record.'
        }
        finally { Exit-PluriBotBootstrapLock $lock }
    }
}

Invoke-PluriBotCase 'package launch requests classify drops tasks and items' {
    $drop = Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('C:\a\MISSION.md', 'C:\a\b.md')) -Tokens @('C:\a\MISSION.md', 'C:\a\b.md')
    Assert-PluriBotEqual $drop.Kind 'drop' 'Dropped paths were not a drop.'
    $task = Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('notes.txt')) -Tokens @('notes.txt')
    Assert-PluriBotEqual $task.Kind 'task' 'A relative name became a drop.'
    $promptFile = Join-Path $script:ScratchRoot 'package-task.txt'
    [IO.File]::WriteAllText($promptFile, 'a task')
    $option = Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('--prompt-file', $promptFile)) -Tokens @('--prompt-file', $promptFile)
    Assert-PluriBotEqual $option.Kind 'task' 'An absolute --prompt-file became a drop.'
    $drive = Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('C:\Games\X crashes, fix it')) -Tokens @('C:\Games\X crashes, fix it')
    Assert-PluriBotEqual $drive.Kind 'drop' 'A task starting with a drive path did not become a drop attempt.'
    Assert-PluriBotThrows { Resolve-PluriBotLaunchRequest -Launch (Resolve-PluriBotLaunchArguments @('--internal-arm', 'bad')) -Tokens @('--internal-arm', 'bad') } ([ArgumentException]) 'A state-changing item without its expectation token was accepted.' 'A state-changing internal argument needs the expected version:engine:mission token.'
}

Invoke-PluriBotCase 'package console input treats bursts as pasted text and acts only on enter' {
    $saved = $script:PluriBotConsole
    try {
        $choices = @([pscustomobject]@{ Shortcut = 'e'; Label = 'Execute'; Value = 'execute' }, [pscustomobject]@{ Shortcut = 's'; Label = 'Disarm'; Value = 'disarm' })
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole (Add-PluriBotPastedText -Keys @() -Text 'C:\Users\s\MISSION.md')
        $script:PluriBotConsole.Queue.Add([pscustomobject]@{ Key = 'Enter'; Char = [char]13; Delay = 1000 })
        Assert-PluriBotEqual (Read-PluriBotChoice -Prompt 'p' -Choices $choices -Initial 0).Value 'execute' 'A pasted path moved the highlight or acted.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -contains 'Pasted or dropped text was ignored.') 'A pasted path was not reported as ignored.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole (Add-PluriBotPastedText -Keys @() -Text 'C:\s\x.md' -Gap 60 -ChunkSize 3)
        $script:PluriBotConsole.Queue.Add([pscustomobject]@{ Key = 'Escape'; Char = [char]27; Delay = 1000 })
        Assert-PluriBotEqual (Read-PluriBotChoice -Prompt 'p' -Choices $choices -Initial -1).Value 'quit' 'A chunked paste acted.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('s', 'Enter')
        Assert-PluriBotEqual (Read-PluriBotChoice -Prompt 'p' -Choices $choices -Initial 0).Value 'disarm' 'A shortcut did not move the highlight.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Enter', 'Escape')
        Assert-PluriBotEqual (Read-PluriBotChoice -Prompt 'p' -Choices $choices -Initial -1).Value 'quit' 'Enter with nothing highlighted acted.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Enter')
        Assert-PluriBotEqual (Read-PluriBotConfirmation -Question 'q') $false 'A confirmation did not default to cancel.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Enter')
        Assert-PluriBotEqual (Read-PluriBotConfirmation -Question 'q') $true 'A confirmed choice was not accepted.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Escape')
        Assert-PluriBotEqual (Read-PluriBotConfirmation -Question 'q') $false 'Esc did not cancel a confirmation.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @(@{ Key = 'Y'; Char = 'y'; Delay = 0 }, 'Enter')
        Assert-PluriBotEqual (Read-PluriBotConfirmation -Question 'q') $false 'Input buffered before a confirmation answered it.'
    }
    finally { $script:PluriBotConsole = $saved }
}

Invoke-PluriBotCase 'package fresh machine seeds trust and the slot then arms through the box' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-fresh' -StubBody @('exit /b 0')
    $status = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotTrue ($status.state_empty -and -not $status.armed) 'A fresh copy was not an unarmed new package.'
    $engine = Read-PluriBotNotesFile -Path (Join-Path $fixture.MachineDirectory 'engine\ENGINE.md') -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker
    Assert-PluriBotEqual $engine['release_trust.' + $script:CandidateVersion + '-' + $script:CandidateIdentity.MissionVersion] $script:CandidateIdentity.PublishedSha256 'The release record is not the published form.'
    Assert-PluriBotEqual $engine['engine_trust.' + $script:CandidateVersion] $script:CandidateIdentity.EngineSha256 'The engine entry was not recorded.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'))) -Right $script:CandidateIdentity.PublishedBytes) 'The slot was not seeded with the published form.'
    $refused = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('describe it')
    Assert-PluriBotEqual $refused.ExitCode 8 'A command-line task ran on a disarmed copy.'
    Assert-PluriBotTrue ($refused.StandardOutput + $refused.StandardError).Contains('arm it from the menu') 'The disarmed refusal did not say how to arm.'
    $accept = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)
    Assert-PluriBotEqual $accept.ExitCode 0 "Accepting the new-package box failed: $($accept.StandardOutput) $($accept.StandardError)"
    $armed = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotTrue ($armed.armed -and -not $armed.state_empty -and -not $armed.update_pending) 'Accepting did not arm with an explicit state.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'))) -Right $script:CandidateIdentity.PublishedBytes) 'Arming changed the slot.'
    $task = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('describe it')
    Assert-PluriBotEqual $task.ExitCode 0 "A command-line task did not run on an armed copy: $($task.StandardError)"
    Assert-PluriBotTrue (Get-PluriBotLaunchStatus $fixture).armed 'A successful run disarmed the rerunnable DLSS mission.'
    $menu = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @()
    Assert-PluriBotProcessRefused $menu 2 'A no-argument launch without a console did not refuse.' 'DLSS5-Bot opens a menu and needs an interactive console.'
}

Invoke-PluriBotCase 'package expectation tokens and pending records gate headless items' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-headless' -StubBody @('exit /b 0')
    $status = Get-PluriBotLaunchStatus $fixture
    $stale = [string]$script:CandidateVersion + ':' + ('0' * 64) + ':' + ('0' * 64)
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $stale)) 8 'A stale expectation token was accepted.' 'Refused: the package is not the one this command expected.'
    Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-keep-disarmed', $status.expect)).ExitCode 0 'Keeping a fresh copy disarmed failed.'
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)) 8 'A box choice was accepted with no box due.' 'Refused: no what''s-changed box is due.'
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', $status.expect)) 8 'Execute ran on a disarmed copy.' 'Execute refused: The package is disarmed.'
    Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $status.expect)).ExitCode 0 'Headless Arm failed.'
    $armed = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotTrue ($armed.armed -and $armed.expect -ceq $status.expect) 'Headless Arm did not arm, or changed the engine or mission.'
    Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-disarm', $status.expect)).ExitCode 0 'Headless Disarm failed.'
    Assert-PluriBotTrue (-not (Get-PluriBotLaunchStatus $fixture).armed) 'Headless Disarm did not disarm.'
    $folder = Join-Path $fixture.Root 'edits'
    New-Item -ItemType Directory -Force $folder | Out-Null
    [IO.File]::WriteAllText((Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md'), 'edited')
    # An update leaves the copy disarmed with its record, and each refusal names the record instead of the arm state.
    $null = Write-PluriBotStageFixture -MachineDirectory $fixture.MachineDirectory -Bytes (New-PluriBotProjectVariantBytes @{ mission_version = [int]$script:CandidateIdentity.MissionVersion + 1 })
    $updated = Get-PluriBotLaunchStatus $fixture
    Assert-PluriBotTrue ($updated.update_pending -and -not $updated.armed -and $updated.expect -cne $status.expect) 'The staged release was not applied, or its update left no pending record.'
    foreach ($item in @('--internal-execute', '--internal-disarm', '--internal-arm', '--internal-absorb')) {
        $arguments = if ($item -ceq '--internal-absorb') { @($item, $updated.expect, $folder) } else { @($item, $updated.expect) }
        Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments $arguments) 8 "$item ran while an update record was pending." 'Refused: an update is waiting for acknowledgement'
    }
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('describe it')) 8 'A command-line task ran while an update record was pending.' 'Execute refused: An update is waiting for acknowledgement'
}

Invoke-PluriBotCase 'package headless absorb edits the mission and keeps the folder' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-absorb'
    $status = Get-PluriBotLaunchStatus $fixture
    $accept = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect)
    Assert-PluriBotEqual $accept.ExitCode 0 "The copy's first-use box could not be accepted: $($accept.StandardOutput) $($accept.StandardError)"
    $status = Get-PluriBotLaunchStatus $fixture
    $folder = Join-Path $fixture.Root 'edits'
    New-Item -ItemType Directory -Force $folder | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md'), $script:PackageUtf8.GetBytes("## Edited`r`npassword = hunter2`r`n"))
    # A hidden mission file in the folder is absorbed like any other.
    [IO.File]::SetAttributes((Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md'), [IO.FileAttributes]::Hidden)
    [IO.File]::WriteAllText((Join-Path $folder 'notes.txt'), 'not a mission file')
    $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', $status.expect, $folder)
    Assert-PluriBotEqual $absorb.ExitCode 0 "Headless absorb failed: $($absorb.StandardOutput) $($absorb.StandardError)"
    Assert-PluriBotTrue $absorb.StandardOutput.Contains('Skipped, not a mission file') 'An unrecognized file was not reported as skipped.'
    Assert-PluriBotTrue $absorb.StandardOutput.Contains('may contain a password, secret, token or API key assignment') 'A secret-like assignment was not warned about.'
    Assert-PluriBotTrue (Test-Path -LiteralPath (Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md')) 'Headless absorb deleted a source file.'
    $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -Strict
    Assert-PluriBotTrue ($after.State.MissionEdited -and -not $after.State.Armed -and $after.State.ReplacedMissionHash -ceq $script:CandidateIdentity.MissionSha256) 'Absorb did not disarm and mark the copy as edited against the published mission.'
    Assert-PluriBotEqual (Get-PluriBotStateOwnRelease $after.State) (Get-PluriBotPairKey $script:CandidateIdentity) 'The first absorb did not record the verified pair it replaced as the copy''s own release.'
    Assert-PluriBotEqual $after.EngineSha256 $script:CandidateIdentity.EngineSha256 'Absorb changed the engine.'
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', $status.expect, $folder)) 8 'Absorb ran against a mission it did not expect.' 'Refused: the package is not the one this command expected.'
    # A first absorb of a PROJECT.json without a mission version records the verified pair it replaced too, and the copy shows ? primed.
    $versionless = New-PluriBotIsolatedLaunchFixture -Name 'package-absorb-versionless'
    $versionlessStatus = Get-PluriBotLaunchStatus $versionless
    $versionlessAccept = Invoke-PluriBotIsolatedLaunch -Fixture $versionless -Arguments @('--internal-accept', $versionlessStatus.expect)
    Assert-PluriBotEqual $versionlessAccept.ExitCode 0 "The versionless copy's first-use box could not be accepted: $($versionlessAccept.StandardOutput) $($versionlessAccept.StandardError)"
    $projectFolder = Join-Path $versionless.Root 'edits'
    New-Item -ItemType Directory -Force $projectFolder | Out-Null
    $project = $script:PackageUtf8.GetString($script:CandidateIdentity.MissionFiles['PROJECT.json']) | ConvertFrom-Json -AsHashtable
    $project.Remove('mission_version')
    [IO.File]::WriteAllBytes((Join-Path $projectFolder 'PROJECT.json'), $script:PackageUtf8.GetBytes(($project | ConvertTo-Json -Compress -Depth 32) + $script:PackageNewline))
    $absorb = Invoke-PluriBotIsolatedLaunch -Fixture $versionless -Arguments @('--internal-absorb', (Get-PluriBotLaunchStatus $versionless).expect, $projectFolder)
    Assert-PluriBotEqual $absorb.ExitCode 0 "Absorb of a versionless PROJECT.json failed: $($absorb.StandardOutput) $($absorb.StandardError)"
    $unversioned = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($versionless.Updater)) -Strict
    Assert-PluriBotTrue ($null -eq $unversioned.MissionVersion -and (Get-PluriBotStateOwnRelease $unversioned.State) -ceq (Get-PluriBotPairKey $script:CandidateIdentity)) 'A first absorb of a versionless PROJECT.json did not record the verified pair it replaced.'
    Assert-PluriBotEqual (Get-PluriBotDisplayedPair $unversioned) ($script:CandidateEngineShown + "-?'") 'A versionless edited copy was not shown as ? primed.'
    $explode = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-explode')
    Assert-PluriBotEqual $explode.ExitCode 0 "Explode failed: $($explode.StandardError)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $fixture.Game 'INSTRUCTIONS.cleanup-boundary.md'))) "## Edited`r`npassword = hunter2`r`n" 'Explode did not write the absorbed file.'
    [IO.File]::WriteAllText((Join-Path $fixture.Game 'INSTRUCTIONS.cleanup-boundary.md'), 'my own edit')
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-explode')) 8 'Headless Explode overwrote existing files.' 'Explode refused: these files already exist: '
    Assert-PluriBotEqual ([IO.File]::ReadAllText((Join-Path $fixture.Game 'INSTRUCTIONS.cleanup-boundary.md'))) 'my own edit' 'A refused Explode changed an existing file.'
}

Invoke-PluriBotCase 'package drop attempts refuse missing files and need a console' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-drop'
    $missing = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @((Join-Path $fixture.Root 'absent\MISSION.md'))
    Assert-PluriBotEqual $missing.ExitCode 8 'A drop with a missing file was not refused.'
    Assert-PluriBotTrue $missing.StandardOutput.Contains('--prompt-file') 'The drop refusal did not point to --prompt-file.'
    $folder = Join-Path $fixture.Root 'a-folder'
    New-Item -ItemType Directory -Force $folder | Out-Null
    $dropped = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @($folder)
    Assert-PluriBotTrue ($dropped.ExitCode -eq 8 -and $dropped.StandardOutput.Contains('are not existing files')) 'A dropped folder was not refused as a drop.'
    $file = Join-Path $fixture.Root 'MISSION.md'
    [IO.File]::WriteAllText($file, 'x')
    $noConsole = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @($file)
    Assert-PluriBotProcessRefused $noConsole 8 'A drop without a console was not refused.' 'Drop refused: absorbing dropped files needs an interactive console to confirm.'
    Assert-PluriBotTrue (Test-Path -LiteralPath $file) 'A refused drop touched its file.'
}

Invoke-PluriBotCase 'package shared AppData copy refuses arm, absorb and execute and stays published' {
    $root = Join-Path $script:ScratchRoot 'package-slot'
    $localAppData = Join-Path $root 'localappdata'
    $store = Join-Path $localAppData 'Pluri-Bot'
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-slot' -GameDirectory $store
    $status = Get-PluriBotLaunchStatus $fixture -Environment @{ LOCALAPPDATA = $localAppData }
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $status.expect) -Environment @{ LOCALAPPDATA = $localAppData }) 8 'The shared copy was armed.' 'Refused: This is the shared AppData copy, which is never armed or edited.'
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect) -Environment @{ LOCALAPPDATA = $localAppData }) 8 'The shared copy acknowledged a box.' 'Refused: no what''s-changed box is due.'
    $folder = Join-Path $root 'edits'
    New-Item -ItemType Directory -Force $folder | Out-Null
    [IO.File]::WriteAllText((Join-Path $folder 'INSTRUCTIONS.cleanup-boundary.md'), 'edited')
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-absorb', $status.expect, $folder) -Environment @{ LOCALAPPDATA = $localAppData }) 8 'The shared copy absorbed files.' 'Absorb refused: This is the shared AppData copy, which is never armed or edited.'
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', $status.expect) -Environment @{ LOCALAPPDATA = $localAppData }) 8 'The shared copy ran its mission.' 'Refused: the shared AppData copy is never executed.'
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($fixture.Updater)) -Right $script:CandidateIdentity.PublishedBytes) 'The shared copy gained state.'
}

Invoke-PluriBotCase 'package runs only under the file name its mission declares' {
    # A copy under another name is told to rename itself, with its .bkp, before anything is written, and the game-local commands do not
    # accept it as the game-local copy.
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-declared-name' -NoReleaseRecord
    $misnamed = Join-Path $fixture.Game 'DLSS5-ADDER.cmd'
    Move-Item -LiteralPath $fixture.Updater -Destination $misnamed
    $fixture.Updater = $misnamed
    $refused = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotEqual $refused.ExitCode 4 'A copy under another name ran.'
    Assert-PluriBotTrue $refused.StandardError.Contains('This copy''s mission declares the file name DLSS5-Bot.cmd, so it runs only under that name. Rename DLSS5-ADDER.cmd to DLSS5-Bot.cmd, and DLSS5-ADDER.cmd.bkp to DLSS5-Bot.cmd.bkp and DLSS5-ADDER.cmd.engine.bkp to DLSS5-Bot.cmd.engine.bkp where they exist, then run it again. Nothing was written.') "The misnamed copy was not told to rename itself: $($refused.StandardError)"
    Assert-PluriBotEqual (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'engine')) $false 'The misnamed copy wrote engine state.'
    $changes = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-session-changes', $misnamed)
    Assert-PluriBotProcessRefusedSilently $changes 'A game-local command accepted a copy under another name.'
    # Under its declared name the same command reports on the folder, so the refusal above is the name's.
    Move-Item -LiteralPath $misnamed -Destination (Join-Path $fixture.Game 'DLSS5-Bot.cmd')
    $fixture.Updater = Join-Path $fixture.Game 'DLSS5-Bot.cmd'
    $changes = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-session-changes', $fixture.Updater)
    Assert-PluriBotTrue ($changes.ExitCode -eq 0 -and $changes.StandardOutput.Contains('not-a-git-repository')) "The game-local command refused the copy under its declared name: $($changes.ExitCode) $($changes.StandardOutput) $($changes.StandardError)"
    # A plain mission declares Pluri-Bot.cmd by default, so under the DLSS name it is refused the same way.
    $plain = New-PluriBotIsolatedLaunchFixture -Name 'package-declared-name-plain'
    [IO.File]::WriteAllBytes($plain.Updater, (New-PluriBotPlainPackageBytes))
    $refused = Invoke-PluriBotIsolatedLaunch -Fixture $plain -Arguments @('--internal-status')
    Assert-PluriBotEqual $refused.ExitCode 4 'A plain mission ran under the DLSS file name.'
    Assert-PluriBotTrue $refused.StandardError.Contains('declares the file name Pluri-Bot.cmd, so it runs only under that name. Rename DLSS5-Bot.cmd to Pluri-Bot.cmd') "The plain mission under the DLSS name was not told to rename itself: $($refused.StandardError)"
    Assert-PluriBotProcessRefusedSilently (Invoke-PluriBotIsolatedLaunch -Fixture $plain -Arguments @('--internal-session-changes', $plain.Updater)) 'A game-local command accepted a plain mission under the DLSS name.'
    Move-Item -LiteralPath $plain.Updater -Destination (Join-Path $plain.Game 'Pluri-Bot.cmd')
    $plain.Updater = Join-Path $plain.Game 'Pluri-Bot.cmd'
    $changes = Invoke-PluriBotIsolatedLaunch -Fixture $plain -Arguments @('--internal-session-changes', $plain.Updater)
    Assert-PluriBotTrue ($changes.ExitCode -eq 0 -and $changes.StandardOutput.Contains('not-a-git-repository')) "The game-local command refused the plain mission under its declared name: $($changes.ExitCode) $($changes.StandardOutput) $($changes.StandardError)"
    # Its display name is the stem of that default name.
    $saved = $script:PluriBotExecutingIdentity
    try {
        $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotPlainPackageBytes)
        Assert-PluriBotEqual (Get-PluriBotDisplayName) 'Pluri-Bot' 'A plain mission does not show the stem of its default file name.'
    }
    finally { $script:PluriBotExecutingIdentity = $saved }
}

Invoke-PluriBotCase 'package plain mission asks before trust and launches with only its own folder' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-plain' -NoReleaseRecord -StubBody @('echo %*> "%PLURI_BOT_TEST_ARGS_PATH%"', 'cd> "%PLURI_BOT_TEST_CWD_PATH%"', ('if defined PLURI_BOT_TEST_SECTIONS_CAPTURE_PATH ' + $script:SectionCaptureStubLine), 'if defined PLURI_BOT_TEST_READONLY_PATH attrib +r "%PLURI_BOT_TEST_READONLY_PATH%"', 'exit /b 0')
    Set-PluriBotFixturePackage $fixture (New-PluriBotPlainPackageBytes)
    $refused = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotProcessRefused $refused 4 'A plain mission was trusted on first use without asking.' 'Trusting this package''s engine was declined, or could not be asked.'
    $token = Get-PluriBotExpectationToken (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)))
    Assert-PluriBotProcessRefused (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', $token)) 4 'A state-changing item passed engine admission without trust.' 'Trusting this package''s engine was declined, or could not be asked.'
    Assert-PluriBotTrue (-not (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))).State.Armed -and (Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($fixture.Updater))).State.Empty) 'A refused state-changing item changed the package.'
    Write-PluriBotMachineTrustFixture -MachineDirectory $fixture.MachineDirectory -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $status = Get-PluriBotLaunchStatus $fixture
    # Admitted on an engine record another mission's copy wrote, the plain mission still records its own history entry.
    $history = (Get-PluriBotTrustMap (Read-PluriBotNotesFile -Path (Join-Path $fixture.MachineDirectory 'engine\ENGINE.md') -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker)).MissionEngines
    Assert-PluriBotTrue ($history.ContainsKey('hello-world') -and $history['hello-world'].Contains([int]$script:CandidateVersion)) 'A trusted plain launch did not record its mission''s engine history.'
    Assert-PluriBotEqual $status.mission_id 'hello-world' 'The plain mission id was not reported.'
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-accept', $status.expect))
    $argsPath = Join-Path $fixture.Root 'args.txt'
    $cwdPath = Join-Path $fixture.Root 'cwd.txt'
    # Launched from another folder, as an absolute-path launch would be.
    $run = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', (Get-PluriBotLaunchStatus $fixture).expect) -Environment @{ PLURI_BOT_TEST_ARGS_PATH = $argsPath; PLURI_BOT_TEST_CWD_PATH = $cwdPath } -WorkingDirectory $fixture.Root
    Assert-PluriBotEqual $run.ExitCode 0 "The plain session failed: $($run.StandardOutput) $($run.StandardError)"
    Assert-PluriBotEqual ([IO.File]::ReadAllText($cwdPath).Trim()) ([IO.Path]::GetFullPath($fixture.Game)) 'The plain session did not start its agent in the package directory.'
    $arguments = [IO.File]::ReadAllText($argsPath)
    Assert-PluriBotTrue ($arguments -match '--add-dir "?([^"]*pluri-bot-agent-sections-[0-9a-f]{32})') 'The plain session was not granted its own launch folder.'
    Assert-PluriBotTrue (-not $arguments.Contains('--add-dir "' + $fixture.MachineDirectory + '"') -and -not $arguments.Contains('--add-dir ' + $fixture.MachineDirectory + ' ')) 'The plain session was granted the machine directory.'
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath $fixture.GameNotesPath)) 'A plain session wrote game notes.'
    Assert-PluriBotTrue (-not (Test-Path -LiteralPath (Join-Path $fixture.MachineDirectory 'DLSS5-Bot.cmd'))) 'A plain session wrote the shared slot.'
    Assert-PluriBotTrue (-not (Get-PluriBotLaunchStatus $fixture).armed) 'A successful plain run did not disarm a mission that is not rerunnable.'
    Assert-PluriBotEqual (Get-PluriBotTrustMap (Read-PluriBotNotesFile -Path (Join-Path $fixture.MachineDirectory 'engine\ENGINE.md') -BeginMarker $EngineBeginMarker -EndMarker $EngineEndMarker)).Releases.Count 0 'A plain mission recorded a release.'
    # A command-line task reaches the plain prompt verbatim.
    Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', (Get-PluriBotLaunchStatus $fixture).expect)).ExitCode 0 'Headless Arm failed on a disarmed plain copy.'
    $capture = New-PluriBotSectionCapture $fixture
    $task = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('say hello {{host}} now') -Environment @{ PLURI_BOT_TEST_ARGS_PATH = $argsPath; PLURI_BOT_TEST_CWD_PATH = $cwdPath; PLURI_BOT_TEST_SECTIONS_CAPTURE_PATH = $capture }
    Assert-PluriBotEqual $task.ExitCode 0 "The plain task session failed: $($task.StandardOutput) $($task.StandardError)"
    $prompts = @(Get-ChildItem -LiteralPath $capture -Filter '*.md' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) } | Where-Object { $_.Contains('USER REQUEST') })
    Assert-PluriBotTrue ($prompts.Count -eq 1 -and $prompts[0].Contains('USER REQUEST' + $script:PackageNewline + 'say hello {{host}} now')) 'The task text did not reach the plain prompt verbatim.'
    # A run whose post-run disarm fails reports the actual arm state and does not claim success.
    Assert-PluriBotEqual (Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-arm', (Get-PluriBotLaunchStatus $fixture).expect)).ExitCode 0 'Headless Arm failed before the disarm-failure run.'
    try {
        $failed = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-execute', (Get-PluriBotLaunchStatus $fixture).expect) -Environment @{ PLURI_BOT_TEST_ARGS_PATH = $argsPath; PLURI_BOT_TEST_CWD_PATH = $cwdPath; PLURI_BOT_TEST_READONLY_PATH = $fixture.Updater }
        Assert-PluriBotEqual $failed.ExitCode 4 'A failed post-run disarm did not exit with a failure.'
        Assert-PluriBotTrue ($failed.StandardOutput.Contains('disarming failed') -and $failed.StandardOutput.Contains('The package is still armed.')) "A failed post-run disarm was not reported with the arm state: $($failed.StandardOutput)"
    }
    finally { [IO.File]::SetAttributes($fixture.Updater, [IO.FileAttributes]::Normal) }
}

Invoke-PluriBotCase 'package concurrent writes keep each other' {
    $root = Join-Path $script:ScratchRoot 'package-concurrent'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $packagePath = Join-Path $game 'DLSS5-Bot.cmd'
    [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)))
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
        # The library import does not run the entry point, so these may not exist yet.
        $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
        try {
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
            $script:PluriBotExecutingIdentity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Strict
            $stale = $script:PluriBotExecutingIdentity
            # Another window absorbs an edit meanwhile.
            [IO.File]::WriteAllBytes($packagePath, (New-PluriBotPackageVariant -Bytes ([IO.File]::ReadAllBytes($packagePath)) -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)))
            $script:PluriBotExecutingIdentity = $stale
            $written = Set-PluriBotDisarmed -Path $packagePath
            Assert-PluriBotTrue ($written.State.MissionEdited -and $written.MissionSha256 -cne $stale.MissionSha256) 'A state write overwrote another window''s mission edit.'
            $script:PluriBotExecutingIdentity = $stale
            Assert-PluriBotThrows { $null = Set-PluriBotGatedArm -Path $packagePath -ExpectMission $stale.MissionSha256 } ([InvalidOperationException]) 'Arm applied to a mission the user was not shown.' 'The mission changed in another window. The menu now shows the current mission; review it before trying again.'
        }
        finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotStartup = $saved.Startup }
    }
}

Invoke-PluriBotCase 'package tracked copy with a trusted engine passes the session preflight when armed' {
    $fixture = New-PluriBotGitFixture 'package-tracked-armed'
    [IO.File]::WriteAllBytes($fixture.Updater, $script:CandidateBytes)
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track package')
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)))
    $localAppData = Join-Path $fixture.Root 'LocalAppData'
    Write-PluriBotMachineTrustFixture -MachineDirectory (Join-Path $localAppData 'Pluri-Bot') -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
    $result = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action { Get-PluriBotGitProtection -GameDirectory $fixture.Game -UpdaterPath $fixture.Updater -GameNotesPath $fixture.Notes -BackupPath $fixture.Backup }
    Assert-PluriBotEqual $result.ShouldAbort $false 'An armed tracked copy with a trusted engine blocked the preflight.'
    Write-PluriBotMachineTrustFixture -MachineDirectory (Join-Path $localAppData 'Pluri-Bot') -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }
    $gate = Invoke-PluriBotWithLocalAppData -Path $localAppData -Action {
        $local = Read-PluriBotInstalledBootstrap -Path $fixture.Updater -GamePath
        Get-PluriBotUpdaterGitGate -Local $local -Trust (Read-PluriBotTrustState).Trust
    }
    Assert-PluriBotTrue ($gate.Tracked -and -not $gate.Backup) 'A copy whose published form matches its whole-file entry did not pass the updater gate.'
}

Invoke-PluriBotCase 'package file roles are case-sensitive in both readings' {
    $packageText = $script:PackageUtf8.GetString($script:CandidateBytes)
    Assert-PluriBotTrue ($packageText.Split('@file PROJECT.json').Length -eq 2) 'The project file header is not unique.'
    $lowercase = $script:PackageUtf8.GetBytes($packageText.Replace('@file PROJECT.json', '@file project.json'))
    foreach ($strict in @($false, $true)) {
        Assert-PluriBotThrows { $null = Get-PluriBotBootstrapIdentity -Bytes $lowercase -Strict:$strict } ([FormatException]) "A lowercase project.json was taken as the project file (strict: $strict)." 'Mission content has no PROJECT.json.'
    }
}

Invoke-PluriBotCase 'package shared AppData copy never runs a diagnosis session' {
    Invoke-PluriBotWithLocalAppData -Path (Join-Path $script:ScratchRoot 'package-slot-diagnosis') -Action {
        $slot = Get-PluriBotStorePath 'DLSS5-Bot.cmd'
        New-Item -ItemType Directory -Force (Split-Path -Parent $slot) | Out-Null
        [IO.File]::WriteAllBytes($slot, $script:CandidateBytes)
        $saved = @{ Identity = (Get-Variable -Name PluriBotExecutingIdentity -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Startup = (Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue); Console = $script:PluriBotConsole }
        try {
            $script:PluriBotExecutingIdentity = $script:CandidateIdentity
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' } }
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('d', 'Enter', 'Escape')
            Assert-PluriBotEqual (Invoke-PluriBotMenu -Path $slot) 0 'The shared copy''s menu did not close on Esc.'
            Assert-PluriBotTrue (-not ($script:PluriBotConsole.Output -join "`n").Contains('Diagnose')) 'The shared copy offered Diagnose.'
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Copy DLSS5-Bot.cmd elsewhere to use it.') 'The shared copy''s menu did not say to copy the file elsewhere.'
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            $code = Invoke-PluriBotPackageItem -Path $slot -Request ([pscustomobject]@{ Item = '--internal-diagnose'; Expect = $null; Folder = $null })
            Assert-PluriBotEqual $code 8 'The shared copy ran a headless diagnosis session.'
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Refused: the shared AppData copy is never executed.') "The shared copy's diagnosis was refused for another reason: $($script:PluriBotConsole.Output -join ' | ')"
        }
        finally { $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotStartup = $saved.Startup; $script:PluriBotConsole = $saved.Console }
    }
}

Invoke-PluriBotCase 'package first-use admission records the engine and the history it is entitled to, never a release' {
    # A DLSS copy adds to the DLSS history only with a verified own release; a copy of another mission always adds to its own.
    $pair = [string]$script:CandidateVersion + '-' + [string]$script:CandidateIdentity.MissionVersion
    $cases = [ordered]@{
        'published' = [pscustomobject]@{ Bytes = $script:CandidateBytes; Mission = 'dlss5'; History = $false }
        'edited' = [pscustomobject]@{ Bytes = (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)); Mission = 'dlss5'; History = $false }
        'edited-own-release' = [pscustomobject]@{ Bytes = (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true -OwnRelease $pair)); Mission = 'dlss5'; History = $true }
        'plain' = [pscustomobject]@{ Bytes = (New-PluriBotPlainPackageBytes); Mission = 'hello-world'; History = $true }
    }
    # A store holding neither record admits on first use. The engine writes the engine record and the history entry it is entitled to in one
    # write, but other writers leave one without the other: an edited DLSS copy's first use records only the engine, and a local engine's
    # copy records only the history entry. Such a store gets the missing record from the admission that finds it owed.
    foreach ($seed in @('empty', 'engine-only', 'history-only')) {
        foreach ($kind in $cases.Keys) {
            $case = $cases[$kind]
            $result = Invoke-PluriBotPackageInteraction -Name ('package-record-' + $kind + '-' + $seed) -Bytes $case.Bytes -Action {
                param($PackagePath)
                if ($seed -ceq 'engine-only') { Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 } -History @{} }
                if ($seed -ceq 'history-only') { Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -History @{ ($case.Mission) = @([int]$script:CandidateVersion) } }
                $before = (Read-PluriBotTrustState).Trust
                $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath))
                $lock = Enter-PluriBotBootstrapLock
                try { $admission = Invoke-PluriBotEngineAdmission -Identity $identity -State (Read-PluriBotSharedBootstrapState) }
                finally { Exit-PluriBotBootstrapLock $lock }

                return [pscustomobject]@{ Before = $before; Admission = $admission; Trust = (Read-PluriBotTrustState).Trust }
            }
            $label = "the $kind copy over a store with $seed records"
            $heldBefore = $result.Before.MissionEngines.ContainsKey($case.Mission) -and $result.Before.MissionEngines[$case.Mission].Contains([int]$script:CandidateVersion)
            Assert-PluriBotTrue (($result.Before.EngineEntries.ContainsKey([int]$script:CandidateVersion) -eq ($seed -ceq 'engine-only')) -and ($heldBefore -eq ($seed -ceq 'history-only'))) "The store for $label did not hold what the case seeded."
            $expected = if ($seed -ceq 'engine-only') { 'trusted' } else { 'first-use' }
            Assert-PluriBotEqual $result.Admission $expected "The admission of $label was $($result.Admission)."
            $trust = $result.Trust
            Assert-PluriBotEqual $trust.EngineEntries[$script:CandidateVersion] $script:CandidateIdentity.EngineSha256 "The engine entry is missing after $label."
            Assert-PluriBotEqual $trust.Releases.Count 0 "The admission of $label recorded a release."
            $held = $trust.MissionEngines.ContainsKey($case.Mission) -and $trust.MissionEngines[$case.Mission].Contains([int]$script:CandidateVersion)
            Assert-PluriBotEqual $held ($case.History -or $seed -ceq 'history-only') "The admission of $label got its mission history wrong."
        }
    }
}

Invoke-PluriBotCase 'package a marked build writes trust only in a store with the test-store marker' {
    Invoke-PluriBotPackageInteraction -Name 'package-marker-gate' -Bytes $script:CandidateDevBytes -Action {
        param($PackagePath)
        $identity = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath))
        Assert-PluriBotEqual $identity.Mark 'dev' 'The package is not the marked build this case needs.'
        Remove-Item -LiteralPath (Get-PluriBotStorePath 'test-store.marker') -Force
        $saved = @{ Identity = $script:PluriBotExecutingIdentity; Engine = $script:PluriBotExecutingEngineSha256 }
        $lock = Enter-PluriBotBootstrapLock
        try {
            $script:PluriBotExecutingEngineSha256 = $identity.EngineSha256
            $script:PluriBotExecutingIdentity = $identity
            $message = ''
            try { Write-PluriBotEngineTrust $identity } catch [IO.InvalidDataException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.Contains('writes trust only in an isolated test store') "A marked build wrote trust in a store without the marker: $message"
            Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.EngineEntries.Count 0 'The refused trust write wrote a record.'
            # A marked build records no release either, not even for unmarked release bytes it fetched.
            $message = ''
            $release = Get-PluriBotBootstrapIdentity -Bytes (ConvertTo-PluriBotUnmarkedBytes $script:CandidateBytes)
            try { Write-PluriBotReleaseTrust $release } catch [IO.InvalidDataException] { $message = $_.Exception.Message }
            Assert-PluriBotTrue $message.Contains('writes trust only in an isolated test store') "A marked build recorded a release in a store without the marker: $message"
            Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.Releases.Count 0 'The refused release write wrote a record.'
            # A local build's own record is the trust it gets in the real store, so it is written without the marker.
            $localBuild = Get-PluriBotBootstrapIdentity -Bytes (New-PluriBotLocalEngineBytes $script:CandidateBytes)
            $script:PluriBotExecutingIdentity = $localBuild
            $script:PluriBotExecutingEngineSha256 = $localBuild.EngineSha256
            Write-PluriBotLocalEngineTrust $localBuild
            Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.LocalEngines[$localBuild.EngineSha256] ([int]$localBuild.Version) 'A local build did not write its local-engine record in a store without the marker.'
            # A local build also records a release without the marker, as its update worker does for a release it fetched and verified, while
            # the dev build above was refused. The case writes the record directly from local bytes.
            Write-PluriBotReleaseTrust $release
            Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.Releases[(Get-PluriBotPairKey $release)] $release.PublishedSha256 'A local build did not record a fetched release in a store without the marker.'
            $script:PluriBotExecutingIdentity = $identity
            $script:PluriBotExecutingEngineSha256 = $identity.EngineSha256
            # The same bytes without the mark, as a release carries them, write their trust anywhere.
            $released = $identity.PSObject.Copy()
            $released.Mark = $null
            $script:PluriBotExecutingIdentity = $released
            Write-PluriBotEngineTrust $released
            Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.EngineEntries[[int]$identity.Version] $identity.EngineSha256 'An unmarked build did not write its trust.'
        }
        finally { Exit-PluriBotBootstrapLock $lock; $script:PluriBotExecutingIdentity = $saved.Identity; $script:PluriBotExecutingEngineSha256 = $saved.Engine }
    }
}

Invoke-PluriBotCase 'package a legacy adoption target is refused as a legacy package' {
    $root = Join-Path $script:ScratchRoot 'package-legacy-target'
    $game = Join-Path $root 'game'
    New-Item -ItemType Directory -Force $game | Out-Null
    $targetPath = Join-Path $game 'DLSS5-Bot.cmd'
    foreach ($version in $script:LegacyFixtures.Keys) {
        [IO.File]::WriteAllBytes($targetPath, [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $script:LegacyFixtures[$version])))
        $message = Invoke-PluriBotWithLocalAppData -Path (Join-Path $root 'localappdata') -Action {
            try { $null = Read-PluriBotInstalledBootstrap -Path $targetPath -GamePath; $null }
            catch [FormatException] { $_.Exception.Message }
        }
        Assert-PluriBotEqual $message $script:PluriBotLegacyPackageMessage "A legacy v$version adoption target was not refused as a legacy package."
    }
}

Invoke-PluriBotCase 'package blocks a legacy stage and a stage that is not a clean DLSS package' {
    $legacyBytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $script:LegacyFixtures['67']))
    $laterBytes = New-PluriBotLaterVersionBytes
    $cases = [ordered]@{
        'legacy' = [pscustomobject]@{ Bytes = $legacyBytes; Kind = 'blocked'; Reason = $script:PluriBotLegacyPackageMessage; LegacyVersion = 67 }
        'armed' = [pscustomobject]@{ Bytes = (New-PluriBotPackageVariant -Bytes $laterBytes -State (New-PluriBotStateLines -Armed $true)); Kind = 'blocked'; Reason = 'The staged file is not a DLSS package in published form.'; LegacyVersion = 0 }
        'plain' = [pscustomobject]@{ Bytes = (New-PluriBotPackageVariant -Bytes $laterBytes -Files ([ordered]@{ 'PROJECT.json' = $script:PackageUtf8.GetBytes('{"mission_id":"hello-world","rerun":false}') })); Kind = 'blocked'; Reason = 'The staged file is not a DLSS package in published form.'; LegacyVersion = 0 }
        'unknown project key' = [pscustomobject]@{ Bytes = (New-PluriBotPackageVariant -Bytes $laterBytes -Files ([ordered]@{ 'PROJECT.json' = $script:PackageUtf8.GetBytes('{"mission_id":"dlss5","mission_version":1,"rerun":true,"unknown_later_field":1}' + $script:PackageNewline) })); Kind = 'trusted'; Reason = $null; LegacyVersion = 0 }
    }
    foreach ($name in $cases.Keys) {
        $case = $cases[$name]
        $stage = Invoke-PluriBotPackageInteraction -Name ('package-stage-' + $name.Replace(' ', '-')) -Bytes $script:CandidateBytes -Action {
            # A legacy stage is written without legacy trust, which this engine never reads.
            $null = Write-PluriBotStageFixture -MachineDirectory (Get-PluriBotStorePath) -Bytes $case.Bytes -LegacyVersion $case.LegacyVersion -Untrusted:($case.LegacyVersion -gt 0)

            return (Read-PluriBotSharedBootstrapState).Stage
        }
        Assert-PluriBotEqual $stage.Kind $case.Kind "The $name stage was classified wrongly."
        Assert-PluriBotEqual $stage.Reason $case.Reason "The $name stage gave the wrong reason."
    }
}

Invoke-PluriBotCase 'package diagnosis startup with unavailable shared paths accepts the engine entry it derives' {
    Invoke-PluriBotPackageInteraction -Name 'package-diagnosis-unavailable' -Bytes $script:CandidateBytes -Action {
        param($PackagePath)
        Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 }
        # A file where the updates folder belongs makes the shared paths unavailable.
        [IO.File]::WriteAllText((Get-PluriBotStorePath 'updates'), "not a directory`r`n")
        $local = Read-PluriBotInstalledBootstrap -Path $PackagePath -GamePath
        $diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' }
        $priorOut = [Console]::Out
        try {
            [Console]::SetOut([IO.StringWriter]::new())
            $started = Invoke-PluriBotDiagnosisStartup -Path $PackagePath -Executing $local -Diagnosis $diagnosis -Reexecuted $false
        }
        finally { [Console]::SetOut($priorOut) }
        Assert-PluriBotEqual $started.Diagnosis.Reason 'git-unavailable' 'A diagnosis launch refused after deriving its engine entry.'
        Assert-PluriBotEqual (Read-PluriBotTrustState).Trust.EngineEntries[$script:CandidateVersion] $script:CandidateIdentity.EngineSha256 'The diagnosis launch did not derive its engine entry.'
    }
}

Invoke-PluriBotCase 'package Execute refuses a mission id other than the one startup ran for' {
    $armed = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)
    Invoke-PluriBotPackageInteraction -Name 'package-execute-mission-id' -Bytes $armed -Action {
        param($PackagePath)
        $saved = Get-Variable -Name PluriBotStartupMissionId -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        try {
            # As after a plain mission's startup whose window then absorbed a DLSS mission.
            $script:PluriBotStartupMissionId = 'hello-world'
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
            Assert-PluriBotEqual (Invoke-PluriBotExecute -Path $PackagePath) $script:PluriBotRefusedExitCode 'Execute ran a mission of another kind than startup ran for.'
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('a different kind of mission than this window started with') 'Execute did not say why it refused.'
        }
        finally { $script:PluriBotStartupMissionId = $saved }
    }
}

Invoke-PluriBotCase 'package absorb refuses a dropped file it cannot read safely' {
    Invoke-PluriBotPackageInteraction -Name 'package-absorb-unreadable' -Bytes $script:CandidateBytes -Action {
        param($PackagePath, $Game)
        $folder = Join-Path $Game 'edited'
        New-Item -ItemType Directory -Force $folder | Out-Null
        $oversized = Join-Path $folder 'MISSION.md'
        [IO.File]::WriteAllBytes($oversized, [byte[]]::new(2MB + 1))
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($oversized) -Headless) $script:PluriBotRefusedExitCode 'Absorb did not refuse an oversized dropped file.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Absorb refused: ' + $oversized + ' cannot be read safely') 'Absorb did not say which file it could not read.'
        Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $script:CandidateBytes) 'A refused absorb changed the package.'
        Assert-PluriBotTrue (Test-Path -LiteralPath $oversized) 'A refused absorb removed the dropped file.'
    }
}

Invoke-PluriBotCase 'package explode never overwrites a file created after its check' {
    foreach ($kind in @('file', 'directory')) {
        Invoke-PluriBotPackageInteraction -Name ('package-explode-race-' + $kind) -Bytes $script:CandidateBytes -Action {
            param($PackagePath, $Game)
            $late = Join-Path $Game @($script:PluriBotExecutingIdentity.MissionFiles.Keys)[-1]
            # The console output creates the last mission file, or a folder of that name, as soon as the first file is reported written, as an editor could.
            $output = [pscustomobject]@{ Lines = [Collections.Generic.List[string]]::new(); Late = $late; Kind = $kind }
            $output | Add-Member -MemberType ScriptMethod -Name Add -Value {
                param($Text)
                $this.Lines.Add($Text)
                if (-not $Text.StartsWith('Wrote ', [StringComparison]::Ordinal) -or (Test-Path -LiteralPath $this.Late)) { return }
                if ($this.Kind -ceq 'file') { [IO.File]::WriteAllText($this.Late, 'user content') } else { $null = [IO.Directory]::CreateDirectory($this.Late) }
            }
            $script:PluriBotConsole = [pscustomobject]@{ Queue = [Collections.Generic.List[object]]::new(); Output = $output }
            Assert-PluriBotEqual (Invoke-PluriBotExplode -Path $PackagePath -Headless) $script:PluriBotRefusedExitCode "Explode did not refuse a $kind created after its check."
            if ($kind -ceq 'file') { Assert-PluriBotEqual ([IO.File]::ReadAllText($late)) 'user content' 'Explode overwrote a file created after its check.' }
            else { Assert-PluriBotTrue ([IO.Directory]::Exists($late)) 'Explode replaced a folder created after its check.' }
            Assert-PluriBotTrue ($output.Lines -join "`n").Contains('Explode stopped at ' + $late) "Explode did not report where it stopped for a $kind."
        }
    }
}

Invoke-PluriBotCase 'package menu and new-package box act only on Enter, and the box is modal' {
    $keys = { param($List) $script:PluriBotConsole = New-PluriBotSubstitutedConsole $List }
    $read = { param($PackagePath) Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath)) -Strict }
    Invoke-PluriBotPackageInteraction -Name 'package-menu' -Bytes $script:CandidateBytes -Action {
        param($PackagePath)
        # Enter with nothing highlighted does nothing, and a menu shortcut cannot leave the box.
        & $keys @('Enter', 'x', 'Enter', 'Escape')
        Assert-PluriBotEqual (Invoke-PluriBotMenu -Path $PackagePath) 0 'Esc did not close the box.'
        Assert-PluriBotTrue (& $read $PackagePath).State.Empty 'The box acted without a highlighted choice, or let a menu choice through.'
        Assert-PluriBotTrue (-not ($script:PluriBotConsole.Output -join "`n").Contains('Wrote ')) 'Explode ran from inside the box.'
        & $keys @('k', 'Enter', 'Escape')
        Assert-PluriBotEqual (Invoke-PluriBotMenu -Path $PackagePath) 0 'Keep disarmed did not return to the menu.'
        $identity = & $read $PackagePath
        Assert-PluriBotTrue (-not $identity.State.Empty -and -not $identity.State.Armed) 'Keep disarmed did not write an explicit disarmed state.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('[a] Arm') 'The menu after the box did not offer Arm.'
        # Arm asks for confirmation, which defaults to cancel.
        & $keys @('a', 'Enter', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        Assert-PluriBotTrue (-not (& $read $PackagePath).State.Armed) 'Arm acted without confirmation.'
        & $keys @('a', 'Enter', 'y', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $armed = & $read $PackagePath
        Assert-PluriBotTrue $armed.State.Armed 'A confirmed Arm did not arm.'
        Assert-PluriBotTrue ($armed.EngineSha256 -ceq $script:CandidateIdentity.EngineSha256 -and $armed.MissionSha256 -ceq $script:CandidateIdentity.MissionSha256) 'Arming changed the engine or mission hash.'
        & $keys @('s', 'Enter', 'Escape')
        $null = Invoke-PluriBotMenu -Path $PackagePath
        $disarmed = & $read $PackagePath
        Assert-PluriBotTrue (-not $disarmed.State.Armed -and $disarmed.MissionSha256 -ceq $script:CandidateIdentity.MissionSha256) 'Disarm did not disarm, or changed the mission hash.'
    }
}

Invoke-PluriBotCase 'package box is informational and section writes refuse under the diagnosis condition' {
    $diagnosis = [pscustomobject]@{ Reason = 'git-unavailable'; Evidence = 'fixture' }
    Invoke-PluriBotPackageInteraction -Name 'package-box-diagnosis' -Bytes $script:CandidateBytes -Diagnosis $diagnosis -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Escape')
        Assert-PluriBotEqual (Invoke-PluriBotMenu -Path $PackagePath) 0 'Esc did not close the menu.'
        $text = $script:PluriBotConsole.Output -join "`n"
        Assert-PluriBotTrue ($text.Contains("What's changed") -and $text.Contains('These choices return once this is resolved') -and $text.Contains('[d] Diagnose') -and -not $text.Contains('Accept and re-arm')) "The box was not informational under the diagnosis condition: $text"
        Assert-PluriBotThrows { $null = Set-PluriBotGatedArm -Path $PackagePath } ([InvalidOperationException]) 'A section write was accepted under the diagnosis condition.' 'A startup check failed, so the package cannot be changed until Git works and DLSS5-Bot.cmd is launched again.'
    }
    # Headless Execute is refused in favor of Diagnose even on an armed copy.
    $armed = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -State (New-PluriBotStateLines -Armed $true)
    Invoke-PluriBotPackageInteraction -Name 'package-execute-diagnosis' -Bytes $armed -Diagnosis $diagnosis -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $code = Invoke-PluriBotPackageItem -Path $PackagePath -Request ([pscustomobject]@{ Item = '--internal-execute'; Expect = $null; Folder = $null })
        Assert-PluriBotEqual $code $script:PluriBotRefusedExitCode 'Headless Execute ran under the diagnosis condition.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('only --internal-diagnose runs') 'Headless Execute did not point to Diagnose.'
    }
}

Invoke-PluriBotCase 'package section writes refuse while the Git gate refuses' {
    $fixture = New-PluriBotGitFixture 'package-gate-block'
    [IO.File]::WriteAllBytes($fixture.Updater, $script:CandidateBytes)
    [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')
    [void](Invoke-PluriBotGit -Repository $fixture.Root commit -m 'test: track package')
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -MissionEdited $true)))
    # A launch accepts the unstaged edit. Staging it while the package is open makes the Git gate refuse.
    $block = Invoke-PluriBotWithLocalAppData -Path (Join-Path $fixture.Root 'LocalAppData') -Action {
        $saved = Get-Variable -Name PluriBotStartup -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        try {
            $script:PluriBotStartup = [pscustomobject]@{ Diagnosis = $null }
            Write-PluriBotMachineTrustFixture -MachineDirectory (Get-PluriBotStorePath) -Whole @{ $script:CandidateVersion = $script:CandidateIdentity.Sha256 } -Engine @{ $script:CandidateVersion = $script:CandidateIdentity.EngineSha256 }
            Assert-PluriBotEqual (Get-PluriBotSectionWriteBlock $fixture.Updater) '' 'The Git gate refused an unstaged edit of a trusted copy.'
            [void](Invoke-PluriBotGit -Repository $fixture.Root add -- 'Game/DLSS5-Bot.cmd')

            return Get-PluriBotSectionWriteBlock $fixture.Updater
        }
        finally { $script:PluriBotStartup = $saved }
    }
    Assert-PluriBotTrue $block.StartsWith('The Git check refuses changes to this package: Updater Git state blocks replacement: M  Game/DLSS5-Bot.cmd', [StringComparison]::Ordinal) "A refusing Git gate did not block section writes: [$block]"
    # Unreadable trust records also block section writes, without blaming Git.
    $block = Invoke-PluriBotPackageInteraction -Name 'package-block-notes' -Bytes $script:CandidateBytes -Action {
        param($PackagePath)
        # The engine file holds the trust records, so its damage is what blocks.
        New-Item -ItemType Directory -Force (Split-Path -Parent (Get-PluriBotEngineFilePath)) | Out-Null
        [IO.File]::WriteAllBytes((Get-PluriBotEngineFilePath), [byte[]](0xFF, 0x0D, 0x0A))

        return Get-PluriBotSectionWriteBlock $PackagePath
    }
    Assert-PluriBotTrue $block.StartsWith('The package or this machine''s trust records cannot be read', [StringComparison]::Ordinal) "Unreadable trust records did not block section writes with their own message: [$block]"
}

Invoke-PluriBotCase 'package drop confirmation, cancellation, duplicate names, verification failure and deletion of originals' {
    Invoke-PluriBotPackageInteraction -Name 'package-drop-flow' -Bytes $script:CandidateBytes -Action {
        param($PackagePath, $Game)
        $edits = Join-Path (Split-Path -Parent $Game) 'edits'
        $other = Join-Path (Split-Path -Parent $Game) 'other'
        New-Item -ItemType Directory -Force $edits, $other | Out-Null
        $source = Join-Path $edits 'INSTRUCTIONS.cleanup-boundary.md'
        $content = $script:PackageUtf8.GetBytes("## Edited by drop`r`n")
        [IO.File]::WriteAllBytes($source, $content)
        $before = [IO.File]::ReadAllBytes($PackagePath)
        $unchanged = { Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes($PackagePath)) -Right $before) $args[0]; Assert-PluriBotTrue (Test-Path -LiteralPath $source) 'A dropped file was removed.' }
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('Enter')
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($source)) 0 'A cancelled drop failed.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Absorb cancelled') 'Enter did not cancel the drop confirmation.'
        & $unchanged 'A cancelled drop changed the package.'
        $twin = Join-Path $other 'INSTRUCTIONS.cleanup-boundary.md'
        [IO.File]::WriteAllBytes($twin, $content)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($source, $twin)) 8 'Two dropped files with one name were accepted.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('two dropped files are named INSTRUCTIONS.cleanup-boundary.md') "Two dropped files with one name were refused for another reason: $($script:PluriBotConsole.Output -join ' | ')"
        & $unchanged 'A refused duplicate drop changed the package.'
        # A verification that reads back different bytes refuses the write. Only the read-back of the new body is corrupted, so the
        # package's own identity reads stay intact.
        $script:PackageMissionReader = ${function:ConvertFrom-PluriBotMissionBody}
        $script:PackageDroppedContent = $content
        Set-Item -Path 'function:script:ConvertFrom-PluriBotMissionBody' -Value {
            param($Body)
            $files = & $script:PackageMissionReader $Body
            if ($files.Contains('INSTRUCTIONS.cleanup-boundary.md') -and (Test-PluriBotByteEquality -Left ([byte[]]$files['INSTRUCTIONS.cleanup-boundary.md']) -Right $script:PackageDroppedContent)) { $files['INSTRUCTIONS.cleanup-boundary.md'] = [byte[]](0) }

            return $files
        }
        try {
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Enter')
            Assert-PluriBotEqual (Invoke-PluriBotAbsorb -Path $PackagePath -Files @($source)) 8 'A drop whose verification failed was accepted.'
            Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('Absorb verification failed for INSTRUCTIONS.cleanup-boundary.md') "The drop was refused for another reason: $($script:PluriBotConsole.Output -join ' | ')"
        }
        finally { Set-Item -Path 'function:script:ConvertFrom-PluriBotMissionBody' -Value $script:PackageMissionReader }
        & $unchanged 'A drop whose verification failed changed the package.'
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @('y', 'Enter')
        $code = Invoke-PluriBotAbsorb -Path $PackagePath -Files @($source)
        Assert-PluriBotEqual $code 0 "A confirmed drop failed: $($script:PluriBotConsole.Output -join ' | ')"
        Assert-PluriBotTrue (-not (Test-Path -LiteralPath $source)) 'A confirmed drop kept its original.'
        $after = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath)) -Strict
        Assert-PluriBotTrue ((Test-PluriBotByteEquality -Left ([byte[]]$after.MissionFiles['INSTRUCTIONS.cleanup-boundary.md']) -Right $content) -and $after.State.MissionEdited -and -not $after.State.Armed) 'The confirmed drop was not absorbed.'
        # An original changed after it was read is kept. The edit has the length of the bytes read, so only the comparison can notice it.
        $changed = Join-Path $edits 'MISSION.md'
        [IO.File]::WriteAllText($changed, 'read')
        $snapshot = Get-PluriBotPathSnapshot -Path $changed -GamePath
        $bytes = [IO.File]::ReadAllBytes($changed)
        [IO.File]::WriteAllText($changed, 'edit')
        Assert-PluriBotEqual (Get-PluriBotTestRefusal { Remove-PluriBotGuardedFile -Snapshot $snapshot -ExpectedBytes $bytes }) 'Cleanup bytes changed.' 'An original changed after reading was not refused for its bytes.'
        Assert-PluriBotEqual ([IO.File]::ReadAllText($changed)) 'edit' 'An original changed after reading was not kept as it is.'
    }
}

Invoke-PluriBotCase 'package first-use trust of a plain mission is asked and a decline refuses' {
    foreach ($answer in @('decline', 'accept')) {
        $result = Invoke-PluriBotPackageInteraction -Name ('package-first-use-' + $answer) -Bytes (New-PluriBotPlainPackageBytes) -Action {
            param($PackagePath)
            $script:PluriBotConsole = New-PluriBotSubstitutedConsole $(if ($answer -ceq 'accept') { @('y', 'Enter') } else { @('Enter') })
            $executing = Get-PluriBotBootstrapIdentity -Bytes ([IO.File]::ReadAllBytes($PackagePath)) -Strict
            try { $startup = Invoke-PluriBotPlainStartup -Path $PackagePath -Executing $executing; $outcome = 'trusted' }
            catch [IO.InvalidDataException] { $outcome = $_.Exception.Message }

            return [pscustomobject]@{ Outcome = $outcome; Asked = ($script:PluriBotConsole.Output -join "`n").Contains('Trust the engine of this hello-world package'); Trust = (Read-PluriBotTrustState).Trust }
        }
        Assert-PluriBotTrue $result.Asked "The $answer case was not asked about first-use trust."
        if ($answer -ceq 'accept') { Assert-PluriBotTrue ($result.Outcome -ceq 'trusted' -and $result.Trust.EngineEntries[$script:CandidateVersion] -ceq $script:CandidateIdentity.EngineSha256) 'An accepted first-use question did not record the engine entry.' }
        else { Assert-PluriBotTrue ($result.Outcome.StartsWith('Trusting this package''s engine was declined', [StringComparison]::Ordinal) -and -not $result.Trust.EngineEntries.ContainsKey($script:CandidateVersion)) "A declined first-use question did not refuse, or recorded trust: $($result.Outcome)" }
    }
}

Invoke-PluriBotCase 'package Execute refuses a mission changed since it was shown' {
    $edited = New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'INSTRUCTIONS.cleanup-boundary.md' = [byte[]](65) }) -State (New-PluriBotStateLines -Armed $true)
    Invoke-PluriBotPackageInteraction -Name 'package-execute-stale' -Bytes $edited -Action {
        param($PackagePath)
        $script:PluriBotConsole = New-PluriBotSubstitutedConsole @()
        $expect = [pscustomobject]@{ Version = $script:CandidateVersion; EngineSha256 = $script:CandidateIdentity.EngineSha256; MissionSha256 = $script:CandidateIdentity.MissionSha256 }
        Assert-PluriBotEqual (Invoke-PluriBotExecute -Path $PackagePath -Expect $expect) 8 'Execute ran a mission other than the one shown.'
        Assert-PluriBotTrue ($script:PluriBotConsole.Output -join "`n").Contains('The mission changed in another window') 'The stale-mission refusal was not reported.'
    }
}

Invoke-PluriBotCase 'package a command-line task under the diagnosis condition starts the diagnosis session on a disarmed copy and carries the task' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-diagnosis-task' -StubBody @('if not defined PLURI_BOT_TEST_PROMPT_CAPTURE_PATH exit /b 0', 'copy /b "%LOCALAPPDATA%\Pluri-Bot\prompts\pluri-bot-agent-prompt-*.md" "%PLURI_BOT_TEST_PROMPT_CAPTURE_PATH%" >nul', 'exit /b 0')
    # A first normal launch records trust for the executing copy, which a diagnosis-only launch requires; the copy is then disarmed.
    [void](Invoke-PluriBotIsolatedLaunch -Fixture $fixture)
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes ([IO.File]::ReadAllBytes($fixture.Updater)) -State (New-PluriBotStateLines)))
    New-Item -ItemType Directory -Force (Join-Path $fixture.Game '.git') | Out-Null
    $capture = Join-Path $fixture.StubRoot 'prompt.txt'
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('check {{host}} please') -Environment @{ PATH = (Get-PluriBotPathWithoutGit); PLURI_BOT_TEST_PROMPT_CAPTURE_PATH = $capture }
    Assert-PluriBotEqual $process.ExitCode 0 "A diagnosis task on a disarmed copy did not run: $($process.StandardOutput) $($process.StandardError)"
    Assert-PluriBotTrue $process.StandardOutput.Contains('DLSS5-Bot diagnosis-only session:', [StringComparison]::Ordinal) 'The task did not start the diagnosis-only session.'
    $prompt = [IO.File]::ReadAllText($capture, [Text.UTF8Encoding]::new($false, $true))
    Assert-PluriBotTrue ($prompt.Contains('session_mode: diagnosis-only') -and $prompt.Contains('check {{host}} please')) 'The diagnosis prompt did not carry the task text verbatim.'
}

Invoke-PluriBotCase 'package a malformed executing copy refuses with recovery guidance and still dumps its mission' {
    $fixture = New-PluriBotIsolatedLaunchFixture -Name 'package-malformed'
    $project = $script:PackageUtf8.GetBytes('{"mission_id":"dlss5","rerun":true,"unknown_later_field":"manual"}' + $script:PackageNewline)
    [IO.File]::WriteAllBytes($fixture.Updater, (New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'PROJECT.json' = $project })))
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotEqual $process.ExitCode 4 'A malformed executing copy ran.'
    Assert-PluriBotTrue ($process.StandardError.Contains('This DLSS5-Bot.cmd is damaged') -and $process.StandardError.Contains('.bkp or download the published file again')) "The malformed copy did not give recovery guidance: $($process.StandardError)"
    $dump = Join-Path $fixture.Root 'dump'
    $dumped = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--dump-payload', $dump)
    Assert-PluriBotEqual $dumped.ExitCode 0 "The malformed copy's mission was not dumped: $($dumped.StandardError)"
    Assert-PluriBotTrue (Test-PluriBotByteEquality -Left ([IO.File]::ReadAllBytes((Join-Path $dump 'PROJECT.json'))) -Right $project) 'The dumped project file differs from the embedded one.'
    # A project file that is not valid JSON is damage too, both in the executing copy and in the shared slot.
    # The package writers refuse such a file, so its base64 line is swapped in the bytes, as a hand edit would, starting from a project
    # short enough to be one base64 line.
    $shortProject = $script:PackageUtf8.GetBytes('{"mission_id":"dlss5","rerun":true}' + $script:PackageNewline)
    $packageText = $script:PackageUtf8.GetString((New-PluriBotPackageVariant -Bytes $script:CandidateBytes -Files ([ordered]@{ 'PROJECT.json' = $shortProject })))
    $projectLine = [Convert]::ToBase64String($shortProject)
    Assert-PluriBotTrue ($projectLine.Length -le 76 -and $packageText.Split($projectLine).Length -eq 2) 'The project file is not one unique base64 line.'
    $broken = $script:PackageUtf8.GetBytes($packageText.Replace($projectLine, [Convert]::ToBase64String($script:PackageUtf8.GetBytes('{"mission_id":'))))
    [IO.File]::WriteAllBytes($fixture.Updater, $broken)
    $process = Invoke-PluriBotIsolatedLaunch -Fixture $fixture -Arguments @('--internal-status')
    Assert-PluriBotEqual $process.ExitCode 4 'A copy with a broken project file ran.'
    Assert-PluriBotTrue ($process.StandardError.Contains('This DLSS5-Bot.cmd is damaged') -and $process.StandardError.Contains('.bkp or download the published file again')) "The copy with a broken project file did not give recovery guidance: $($process.StandardError)"
    $state = Invoke-PluriBotPackageInteraction -Name 'package-malformed-slot' -Bytes $script:CandidateBytes -Action {
        [IO.File]::WriteAllBytes((Get-PluriBotStorePath 'DLSS5-Bot.cmd'), $broken)

        return Read-PluriBotSharedBootstrapState -AllowMalformedCanonical -AllowUnavailable
    }
    Assert-PluriBotTrue ($state.CanonicalMalformed -and -not $state.RemoteUnavailable) 'A slot with a broken project file was not classified as malformed.'
}
