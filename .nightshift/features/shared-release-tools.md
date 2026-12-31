# Shared release tools

Pluri-Bot holds release tools and a GitHub Actions workflow for mission repositories, and a mission repository only calls them. Only a temporary repository has used them so far, and DLSS5-Bot switches to them in its own project. The purpose is to make a new mission simple to create and to maintain. The user agreed to this direction on 2026-12-27 and accepted a design for it in DLSS5-Bot, [Shared release design](https://github.com/astenlund/DLSS5-Bot/blob/5663220e7f5d42143a4cad86c8d3d93849c5bd1b/.claude/specs/2026-12-27-shared-release-design.md). DLSS5-Bot put its own release workflow on hold until Pluri-Bot had built its part.

The feature has three slices:

1. **Engine probes.** Pluri-Bot's engine release checks the engine against the real Claude Code with a live probe of the account check. This slice is built.
2. **Shared tools and workflow.** Mission repositories build, test and release through Pluri-Bot's tools and workflow. This slice is built.
3. **Trial release.** The shared workflow releases a small mission in a temporary repository on GitHub. This slice is done.

## Engine probes

This slice was built on 2026-12-28 and reduced on 2026-12-29. `tools/Probe-AccountCheck.ps1` asks the installed Claude Code which account is signed in, and the engine's own check must accept that account, directly and through a `.cmd` file. The release suite cannot show this, because it uses only a stub Claude Code. The probe asks the user nothing, takes a few seconds and stores nothing.

The agent runs the probe before it pushes a release candidate. A failure stops the engine release. A probe that could not run does not stop it, for example when nobody is signed in to Claude Code.

The accepted design also planned a probe of the approval modes, a probe of the mission merge and a comparison of the engine code that the probes depend on, which decided whether an earlier result still counted. Both probes needed the user at a console. They were built, and both passed on engine v5 on 2026-12-29. On that day, the user decided to remove them for these reasons:

- The manual steps slowed the releases down, and no recorded run before a release had found a problem.
- After a pass, they became due again only when the engine code changed, so they did not notice a new version of a host that broke something.
- The comparison existed mainly to avoid repeating the manual probes. The account probe is quick enough to run before every candidate.

With them went the only release step that showed that the real hosts accept the engine's launch arguments and can complete a merge. The suite covers that code only with stub hosts. Therefore, whoever adds, alters or removes a launch argument starts the real program with the changed set of arguments while building the change, as the release procedure in `AGENTS.md` says.

DLSS5-Bot keeps its copies of the probes and of `Compare-LaunchFunctions.ps1` until it switches to the shared tools or decides otherwise.

## Shared tools and workflow

- A mission repository calls Pluri-Bot's workflow at a full commit hash. The workflow has the jobs that Pluri-Bot's own release workflow has: settings, test and release.
- A short script in the mission repository fetches Pluri-Bot at the same commit and runs one of its tools. The author's computer and GitHub therefore use the same version of every tool.
- Pluri-Bot provides the package build, the update of the engine pin, the test harness with its off-screen runner, the privacy sweep, the checks of a package, the interop cases, the live check and the tool for the GitHub settings. In the interop cases, the latest release updates itself to the candidate. When the updater of that release is broken, the workflow file of the mission repository can name an older release for these cases.
- Mission repositories write no release records. Pluri-Bot keeps its own, because the update of an engine pin depends on them.
- Pluri-Bot's suite covers the shared tools with a mission other than `dlss5` wherever the engine allows it.

The design says which checks of a mission release stay, which are dropped and how a failed run is handled.

When this slice was built, a mission other than `dlss5` could not pass the live check or the interop cases, because the engine named `astenlund/DLSS5-Bot` as its only release repository. The feature [Updates for any mission](updates-for-any-mission.md) lets a package on engine v6 or later name its own. DLSS5-Bot does not need that change.

### What was built

This slice was built on 2026-12-29. [Mission repositories](../../docs/mission-repositories.md) describes what a mission repository holds, how its release runs and how to go on from a failed run. The layout in `AGENTS.md` names the files.

These points go beyond the design or settle what it left open:

- The live check runs the published package from a scratch store, because the engine makes that check only from a package that lies directly in its store under its declared name. So the check needs no installed copy and never touches the store of the computer. It has not passed on a hosted runner yet, because the mission of the trial release cannot pass it.
- An interop case accepts either behavior for a copy whose release the computer has not recorded, because the engine of the earlier release decides. That engine may take the candidate whole, or it may keep the mission of the copy.
- The interop cases do not require the copy to start again, because it does so only when the engine changed.
- The tag step checks right before its push that the branch still names the tested commit. Git sends no update for a branch that does not change, so GitHub does not check it again at the instant of the push. A newer candidate that arrives in that instant needs a higher version, like one that arrives after the push.
- The script in a mission repository reads the Pluri-Bot commit from the workflow file, so the commit is written in one place.

Before the review, the live check, the pin tool and the package checks read the real releases on GitHub, and nothing wrote to GitHub. The live check passed on the published release v3-1 of DLSS5-Bot. In a scratch clone of DLSS5-Bot, the pin tool downloaded and pinned engine v5, the build tool built a package from that engine, and the package checks accepted it. In a run of the interop cases, the release v3-1 updated itself to that build. It got the build through recorded responses instead of from GitHub.

### Scope

The user approved this scope on 2026-12-29:

- Each shared tool takes the mission repository as input. The harness, the off-screen runner and the privacy sweep start from Pluri-Bot's copies, which are newer than those in DLSS5-Bot. The package build, the update of the engine pin, the checks of a package, the interop cases and the live check exist only in DLSS5-Bot and are moved from there. The release tools and the settings tools exist here, but they assume Pluri-Bot's repository, tags or files.
- Pluri-Bot's own engine release keeps a workflow file of its own, because it writes a release record and publishes four files, which a mission release does not. The two workflows share scripts where their steps are the same.
- Pluri-Bot provides templates of the two short files that a mission repository holds, the workflow file and `tools/Invoke-PluriBot.ps1`.
- The slice includes the quick win "Resolve relative paths against the current PowerShell folder", because a mission repository calls the tools from another folder.
- The slice changes no engine bytes, so it needs no new engine version.
- DLSS5-Bot switches to the shared tools in its own project.
- After the build, the slice "Trial release" follows with a separate go-ahead.

### What the trial of 2026-12-29 showed

The trial used `astenlund/release-trial`, a temporary public repository. Its workflow ran for the branches `r/v*`, put every run in one concurrency group with `cancel-in-progress: false`, and called a second workflow in the same repository. The jobs ran on `windows-latest`.

- A run that waited for an approval held back the next run in the group, which stayed pending. When the first run was cancelled, the next one started. The design relies on this.
- GitHub kept only one pending run in the group. A third run cancelled the second one, which had not started. A candidate that waits behind an open approval is therefore lost when another candidate is pushed, also when the two name different versions. The template therefore sets `queue: max`, with which GitHub keeps up to 100 pending runs according to its documentation. This trial did not test that setting, but the trial release did.
- After a rerun of the failed jobs, the second attempt listed the test job that had passed in the first attempt with its earlier result. The rerun asked for the approval again. The rerun also waited in the concurrency group.

This trial did not call a workflow in another repository from a Windows runner, and nobody approved a run in it. The trial release did both.

## Trial release

The trial release ran on 2026-12-30 in the temporary repository `astenlund/release-trial`, which called the workflow at Pluri-Bot commit `cfd976c867e6e810639611f81f4e11a4ebd2cc06`. The repository held a copy of the hello-world mission with the ID `trial`, on engine v5. Three candidates, `r/v5-1`, `r/v5-2` and `r/v5-3`, were pushed within a minute. The repository was deleted on the same day, after the trial.

- **Queue.** The first run waited for its approval, and both later runs stayed pending. They then started one after the other, so `queue: max` works.
- **Release.** After the user had approved the first run, its release job pushed the tested commit to `main` and as the tag `v5-1`, and it published the release. The published package had the SHA-256 of a build on the author's computer.
- **Live check.** It failed, as expected. Engine v5 runs the check only from a file named `DLSS5-Bot.cmd`, so the package refused at once with its usage text. The tool still asked again for 20 minutes. Since then, it stops at such a refusal. No live check has passed on a hosted runner yet.
- **Leftover branch.** The failed live check left the branch `r/v5-1` in place, and `tools/Remove-ReleaseCandidate.ps1` deleted it.
- **Failed tests.** The interop cases of the second candidate failed, because the engine updates only the mission `dlss5`. The user approved the run after its tests had failed, and the release job stopped before the tag.
- **Rejection.** The user rejected the approval request of the third run while its tests still ran. The release job ended at once, but the run ended only after its tests, and nothing was released.
- **Settings.** `tools/Set-ReleaseSettings.ps1 -Apply` created the settings. Without `-Apply`, the tool had stopped with an error before that, because the environment `release` existed without a branch policy of its own, and GitHub then answers the question about these policies with "Not Found". Since then, the tool no longer asks that question in such a case.

The trial did not rerun a failed job, and the rulesets were not tested against someone who tries to create, move or delete a release tag.

DLSS5-Bot suggested this feature in the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`. On 2026-12-28, the user decided to track it as an active feature.
