# Shared release tools

Pluri-Bot would hold the release tools and a GitHub Actions workflow that every mission repository uses, and each mission repository would only call them. The purpose is to make a new mission simple to create and to maintain. The user agreed to this direction on 2026-12-27 and accepted a design for it in DLSS5-Bot, [Shared release design](https://github.com/astenlund/DLSS5-Bot/blob/5663220e7f5d42143a4cad86c8d3d93849c5bd1b/.claude/specs/2026-12-27-shared-release-design.md). DLSS5-Bot has put its own release workflow on hold until Pluri-Bot has built its part. How Pluri-Bot builds that part has not been discussed.

The feature has two slices:

1. **Engine probes.** The live probes of the AI hosts become a part of Pluri-Bot's engine release.
2. **Shared tools and workflow.** Mission repositories build, test and release through Pluri-Bot's tools and workflow.

The design needs both slices before DLSS5-Bot can replace its own tools. The probes come first because they are the smaller part, and because the backlog makes every later slice wait for the first one.

## Engine probes

DLSS5-Bot holds three probes that run the installed AI hosts, although they test engine code:

- `Probe-AccountCheck.ps1` runs the account check of Claude Code as the engine does.
- `Probe-ApprovalModes.ps1` starts the installed hosts in each approval mode, and the user checks each window and answers.
- `Probe-MissionMerge.ps1` lets each installed host merge an edited mission, and the user takes part in it.

`Compare-LaunchFunctions.ps1` compares the functions that start a host or run its account check in two packages. When none of them changed, the earlier results of the account check and the approval modes still count.

These decisions apply, which the user accepted with the design:

- The probes and the comparison move to Pluri-Bot's engine release, so that one result per engine serves every mission.
- A failed probe blocks the engine release. A probe that could not run does not block it, but it is due again at the next engine release.

DLSS5-Bot reported on 2026-12-27 that it had not run the probes on engine v4, although v4 changes functions that are involved in starting a host. The design asks for one run of the probes on v4 before DLSS5-Bot releases a package with that engine. A probe that could not run does not hold that release back either.

## Shared tools and workflow

- A mission repository calls Pluri-Bot's workflow at a full commit hash. The workflow has the jobs that Pluri-Bot's own release workflow has: settings, test and release.
- A short script in the mission repository fetches Pluri-Bot at the same commit and runs one of its tools. The author's computer and GitHub therefore use the same version of every tool.
- Pluri-Bot provides the package build, the update of the engine pin, the test harness with its off-screen runner, the privacy sweep, the checks of a package, the interop cases, the live check and the tool for the GitHub settings. In the interop cases, the latest release updates itself to the candidate.
- Mission repositories write no release records. Pluri-Bot keeps its own, because the update of an engine pin depends on them.
- Pluri-Bot's suite covers the shared tools with a mission other than `dlss5` wherever the engine allows it.

The design says which checks of a mission release stay, which are dropped and how a failed run is handled.

A mission other than `dlss5` can build and test with these tools, but it cannot pass the live check or the interop cases yet. The engine names `astenlund/DLSS5-Bot` as its only release repository. The slice "Updates for published bundles" of [Multi-mission packages](multi-mission-packages.md) holds the change that lets a package name its own release repository. DLSS5-Bot does not need that change.

## Open questions

### Engine probes

- When in the engine release do the probes run, and where is their result recorded? They need installed hosts, and two of them need the user, so they do not fit a job on a GitHub-hosted runner.
- Which package do the probes and the comparison test? They read a DLSS5-Bot package today.

### Shared tools and workflow

- How much code do Pluri-Bot's own release workflow and the workflow for missions share?
- Which of the shared tools does Pluri-Bot already have in a form that a mission can use?
- Does a run that waits for an approval hold back the next run in the same repository? The design relies on that, and it says that GitHub's documentation does not answer the question.
- Do a rerun and a Windows runner work with a shared workflow? The trial of 2026-12-27 did not cover them.

DLSS5-Bot suggested this feature in the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`. On 2026-12-28, the user decided to track it as an active feature.
