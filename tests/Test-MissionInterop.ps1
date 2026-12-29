# Loaded by Test-MissionCases.ps1 when there is an earlier release to update: the interop cases, in which the updater of that release, at
# $interopPrevious, updates a copy of itself to the candidate at $UpdaterPath. They do not depend on what the mission says. An engine
# updates only packages of the mission dlss5 so far, so with any other mission these cases fail.

function Invoke-PluriBotInteropUpdate {
    param([Parameter(Mandatory=$true)][string]$Scenario)

    # Runs the earlier release's updater on one copy in a child process with no console input, so a question that it asks fails instead of
    # waiting, and returns its description of the copy after the update.
    $scratch = Join-Path $script:ScratchRoot ('interop-' + $Scenario)
    $output = @($null | & pwsh -NoProfile -File (Join-Path $PSScriptRoot 'Update-MissionInteropCopy.ps1') -Previous $interopPrevious -Candidate $UpdaterPath -Scratch $scratch -Scenario $Scenario 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "The $Scenario update exited with code ${LASTEXITCODE}: $(ConvertTo-PluriBotUnwrappedText ($output | Out-String))" }
    $result = ($output | Select-Object -Last 1 | Out-String) | ConvertFrom-Json
    Assert-PluriBotEqual $result.staging 'staged' "The earlier release did not stage the candidate: $($result | ConvertTo-Json -Compress)"
    Assert-PluriBotEqual $result.engineSha256 $result.candidateEngineSha256 "The copy did not end with the candidate's engine: $($result | ConvertTo-Json -Compress)"

    return $result
}

Invoke-PluriBotCase 'interop the earlier release takes the candidate whole into a copy whose release this machine recorded' {
    $result = Invoke-PluriBotInteropUpdate -Scenario recorded
    Assert-PluriBotTrue ($result.publishedSha256 -ceq $result.candidatePublishedSha256 -and -not $result.missionEdited) "The copy is not the candidate's published form: $($result | ConvertTo-Json -Compress)"
}

Invoke-PluriBotCase 'interop the earlier release updates a copy whose release this machine has not recorded' {
    # The earlier engine decides whether such a copy counts as unedited and takes the candidate whole, or as edited and keeps its mission.
    $result = Invoke-PluriBotInteropUpdate -Scenario stock
    $whole = $result.publishedSha256 -ceq $result.candidatePublishedSha256 -and -not $result.missionEdited
    $kept = $result.missionSha256 -ceq $result.previousMissionSha256 -and $result.missionEdited
    Assert-PluriBotTrue ($whole -or $kept) "The copy holds neither the candidate nor its own mission on the candidate's engine: $($result | ConvertTo-Json -Compress)"
}

Invoke-PluriBotCase 'interop the earlier release keeps an edited mission and gives the copy the candidate''s engine' {
    $result = Invoke-PluriBotInteropUpdate -Scenario edited
    Assert-PluriBotTrue ($result.keepsEdit -and $result.missionEdited) "The update did not keep the edited mission: $($result | ConvertTo-Json -Compress)"
}
