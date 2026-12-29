# Shared release tools

Pluri-Bot would hold the release tools and a GitHub Actions workflow that every mission repository uses, and each mission repository would only call them. The purpose is to make a new mission simple to create and to maintain. The user agreed to this direction on 2026-12-27 and accepted a design for it in DLSS5-Bot, [Shared release design](https://github.com/astenlund/DLSS5-Bot/blob/5663220e7f5d42143a4cad86c8d3d93849c5bd1b/.claude/specs/2026-12-27-shared-release-design.md). DLSS5-Bot has put its own release workflow on hold until Pluri-Bot has built its part. How Pluri-Bot builds the second slice has not been discussed.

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

## Open questions

- How much code do Pluri-Bot's own release workflow and the workflow for missions share?
- Which of the shared tools does Pluri-Bot already have in a form that a mission can use?
- Does a run that waits for an approval hold back the next run in the same repository? The design relies on that, and it says that GitHub's documentation does not answer the question.
- Do a rerun and a Windows runner work with a shared workflow? The trial of 2026-12-27 did not cover them.

DLSS5-Bot suggested this feature in the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`. On 2026-12-28, the user decided to track it as an active feature.
