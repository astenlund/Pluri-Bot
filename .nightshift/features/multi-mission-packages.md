# Multi-mission packages

Let one `.cmd` package carry several missions (user idea, 2026-12-12). Pluri-Bot is multi-purpose, so this design speaks of a mission's target rather than a game, although the first missions it combines serve games (user direction, 2026-12-12). Connected to the [Composable AI bootstrap builder](composable-bootstrap-builder.md), whose absorb today takes loose mission files into the one mission a package carries, and to the [HDR mission](hdr-mission.md) and [Reflex 2 mission](reflex2-mission.md) drafts, whose packages could be combined with DLSS5-Bot this way.

The feature has four slices. The user settled the decisions in the next three sections on 2026-12-26 and 2026-12-27, when the draft graduated, except where an entry names another date. The section "Combined launch" keeps its open questions until that slice is designed.

1. **Several missions, one at a time.** A package holds several missions, and the user chooses one mission for each launch.
2. **Updates for published bundles.** A published package with several missions updates itself from its own releases. So does a published package that holds one mission other than `dlss5`.
3. **Updates for each mission.** Each mission in a package upgrades on its own.
4. **Combined launch.** Several missions run in one session, which starts with research agents.

## Several missions, one at a time

- When a package absorbs another `.cmd` package, it takes in the incoming mission with all its files: the prompt template, the project config, the instruction files, the tests and the seed. The files of each mission stay separate, so two missions can hold files with the same name.
- The package keeps the absorbed `.cmd` file on disk. This differs from the absorb of loose mission files, which deletes the originals.
- When the incoming package holds several missions, the engine absorbs them one at a time.
- When the package already holds a mission with the incoming `mission_id`, the engine shows both versions and offers to keep, take or merge, as the what's-changed box does for an edited mission. Nothing changes until the user chooses.
- Each mission has its own mission hash, arm state, test records and seed. A change to one mission leaves the others armed and tested. An absorbed mission arrives disarmed.
- The package declares a file name of its own, separate from its missions. The name starts as the name of the package that did the absorbing, and a project such as [Render-Bot](render-bot.md) can set its own. The engine still refuses to run the package under any other name.
- The user chooses the mission for each launch in the menu. A command-line task can name its mission. When it does not, the package asks, and it refuses when nobody can answer. A package with one mission works as it does today.
- The menu can remove one mission from the package, and it can export one mission as a package of its own. Both leave the other missions unchanged.
- When the incoming package has a newer engine version, the engine offers to upgrade itself from that package, whatever the origin of the incoming engine, after a warning. The user chose this over accepting only published engines. The warning says whether the incoming engine matches a published Pluri-Bot release, because an altered engine could take over the package.
- A package with several missions does not update itself in this slice, and it says so. The user updates a mission by dropping its newer package onto the file. In particular, the whole-file update of DLSS5-Bot must never replace such a package, because it would delete the other missions.

## Updates for published bundles

- A published package with several missions, such as Render-Bot, updates itself from its own releases, not from those of its missions. The user raised this need on 2026-12-26.
- The package declares its own release repository, as it declares its own file name. Today the engine checks only DLSS5-Bot's releases.
- This also applies to a published package that holds one mission (user decision, 2026-12-28, on the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`). Today only a package with the mission ID `dlss5` can update itself, so a second mission in a repository of its own could not. The [shared release tools](shared-release-tools.md) will let such a mission build and test, but its release cannot pass the update checks before this work ships.
- A whole-file update applies only while the package is unmodified, which means that it holds exactly the missions and the engine that its publisher shipped. While the content differs, because the user has added, removed or edited a mission or has accepted an engine from another package, the package only reports that a newer release exists. The engine compares the content and does not remember earlier changes, so a package whose content matches the published one again also updates again (user decision, 2026-12-27).
- This slice must ship before Render-Bot's first release.

## Updates for each mission

- A combined package tracks the version of each mission it carries, and each mission can upgrade on its own when the update check finds a newer version of that mission on GitHub (user direction, 2026-12-12).
- Such an upgrade leaves the files, tests and arm state of the other missions unchanged, because each mission has its own.

## Combined launch

A fresh combined launch, where no mission has yet changed anything in the target, starts with one research agent for each mission, which studies the target for that mission alone (user direction, 2026-12-12). Every combined launch follows the same procedure, in which each researcher starts from its mission's current state in the target (user direction, 2026-12-12). In a fresh launch, that state is empty (user direction, 2026-12-12). This design proposes that a researcher whose mission has already changed the target read what its mission recorded about that work and check the record against the target as it is now. The researcher reports the applied setup as one path, which keeps what is applied, and reports its other viable paths with what each would cost to rework (user direction, 2026-12-12). When a researcher finds several viable paths, it reports them to the controlling agent (user direction, 2026-12-12). This matters because a path that ranks second for one mission alone can work best for the combination.

The session's controlling agent collects the research and judges where the missions' paths conflict and where they combine well, such as when one shared component serves two missions (user direction, 2026-12-12). No fixed rule makes this judgment, because no rule could cover every case (user direction, 2026-12-12). After the initial research, the controlling agent could pair two researchers to work out a plan together, along the lines of a pair review (user idea, 2026-12-12). Whether to use pairing remains open. This design proposes pairing researchers when their paths conflict or combine well. It also proposes that the researchers take turns, and that on each turn a researcher accepts the current plan word for word or posts a complete new plan and explains each difference. The controlling agent chooses the way forward (user direction, 2026-12-12). It decides the order in which the missions apply their changes, and that order determines which mission installs a shared component (user direction, 2026-12-12).

Reworking what a mission has already applied is riskier than changing a plan, because it can break a setup that works today. So the controlling agent leans toward keeping what is applied, and it plans rework only when the gain is clear and the user approves it (user direction, 2026-12-12). In an unattended session, the controlling agent never reworks the applied setup and fits the other missions around it where it can (user direction, 2026-12-12). If a change would still conflict with the applied setup in that session, the controlling agent skips the change and records a note (user direction, 2026-12-12). A versioned backup, such as Git, lessens the risk of rework (user direction, 2026-12-12). The controlling agent counts a change as reversible only when a versioned backup covers that change (user direction, 2026-12-12). When initializing Git would make the work safer or easier, the controlling agent can suggest that the user initialize Git (user idea, 2026-12-12). The user raised the idea that the controlling agent makes this suggestion only when it finds Git on the PATH, so that users who are less technically inclined are not confused (user idea, 2026-12-12).

The researchers run as the same kind of agent as the controlling agent (user direction, 2026-12-12). Their different missions still give them different views of the target. But agents of one model can share a blind spot, so a pair can agree too easily. The controlling agent can share that blind spot when it checks an agreed plan.

## Open questions

### Several missions, one at a time

These questions are for the design of the slice:

- How do the `MISSION` and `STATE` sections hold several missions, and where does the package declare its file name?
- How does the engine upgrade meet the trust rules that exist today? The engine refuses a package whose engine differs from the one that this machine has recorded for the same version, and it admits a local build only after the user has adopted it. Decide whether the user's confirmation can override either refusal.
- What does the engine do when the user declines the engine upgrade and the current engine cannot read the incoming mission?

### Updates for published bundles

- What evidence does the engine require before it trusts a release from a repository that the package itself declares?
- Should updates for a package with one mission ship before the slice "Several missions, one at a time"? They do not need a package that holds several missions, but the backlog makes every later slice of this feature wait for the first one.

### Updates for each mission

- How do upgrades of one mission work together with updates of a whole published bundle? May a mission in a published bundle upgrade on its own, also when the user has changed the bundle? Such an upgrade makes the content differ from the published bundle, so under the rule above the bundle would then only report its newer releases.
- What evidence does the engine require to accept an upgrade of one mission?
- What does the engine do when a newer mission needs a newer engine than the package has?
- How does the update check find each mission's release repository, and how does it handle a mission that has none, such as one built locally, or a mission whose `PROJECT.json` declares no `mission_version`?
- How does an upgrade handle the user's edits to the mission that it upgrades? Today, the engine can update a DLSS5-Bot package's engine while keeping the user's edits to its mission.

### Combined launch

- How does the user start a combined launch from the menu or with a command-line task, does it run every mission in the package, and can the user choose only some of them?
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

Captured 2026-12-12. Graduated 2026-12-27 with the slices and decisions above.
