Set-StrictMode -Version Latest

# Dot-sourced by the release job's waiting step, in Pluri-Bot's own release and in the release of a mission.

function Receive-CandidateTests {
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$Run,
        [Parameter(Mandatory)][string]$Attempt,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$Folder,
        [Parameter(Mandatory)][int]$Minutes,
        [Parameter(Mandatory)][int]$PollSeconds
    )

    # Waits until the test job of the run has ended, throws unless that job passed, downloads the artifact that the job uploaded as its
    # last step into -Folder and returns the content of its tested.json, which must name the candidate commit. A question that GitHub does
    # not answer is asked again until -Minutes have passed, and then the wait fails.
    # GitHub's list of the jobs of an attempt also holds a job that the attempt did not run again, with its earlier result, so a rerun of
    # only the release job finds the tests that passed before.
    $path = 'repos/' + $Repository + '/actions/runs/' + $Run
    $clock = [Diagnostics.Stopwatch]::StartNew()
    # The answer to a question about the run, or $null when GitHub did not answer it.
    $read = {
        param([Parameter(Mandatory)][string]$Question)

        $text = & gh api ($path + $Question) | Out-String
        if ($LASTEXITCODE -ne 0) { return $null }
        try { return $text | ConvertFrom-Json }
        catch { return $null }
    }
    $wait = {
        param([Parameter(Mandatory)][string]$Reason)

        if ($clock.Elapsed.TotalMinutes -ge $Minutes) { throw "$Reason after $Minutes minutes. This job stopped before its tag step. Rerun the failed jobs." }
        Start-Sleep -Seconds $PollSeconds
    }

    while ($true) {
        $answer = & $read "/attempts/$Attempt/jobs?per_page=100"
        # GitHub puts the name of the calling job in front of the name of a job that belongs to a called workflow.
        $test = @(if ($null -ne $answer) { $answer.jobs | Where-Object { $_.name -cmatch '\A(?:.+ / )?test\z' } })
        if ($test.Count -eq 1 -and $test[0].status -ceq 'completed') { break }
        & $wait 'The test job was not seen to end'
    }
    if ($test[0].conclusion -cne 'success') { throw "The test job ended with '$($test[0].conclusion)', so this job stopped before its tag step." }

    # Each attempt that runs the tests again uploads its own result. The one of the test job above was created after that job started, and
    # an earlier attempt's was created before. The job's own ID and attempt number cannot tell them apart, because GitHub gives a job that
    # the attempt did not run again new ones; only its times stay. The job uploads its result before it ends, so a list without the result
    # gets only a few minutes, and none when an earlier list held it: GitHub no longer lists a result that has expired, and waiting does not
    # bring it back.
    $unlisted = [Diagnostics.Stopwatch]::new()
    $seen = $false
    while ($true) {
        $reason = 'The result of the test job was not listed'
        $answer = & $read '/artifacts?per_page=100'
        $newest = if ($null -ne $answer) { $answer.artifacts | Where-Object { $_.name -cmatch '\Atested-candidate-[1-9][0-9]*\z' -and $_.created_at -ge $test[0].started_at } | Sort-Object { [int]($_.name -creplace '\D') } | Select-Object -Last 1 }
        if ($null -ne $newest) {
            $seen = $true
            $null = New-Item -ItemType Directory -Force $Folder
            $null = & gh run download $Run --repo $Repository --name $newest.name --dir $Folder
            if ($LASTEXITCODE -eq 0) { break }
            # gh refuses to replace a file that a download cut short has left.
            Remove-Item -LiteralPath $Folder -Recurse -Force
            $reason = 'The result of the test job could not be downloaded'
        }
        elseif ($null -ne $answer) {
            $unlisted.Start()
            if ($seen -or $unlisted.Elapsed.TotalMinutes -ge [Math]::Min(10, $Minutes)) { throw 'GitHub lists no result of the test job, so this job stopped. When the result has expired or was deleted, a rerun of only the failed jobs creates no new one; the release procedure says how to go on.' }
        }
        & $wait $reason
    }
    $tested = Get-Content -LiteralPath (Join-Path $Folder 'tested.json') -Raw | ConvertFrom-Json -DateKind String
    if ($tested.commit -cne $Commit) { throw "The test job tested $($tested.commit), not the candidate $Commit, so this job stopped before its tag step." }

    return $tested
}
