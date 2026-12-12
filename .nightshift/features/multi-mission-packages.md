---
status: exploring
---

# Multi-mission packages

Let one `.cmd` package carry several missions (user idea, 2026-12-12). Pluri-Bot is multi-purpose, so this design speaks of a mission's target rather than a game, although the first missions it combines serve games (user direction, 2026-12-12). Connected to the [Composable AI bootstrap builder](composable-bootstrap-builder.md), whose absorb today takes loose mission files into the one mission a package carries, and to the [HDR mission](hdr-mission.md) and [Reflex 2 mission](reflex2-mission.md) drafts, whose packages could be combined with DLSS5-Bot this way.

## Packaging and updates

When a package absorbs another `.cmd` package, it merges the incoming mission and tooling. If the incoming package has a newer engine version, the package offers an engine upgrade. A combined package tracks the version of each mission it carries, and each mission can upgrade on its own when the update check finds a newer version of that mission on GitHub (user direction, 2026-12-12).

## Combined launch

A fresh combined launch, where no mission has yet changed anything in the target, starts with one research agent for each mission, which studies the target for that mission alone (user direction, 2026-12-12). Every combined launch follows the same procedure, in which each researcher starts from its mission's current state in the target (user direction, 2026-12-12). In a fresh launch, that state is empty (user direction, 2026-12-12). This draft proposes that a researcher whose mission has already changed the target read what its mission recorded about that work and check the record against the target as it is now. The researcher reports the applied setup as one path, which keeps what is applied, and reports its other viable paths with what each would cost to rework (user direction, 2026-12-12). When a researcher finds several viable paths, it reports them to the controlling agent (user direction, 2026-12-12). This matters because a path that ranks second for one mission alone can work best for the combination.

The session's controlling agent collects the research and judges where the missions' paths conflict and where they combine well, such as when one shared component serves two missions (user direction, 2026-12-12). No fixed rule makes this judgment, because no rule could cover every case (user direction, 2026-12-12). After the initial research, the controlling agent could pair two researchers to work out a plan together, along the lines of a pair review (user idea, 2026-12-12). Whether to use pairing remains open. This draft proposes pairing researchers when their paths conflict or combine well. It also proposes that the researchers take turns, and that on each turn a researcher accepts the current plan word for word or posts a complete new plan and explains each difference. The controlling agent chooses the way forward (user direction, 2026-12-12). It decides the order in which the missions apply their changes, and that order determines which mission installs a shared component (user direction, 2026-12-12).

Reworking what a mission has already applied is riskier than changing a plan, because it can break a setup that works today. So the controlling agent leans toward keeping what is applied, and it plans rework only when the gain is clear and the user approves it (user direction, 2026-12-12). In an unattended session, the controlling agent never reworks the applied setup and fits the other missions around it where it can (user direction, 2026-12-12). If a change would still conflict with the applied setup in that session, the controlling agent skips the change and records a note (user direction, 2026-12-12). A versioned backup, such as Git, lessens the risk of rework (user direction, 2026-12-12). The controlling agent counts a change as reversible only when a versioned backup covers that change (user direction, 2026-12-12). When initializing Git would make the work safer or easier, the controlling agent can suggest that the user initialize Git (user idea, 2026-12-12). The user raised the idea that the controlling agent makes this suggestion only when it finds Git on the PATH, so that users who are less technically inclined are not confused (user idea, 2026-12-12).

The researchers run as the same kind of agent as the controlling agent (user direction, 2026-12-12). Their different missions still give them different views of the target. But agents of one model can share a blind spot, so a pair can agree too easily. The controlling agent can share that blind spot when it checks an agreed plan.

## Open questions

### Packaging and updates

- How do the `MISSION` section and `PROJECT.json` hold several missions?
- Which missions run when the user chooses Execute from the menu or passes a task on the command line, and can the user choose a different set?
- Which file name does a combined package run under, since the engine requires the mission's declared or default file name for normal launches?
- What does "tooling" cover (tests, instruction files and any future helpers), and how does a name clash between two missions' files resolve?
- How do the mission hash, arming and test records work per mission?
- How should the engine handle an incoming package that carries a mission with a `mission_id` that this package already carries, such as a newer release of that mission?
- How should the engine handle an incoming package that carries several missions?
- Should the engine keep or delete the incoming `.cmd` after absorbing its mission and tooling?
- Where does the engine upgrade come from, and what evidence does the engine require to accept an engine upgrade or a per-mission upgrade?
- Which engine does a combined package run when its missions' releases pin different engines?
- How does the update check find each mission's release repository, and how does it handle a mission that has none, such as one built locally, or a mission whose `PROJECT.json` declares no `mission_version`?
- How does a per-mission upgrade keep the other missions' files, tests and arm state?
- How does a per-mission upgrade handle the user's edits to the mission that it upgrades? Today, the engine can update a DLSS5-Bot package's engine while keeping the user's edits to its mission.
- Can a combined package be split again?

### Combined launch

- What does a researcher do when its mission's record of earlier work is missing or does not match the target, for example after an older package or a manual change?
- When a mission's own package changed the target before the missions were combined, can the combined package read that mission's existing stores?
- Who owns versioning in a combined session (the engine, the controlling agent or each mission), how do researchers report the changes that a backup does not cover, and what does versioning mean for a target that is not a folder?
- How does the suggestion to initialize Git handle a target folder whose files are too large or too many for Git to track well? If a combined launch keeps the Git preflight that the `dlss5` mission uses today, how does it handle a package folder that already lies in a repository or that the user turns into one? The current preflight checks the package folder, even when the repository root is above it. A single untracked file in the package folder can make Execute refuse the launch. With Git metadata in or above the package folder, a trusted `dlss5` copy can start only a diagnosis-only session if the engine finds no Git command on PATH or if `git rev-parse --show-toplevel` exits with an error or prints no repository root. If Git identifies the repository root but the later status or tracking query fails, Execute refuses to start an agent.
- May the research agents change anything during research, and which agent applies the agreed plan to the target?
- What does each reported path name, for example the mission's hard requirements, its preferences, the changes it would make to the target and whether the researcher would choose it for its mission alone?
- Does the engine assign the controlling role to the agent it launches for a session today, or does it launch a separate agent?
- Who writes the controlling agent's instructions, since each mission's `MISSION.md` template builds a prompt for an agent that serves that mission alone?
- Does the user see and approve the chosen plan before any mission changes the target? Which `approval_mode` and `rerun` apply when the combined missions declare different values in their `PROJECT.json`?
- When missions carry different settings in their `SEED.json` files, how does the engine choose which settings to use for a combined launch?
- What does a combined launch do when the package folder meets only some of the missions' `target` assertions in `PROJECT.json`?
- When may a researcher accept a plan, for example only while its mission's hard requirements still hold, and how does the controlling agent check an agreed plan against each mission's requirements?
- How many turns does a pair get, and what happens when the turns run out, both with a user present and in an unattended session?
- How are conflicts among more than two missions settled? This stays open for now (user direction, 2026-12-12). There are two options so far (user ideas, 2026-12-12). In the first, the controlling agent picks two researchers to pair first, and once they agree, one of them speaks for their combined plan in a pair with the next researcher. With four missions, the researchers could start as two pairs, and the two pairs' plans then merge. In the second, all the researchers work it out together in one group conversation.
- Can both AI hosts run the research agents and resume them for the pair's turns?
- Who owns a shared component after the first mission installs it, or after a later mission starts to build on a component that another mission installed, who may update it, and what happens to it when a mission is removed from the package or undoes its changes?
- When the controlling agent skips a change in an unattended session, how does it find and handle the planned changes that depend on the skipped change?
- What happens to the missions that come later in the order when a mission fails partway through its changes, for example while it installs a shared component that a later mission builds on?
- How do each mission's stores and post-run checks work when several missions change one target in one session?
- How does a combined session handle transaction markers? The engine keys location records by package folder. Each location record has one field for a transaction marker.

Captured 2026-12-12.
