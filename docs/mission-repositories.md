# Mission repositories

A mission repository holds one mission and releases it as a package on GitHub. Pluri-Bot holds the tools that build, test and release the package, and a GitHub Actions workflow that runs them. The mission repository calls both at one Pluri-Bot commit, so the author's computer and GitHub use the same version of every tool.

A package updates itself from the repository that its mission names in `release_repository`, as the section "How copies update" describes. This needs engine v6 or later. An engine before v6 reads updates only for the mission `dlss5`, and it refuses a `PROJECT.json` that holds the field. So release a mission other than `dlss5` for the first time on engine v6 or later. On an older engine, its copies would never update themselves, so the package checks refuse it before the release. Updates of such a mission from real releases on GitHub are not proven yet. So make the [trial of mission updates](../.nightshift/features/mission-update-trial.md) before the first release of any mission other than `dlss5`, except the test mission of the trial itself.

## What a mission repository holds

| Path | Content |
| --- | --- |
| `mission-<id>/` | The files of the mission, `MISSION.md` and `PROJECT.json` among them. `<id>` is the `mission_id` in `PROJECT.json`, which must also declare `mission_version` and `package_file`. The file name cannot hold two periods in a row, because GitHub would change it in the release. After the first release, `package_file` must stay the same, because the package checks and the released copies look for the files of the latest release under that name. For the mission `dlss5`, it is `DLSS5-Bot.cmd`. Every other mission must also declare `release_repository`, the name of this repository on GitHub in the form `owner/name`. |
| `engine/engine.cmd` and `engine/pin.json` | The engine and the published Pluri-Bot release that it comes from. `Update-EnginePin.ps1` writes both, also the first time. |
| `tests/Test-*.ps1` | The cases of the mission. At least one case must exist, because the suite fails without one. |
| `.github/workflows/release.yml` | A copy of `tools/mission-template/release.yml`, which calls Pluri-Bot's workflow at a full commit hash. |
| `tools/Invoke-PluriBot.ps1` | A copy of `tools/mission-template/Invoke-PluriBot.ps1`, which runs Pluri-Bot's tools at that same commit. |
| `.gitignore` | At least `/build/` and `/.tmp/`, because the tools write into these folders and the release refuses a checkout with changed files. |
| `.gitattributes` | The line `* -text`, so that Git stores and checks out every file byte for byte. |

The engine accepts `MISSION.md` and `PROJECT.json` only as UTF-8 without a byte-order mark. `MISSION.md` must also have CRLF line endings and end with a line break. The pinned engine must keep the exact bytes that its pin names. The line in `.gitattributes` keeps Git from changing either of them. Add it before the first commit, and save the mission files in this form.

For a new mission, start from the files in `missions/hello-world/` of Pluri-Bot, which show the form that the engine requires of `MISSION.md` and `PROJECT.json`. Copy them into `mission-<id>/`, set `mission_id` to your ID and add `package_file` and `release_repository`. The repository must also be a Git repository of its own before you run a tool.

There is no settings file. The tools read the mission ID, the mission version and the package name from `PROJECT.json`, the engine version from `engine/pin.json`, and the repository on GitHub from the address of `origin`.

A case file in `tests/` holds only helper functions and calls of `Invoke-PluriBotCase`. The shared suite loads the file after `tests/PluriBotHarness.ps1`, so the case file does not load the harness itself. The package under test is at `$UpdaterPath`, and the mission repository is at `$MissionRoot`.

## How copies update

A package whose mission declares `release_repository` looks for a newer release there while a session runs. The next launch of the copy applies the release and disarms the copy. A copy with an edited mission keeps its mission and takes only the new engine, and the package then offers the mission of the release to take or merge when that mission differs from the one that the edit replaced, or when the computer does not know which mission the edit replaced. A package of a mission other than `dlss5` that declares no `release_repository` never looks for updates.

A computer accepts an update only under these conditions:

- The release holds the same mission ID, the same `package_file` and the same `release_repository` as the copy. The first update that the computer downloads completely for a mission ID ties that ID to its repository, and the computer then refuses updates for that ID from any other repository. So keep all three the same after the first release. For the mission `dlss5`, only the mission ID of the copy counts, because its copies always look for `DLSS5-Bot.cmd` in the releases of `astenlund/DLSS5-Bot`.
- Neither half of the version is lower than what the computer has recorded for the mission. For the mission version, only releases of the same repository count. When the computer has no record of the copy's own release, neither half may be lower than the version of the copy itself. For the mission `dlss5`, only the engine version of the copy counts then.
- The engine comes from the same vendor as the engine of the first run. Every engine names its vendor, which is the GitHub repository that publishes it. The first run of a mission on a computer locks the mission to that vendor there. After that, the computer refuses to start a package of the mission with an engine from another vendor, also when the user replaced the file by hand.
- The engine is the one that its vendor published. The engine release `v<n>` in the vendor's repository must hold `engine.cmd` and `engine.cmd.sha256`, and both must match the engine in the package. The computer asks GitHub for this before it keeps an update for the next launch, also when the user has already approved that engine at the first run of another package. It asks once for each engine and records the engine that it found. If GitHub does not answer, the copy stays as it is, and the next session tries again.
- The engine in the package accepts the mission in the package. The computer runs this check after the check at the vendor and before it keeps the update. `tools/Test-MissionPackage.ps1` finds a mission that its engine does not accept before a release, so the computer finds one only in a package that was published without the shared tools. A computer that cannot run the check also leaves the copy as it is, and a later session or launch tries again.

When a copy looked for a release and did not get it for one of these reasons, the session says why when it ends. When the session ended before the check did, the next launch of the mission says it instead. For the mission `dlss5`, both tell only that the check of the engine at its vendor failed.

The lock does not protect a user against the vendor itself, because it only keeps other vendors out.

A fork of Pluri-Bot can publish engines of its own. It names its own repository in `$script:PluriBotEngineVendor` in `engine/payload.ps1`, leaves `$script:PluriBotOriginalVendor` unchanged, and publishes each engine as Pluri-Bot does. A package on an engine without such a release runs, but no copy updates to it.

## Running a tool

The tools run on Windows and need PowerShell 7.5 or later and Git. The tools that read or change GitHub, such as `Update-EnginePin` and `Set-ReleaseSettings`, also need the GitHub CLI (`gh`) with a signed-in account. A package on engine v5 or later also runs in PowerShell 7.4, but one on an older engine needs 7.5. Run a tool from the root of the mission repository by its name, followed by its own parameters:

```powershell
pwsh -NoProfile -File tools/Invoke-PluriBot.ps1 Build-MissionPackage
```

The first use of a commit fetches Pluri-Bot into `.tmp/`. The script passes the repository to the tool as `-Root`. These are the tools that the author uses:

| Tool | What it does |
| --- | --- |
| `Update-EnginePin -Tag v<n>` | Pins the engine of a published Pluri-Bot release. It refuses an engine that Pluri-Bot has given up, and one whose release has not finished. |
| `Build-MissionPackage` | Builds the package into `build/`. With `-PluriBotTree <folder>`, it uses the engine of a Pluri-Bot working tree, and the package is then a dev build that cannot be released. |
| `Invoke-MissionSuite` | Runs the cases on a hidden desktop. With `-Previous <package>`, it also runs the interop cases, in which that earlier release updates itself to the build. After you stop a run, call the tool with `-RestoreOnly` at once, because the run changes the console host setting of the computer. |
| `Invoke-PrivacySweep -Range <range>` | Searches the commits of a push for the terms in the author's own terms file, and for paths of a home folder, email addresses, tokens and keys. It fails when it finds one in a commit message or in a file that `.privacy-exempt` does not list, and also when it cannot read the terms file or a commit. |
| `Set-ReleaseSettings` | Shows the GitHub settings that a release needs, and creates them with `-Apply`. |
| `Test-ReleaseSettings` | Checks these settings. |
| `Remove-ReleaseCandidate -Branch r/v<engine>-<mission>` | Deletes a candidate branch whose release is published, if the run could not. |

To move to a newer Pluri-Bot, change the commit hash in `.github/workflows/release.yml`. When one of the two templates has changed, copy it again. In the workflow file, then set the commit hash again, and also `interop_release` if your file still needs it.

## Releasing

The repository must be public and belong to a personal GitHub account. On the plans Free, Pro and Team, GitHub offers the approval only for public repositories. An organization cannot own the repository, because the workflow accepts only the owner as the person who approves a release. Before the first release, the owner runs `Set-ReleaseSettings -Apply` once, with `gh` signed in as the owner. The tool creates the deploy key with `ssh-keygen`, which belongs to OpenSSH. The section "GitHub settings" of `AGENTS.md` describes the settings, which are the same as Pluri-Bot's own.

The workflow cannot check these conditions, so meet all of them before every push of a candidate, also when you push a changed one:

- An independent review of all the changes that the push publishes found nothing that still needs a repair.
- `Invoke-PrivacySweep` passes over the commits that the push publishes. Before the first sweep, write the terms that must never be published into `%LOCALAPPDATA%\Pluri-Bot\release-records\sweep-terms.txt`, one on each line, or name another file with `-TermsPath`. For the first push to a new repository, use `-Range HEAD`. The approval on GitHub comes after the push, so it cannot protect what the push has already made public.
- The user has agreed to the push.

Then push the reviewed commit as the branch `r/v<engine>-<mission>`. It must hold every commit of `main`, and `main` must exist on GitHub, so push it before the first candidate. The conditions above apply to that push too. The push of a candidate starts the workflow, which runs three jobs:

1. **Settings.** It checks that the approval and the tag rules are in force. The other jobs start only after that.
2. **Test.** It builds the package, checks it, and runs the mission's cases and the interop cases. It keeps the tested package as an artifact of the run.
3. **Release.** It asks the owner of the repository for approval, which the owner can give while the tests still run. After the approval and the tests, it pushes the tested commit to `main` and as the tag `v<engine>-<mission>` in one push. It then publishes the tested package, waits until the package itself finds the release on GitHub, and deletes the branch. This last check is the live check.

On engine v6 or later, the package checks require that the package updates itself from the repository that publishes the release, because otherwise no copy could find the release or a later correction of it. For a mission other than `dlss5`, `release_repository` must name that repository. On an older engine, they refuse every mission other than `dlss5`, and they refuse that mission in any repository other than `astenlund/DLSS5-Bot`. They also require the engine of a published Pluri-Bot release that Pluri-Bot has not given up. The release job checks the latter again right before the tag and right before the publication. They also require a version of which neither half is lower, and at least one half is higher, than in the latest release. A mission whose files changed needs a new `mission_version`. While the repository has no published release, there is nothing to compare with, so the comparison and the interop cases are skipped. The interop cases are also skipped when the mission is not `dlss5` and the earlier release declares no `release_repository`, because the copies of that release never update themselves.

The runs of a repository take turns, and a run that waits for an approval holds back every later run. So when you replace a candidate, reject the approval request of its earlier run, also when that request appears only later. The run of the new commit can then start.

### When a run fails

What you can do depends on how far the release got. So look on GitHub first whether the tag `v<engine>-<mission>` exists, which commit it marks and whether its release is published. Then follow the case below that applies. These rules hold in every case:

- GitHub reruns the jobs of a run only after the run has ended. So reject an approval request that is still open first. A rerun of the release job asks for the approval again, and it holds back later runs until the owner of the repository answers.
- GitHub allows a rerun only within 30 days of the first run.
- When the test job has passed, a rerun of only the failed jobs uses the result of those tests, which GitHub keeps as an artifact of the run. When GitHub no longer keeps that result, only a rerun of all jobs creates a new one. The result is gone when somebody has deleted it, or when it has expired, which happens within the 30 days only if the repository keeps artifacts for a shorter time.
- A rerun of all jobs works only while the candidate branch still names the commit of the run and the candidate holds every commit of `main`.
- When you delete a candidate branch by hand, look at the commit that it names first. Leave the branch alone when that is a newer commit than the one of the failed run.

#### The tag does not exist

Nothing has been released, and the version is still free. When the repair changes the engine or the mission version, push the candidate as the branch of the new version and delete the old branch. The new version must also pass the package checks next to the latest release: they refuse it when one half is lower than in that release, or when both halves are the same.

- **The candidate caused the failure.** Reject the approval request of the run if it is still open. Fix the problem, meet the conditions for a push again and push the branch. When the repair keeps the version, that is the same branch.
- **Something else caused it**, such as a lost connection. Rerun the failed jobs, or all jobs when GitHub no longer keeps the result of the tests.
- **`main` holds a commit that the candidate lacks.** Bring the candidate up to date with `main`, review what changed and push the branch again.
- **The branch names a newer commit.** Reject the approval request of this run if it is still open, and use the run of the newer commit.
- **GitHub now names another latest release than the one that the tests used.** Rerun all jobs, so that the tests use that release. If the package checks would refuse the candidate's version next to that release, give the candidate a higher version instead.
- **Pluri-Bot has given up the pinned engine.** Pin another engine, which gives the candidate a new version. An older engine than the one in the latest release does not qualify, so you may have to wait for a newer engine.
- **The updater of the latest release is broken**, so the interop cases cannot pass. Name an older published release as `interop_release` in the workflow file, and remove it after the release that fixes the updater.
- **GitHub no longer allows a rerun.** Delete the branch and push the same commit again, which starts a new run.

#### The tag marks the commit of this run, and the release is not published

Rerun the failed jobs, or all jobs when GitHub no longer keeps the result of the tests or now names another latest release than the one that the tests used. The rerun accepts the tag. It keeps a draft that holds the tested files, and it uploads a file that the draft lacks or whose upload GitHub cut off. When it stops because the draft holds other files, delete the draft and rerun the failed jobs.

Give the version up when Pluri-Bot has given up the pinned engine, when the package checks would refuse its version next to the latest release, or when the rerun that you need is no longer possible. Delete the draft if there is one, delete the candidate branch, and release the change under a higher version. The tag stays, because nobody can move or delete a release tag.

#### The tag marks another commit

That commit has taken the version, and no rerun can release this candidate. Give the candidate a higher version, review it and push it as the branch of that version.

#### The release is published

The release stays published, and nobody replaces its files. Do not rerun all jobs, because the test job refuses a version that is already published.

- **The release is bad**, for example because the run found other files in it than the tested ones. Release a fix under a higher version. This works only when the package checks can still download the package of the bad release with a matching `.sha256` file and read it as a valid mission package. Otherwise they refuse every candidate while that release is the latest one, and the owner of the repository must decide what happens to it.
- **The run could not read the published files.** Rerun the failed jobs, which reads them again. When GitHub no longer allows that rerun or no longer keeps the result of the tests, check out the tag, run `Build-MissionPackage`, and compare the package and its `.sha256` file in `build/` with the two published files. Copies need both files to update.
- **The live check failed.** It can pass only while the release is the latest one, and only in the repository from which the package updates itself. For the mission `dlss5`, that is `astenlund/DLSS5-Bot`, and for any other mission, it is the one that `release_repository` names. When both conditions hold, rerun the failed jobs, because GitHub can name the earlier release for a while. When GitHub no longer allows that rerun or no longer keeps the result of the tests, make the check yourself: check out the tag, run `Build-MissionPackage` and then `Invoke-LiveCheck -Tag v<engine>-<mission>`. When the live check cannot pass, leave it out and rerun nothing.
- **The candidate branch still exists.** When no rerun will delete it, run `Remove-ReleaseCandidate -Branch r/v<engine>-<mission>`.
