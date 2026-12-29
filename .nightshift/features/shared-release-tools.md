# Shared release tools

Pluri-Bot would hold the release tools and a GitHub Actions workflow that every mission repository uses, and each mission repository would only call them. The purpose is to make a new mission simple to create and to maintain. The user agreed to this direction on 2026-12-27 and accepted a design for it in DLSS5-Bot, [Shared release design](https://github.com/astenlund/DLSS5-Bot/blob/5663220e7f5d42143a4cad86c8d3d93849c5bd1b/.claude/specs/2026-12-27-shared-release-design.md). DLSS5-Bot has put its own release workflow on hold until Pluri-Bot has built its part. The user approved the scope of the second slice on 2026-12-29.

The feature has two slices:

1. **Engine probes.** Pluri-Bot's engine release checks the engine against the real Claude Code with a live probe of the account check. This slice is built.
2. **Shared tools and workflow.** Mission repositories build, test and release through Pluri-Bot's tools and workflow.

The design needs both slices before DLSS5-Bot can replace its own tools. The probes come first because they are the smaller part, and because the backlog makes every later slice wait for the first one.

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
- Pluri-Bot provides the package build, the update of the engine pin, the test harness with its off-screen runner, the privacy sweep, the checks of a package, the interop cases, the live check and the tool for the GitHub settings. In the interop cases, the latest release updates itself to the candidate.
- Mission repositories write no release records. Pluri-Bot keeps its own, because the update of an engine pin depends on them.
- Pluri-Bot's suite covers the shared tools with a mission other than `dlss5` wherever the engine allows it.

The design says which checks of a mission release stay, which are dropped and how a failed run is handled.

When this slice is built, a mission other than `dlss5` will be able to build and test with these tools, but it will not pass the live check or the interop cases before the slice "Updates for published bundles" of [Multi-mission packages](multi-mission-packages.md) is delivered. Until then, the engine names `astenlund/DLSS5-Bot` as its only release repository, and that slice lets a package name its own. DLSS5-Bot does not need that change.

### Scope

The user approved this scope on 2026-12-29:

- Each shared tool takes the mission repository as input. The harness, the off-screen runner and the privacy sweep start from Pluri-Bot's copies, which are newer than those in DLSS5-Bot. The package build, the update of the engine pin, the checks of a package, the interop cases and the live check exist only in DLSS5-Bot and are moved from there. The release tools and the settings tools exist here, but they assume Pluri-Bot's repository, tags or files.
- Pluri-Bot's own engine release keeps a workflow file of its own, because it writes a release record and publishes four files, which a mission release does not. The two workflows share scripts where their steps are the same.
- Pluri-Bot provides templates of the two short files that a mission repository holds, the workflow file and `tools/Invoke-PluriBot.ps1`.
- The slice includes the quick win "Resolve relative paths against the current PowerShell folder", because a mission repository calls the tools from another folder.
- The slice changes no engine bytes, so it needs no new engine version.
- DLSS5-Bot switches to the shared tools in its own project.
- After the build, a trial release in the temporary repository `astenlund/release-trial` tests the whole workflow up to the publication. It needs a pushed Pluri-Bot commit, a deploy key and the user's approval, so it needs a separate go-ahead. Its live check cannot pass, because the engine reads only the releases of DLSS5-Bot.

### What the trial of 2026-12-29 showed

The trial used `astenlund/release-trial`, a temporary public repository. Its workflow ran for the branches `r/v*`, put every run in one concurrency group with `cancel-in-progress: false`, and called a second workflow in the same repository. The jobs ran on `windows-latest`.

- A run that waited for an approval held back the next run in the group, which stayed pending. When the first run was cancelled, the next one started. The design relies on this.
- GitHub kept only one pending run in the group. A third run cancelled the second one, which had not started. A candidate that waits behind an open approval is therefore lost when another candidate is pushed, also when the two name different versions.
- After a rerun of the failed jobs, the second attempt listed the test job that had passed in the first attempt with its earlier result. The rerun asked for the approval again. The rerun also waited in the concurrency group.

The trial did not call a workflow in another repository from a Windows runner, and nobody approved a run in it.

DLSS5-Bot suggested this feature in the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`. On 2026-12-28, the user decided to track it as an active feature.
