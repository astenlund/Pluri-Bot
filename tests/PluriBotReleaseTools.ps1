# Dot-sourced by the case files whose cases run a release tool against the stub gh.

function New-PluriBotReleaseToolsFixture {
    param([Parameter(Mandatory=$true)][string]$Name)

    # A copy of the release tools in a folder laid out as this repository, with an engine file, a base and their checksum files in build\,
    # and tests\Stub-PluriBotGh.ps1 as gh first on the child's PATH, so a case runs a tool as the release workflow does without reaching
    # GitHub through Invoke-PluriBotReleaseTool.
    $root = Join-Path $script:ScratchRoot $Name
    $stub = Join-Path $root 'stub'
    $build = Join-Path $root 'build'
    $null = New-Item -ItemType Directory -Force $build, $stub
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\tools') -Destination $root -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Stub-PluriBotGh.ps1') -Destination (Join-Path $stub 'gh.ps1')
    foreach ($file in @('engine.cmd', 'Pluri-Bot.cmd')) {
        $bytes = [Text.Encoding]::ASCII.GetBytes("fixture $file`r`n")
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        [IO.File]::WriteAllBytes((Join-Path $build $file), $bytes)
        [IO.File]::WriteAllText((Join-Path $build ($file + '.sha256')), $hash + '  ' + $file + "`r`n", [Text.ASCIIEncoding]::new())
    }

    return [pscustomobject]@{ Root = $root; Stub = $stub; Build = $build }
}

function Invoke-PluriBotReleaseTool {
    param([Parameter(Mandatory=$true)]$Fixture, [Parameter(Mandatory=$true)][string]$Tool, [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$Arguments, [Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Rules)

    # Runs the fixture's copy of a tool against a plan of the stub's answers and returns its exit code, its output with the lines of the
    # error view joined back without its color codes and gutter, and the gh calls it made, each as its arguments joined with single spaces.
    # The error view is colored when the tool runs under the off-screen runner, and a color code before the gutter would keep it.
    $plan = Join-Path $Fixture.Root ('plan-' + [Guid]::NewGuid().ToString('N') + '.json')
    $log = $plan + '.log'
    [IO.File]::WriteAllText($plan, (ConvertTo-Json -InputObject ([ordered]@{ log = $log; rules = @($Rules) }) -Depth 6), [Text.UTF8Encoding]::new($false))
    $environment = @{ PATH = ($Fixture.Stub + ';' + $env:PATH); PLURI_BOT_TEST_GH_PLAN = $plan }
    $process = Invoke-PluriBotProcessWithInput -FilePath 'pwsh' -Arguments (@('-NoProfile', '-File', (Join-Path $Fixture.Root ('tools\' + $Tool))) + $Arguments) -InputLines @() -WorkingDirectory $Fixture.Root -Environment $environment
    $calls = if (Test-Path -LiteralPath $log) { @([IO.File]::ReadAllLines($log) | ForEach-Object { @($_ | ConvertFrom-Json) -join ' ' }) } else { @() }
    $plain = ($process.StandardError + $process.StandardOutput) -replace ('[' + [char]27 + '][[][0-9;]*m'), ''
    $text = ($plain -split "`n" | ForEach-Object { $_.Trim().TrimStart('|').Trim() }) -join ' '

    return [pscustomobject]@{ ExitCode = $process.ExitCode; Text = $text; Calls = $calls }
}

function New-PluriBotReleaseListingAnswer {
    param([Parameter(Mandatory=$true)][AllowEmptyCollection()][object[]]$Releases)

    # The stub's answer to `gh api --paginate --slurp` over the release listing: one page holding the releases, each {tag, draft, assets}.
    # An asset is a name, or {id, name, state} for one whose upload GitHub cut off. With an array as its input object, -AsArray wraps the
    # page in the outer array of pages.
    $page = @($Releases | ForEach-Object { [ordered]@{ tag_name = $_.tag; draft = $_.draft; assets = @($_.assets | ForEach-Object { if ($_ -is [string]) { [ordered]@{ id = 1; name = $_; state = 'uploaded' } } else { $_ } }) } })

    return ConvertTo-Json -InputObject $page -Depth 5 -Compress -AsArray
}
