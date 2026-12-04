# Bugs

Known bugs awaiting attention. Short entries live here; bugs that need more than a few lines of description graduate to a dedicated file under `.nightshift/bugs/<slug>.md`.

This file is **one of four repo-local indexes** agents consult on demand when relevant (alongside `QUICK_WINS.md`, `FEATURES.md`, `PATTERNS.md`). When a bug is fixed, append its entry to [`BUGS_HISTORY.md`](BUGS_HISTORY.md); do not keep a `## Fixed` section inline.

Readiness and graduation are not approval. Agree meaningful commitments through an investigated understanding readback or concise spec; preserve valid agreement through compatible corrections and compaction.

Backlog prose is one paragraph or one bullet per physical line, never hard-wrapped at a column: a search hit then shows the whole entry, the parsers anchor on whole lines, and an edit shows as one changed line instead of a reflowed block. `/nightshift:ready` reports a hard-wrapped file as a notice so it can receive a scoped repair before handover.

**Before adding an entry, look for a feature to fold it into.** If an active feature in `FEATURES.md` would remove or rewrite the lines the fix touches, so that the fix would not survive the feature in its current form, add the fix as one line under that feature record's `## Carried fixes` heading, beginning with the name of the slice whose work removes those lines when the feature is sliced, giving the observed failure, its location, what the replacement must do and a link to the evidence, and create no entry here. When the feature would remove only part of what the fix changes, and that part fails and can be verified on its own, carry that part the same way and add an entry here for the rest that names the part carried and links the feature's `## Carried fixes` heading, while the carried line links its evidence rather than that entry, so either can ship first; a fix whose parts cannot be separated stays whole. A feature that merely touches the same module does not qualify, and neither does an Exploring draft, which has not settled what it replaces. A repeat adds a date to that line, never a paragraph. A tenuous match, or a feature invented so there is somewhere to fold into, means an entry here as before. A defect that blocks runs now gets the smallest stopgap, noted on its carried line, without an entry of its own. `FEATURES.md` describes how carried fixes ship and what happens to them when a feature is retired.

## Requires lines

**Every open bug entry carries a `**Requires:**` line** declaring what must be in place before the fix can land. Comma-separated on one physical line, same shape as `FEATURES.md` (the parser joins a wrapped line, but the line discipline above forbids wrapping):

- A markdown link to a feature, quick win, or bug. The reference is a current blocker; under the walk-and-remove convention below, a satisfied dependency is edited out of the line at the moment it ships or is fixed.
- The literal word `none.` if the fix is unblocked. An empty label is a structural error; `none.` is the only empty form.

Bare text in `**Requires:**` is a structural error. An external primitive (driver release, vendor support, user decision) goes on a separate, optional `**External:**` line directly below it, same grammar; `none.`, an empty label, or a link in it is a structural error. Every structural error names its remedy.

A missing `Requires:` line is a structural error. `/nightshift:ready` parses these lines. History entries carry neither line.

**After adding a new entry (or a bug breakout file), run `/nightshift:ready`** from the repo root to confirm the new entry parses and its `**Requires:**` line resolves against the real grammar in `skills/ready/ready.js`. A malformed line (wrapped without the parser's join rule, a misplaced `none.`, a broken or ambiguous link target, or a missing line entirely) otherwise sits in the backlog until the next readiness pass surfaces it.

**When a bug is fixed**, move its entry to [`BUGS_HISTORY.md`](BUGS_HISTORY.md) with a brief note on the fix and the commit it landed in; drop its `Requires:` and `External:` lines in the move. If the bug had its own file, keep the file in place as a historical record of the diagnosis.

**Then walk every other `**Requires:**` line in `FEATURES.md` and `BUGS.md`** and remove references to the just-fixed bug: if it was the only item on the line, set the line to `**Requires:** none.`. Mirror of the `FEATURES.md` walk-and-remove convention; `/nightshift:ready` never has to consult `BUGS_HISTORY.md` to resolve dependencies.

## Open

### A tracked `.bkp` beside an untracked updater is overwritten

`Get-PluriBotUpdaterGitGate` (`engine/payload.ps1`) asks Git whether it tracks the `.bkp` only when it tracks the updater, and otherwise reports `Backup = $true` for an untracked updater, so adoption (`Invoke-PluriBotBootstrapAdoption`), and an update through the copy update plan, replace a `.bkp` that Git tracks beside an untracked updater; the dirty tracked `.bkp` can then block the next game session's Git preflight. The gate predates the v1-1 work, which carried it unchanged into the rewritten adoption. Found by the code review of the Local engine changes phase of step 2 (2026-11-26) and deferred by the user's decision; the fix checks the `.bkp`'s tracking for an untracked updater too and gives each writer a defined outcome when it is tracked.

**Requires:** none.

### A copy without a verified own release is marked edited by a release carrying its own mission

The design's update ordering rule says such a copy's mission counts as edited when its hash differs from the release's, but `Test-PluriBotLocalMissionPublished` (`engine/payload.ps1`), which `Test-PluriBotEngineOnlyUpdate`, `New-PluriBotUpdatedCopyBytes` and `Get-PluriBotCopyUpdatePlan` share, counts the mission as published only when this machine's release record for the copy's pair holds the copy's published hash (not the copy's `own_release` state field), or, for a local engine, when the copy's mission hash equals the published mission hash that its adoption recorded in the copy's `release_mission_hash` state field, so a stock package first opened offline, local engine or not, takes a release with the same mission engine-only, keeps that mission, writes `mission_edited: true` and offers nothing. Found by the documentation review of the Local engine changes phase of step 2 (2026-11-26) and deferred by the user's decision; the fix counts a mission equal to the incoming release's as unedited on every path that shares the test.

**Requires:** none.

### An unverified shared copy can block staging of a release with the same pair

The worker fetches and verifies a release on the game copy's engine. The game copy has no verified own release. The `own-release` branch requires readable STATE with no mission edit or `own_release` entry. It also requires the game copy's published-form hash to match the fetched release's. If the staging decision skips that branch and reaches its pair comparison, an unverified shared copy at that pair makes `Get-PluriBotStageDecision` (`engine/payload.ps1`) return `no-update`. The worker therefore records no trust, and startup cannot apply the release from the shared copy. Startup also omits the canonical recovery message for an untrusted shared copy on the game copy's engine. The staging decision predates the Local engine changes phase, whose code review found it (2026-11-26); deferred by the user's decision. The fix records trust for the verified release in that case, or reports the blocked slot with its remedy.

**Requires:** none.

### A launch fails when its copy's engine is replaced as it starts

The launcher (`engine/payload.ps1`) records the running engine from the payload the wrapper extracted, then reads the game copy again for its identity, so a trusted write between the two that changes the copy's engine version or engine hash, such as an approved adoption of a changed local engine or another launch's update to a release on another engine, makes that launch exit with `Executing payload and source versions disagree.` (exit 4) before startup reaches its check for a copy changed meanwhile. Nothing is written, and the next launch runs the new copy. The window predates the v1-1 work; the code review of the Local engine changes phase of step 2 found it (2026-11-27), and the user chose to track it. The fix lets that check see a trusted replacement, or names the remedy, a fresh launch, in the message.

**Requires:** none.

### A readback retry of an engine release refuses after a failed download

`tools/Publish-EngineRelease.ps1` refuses as soon as the release's `readback` folder exists, before it checks whether the release is already published, and it creates that folder before it downloads the assets. After a transient download failure, or an interruption after the download, a retry therefore stops with "move it aside to read back again", although the Publish step of the release procedure in `AGENTS.md` says that a retry reads back a release that an earlier attempt published. The script also records a failed download as `readback: fail`, the same value that a hash mismatch writes. The author recovers by moving the folder aside. The fix downloads into a scratch folder and moves only verified files into `readback`, as DLSS5-Bot's `tools/Publish-Release.ps1` does, and records a failed download apart from a hash mismatch. Found by the code and documentation reviews of the Tooling and workflows phase of step 2; tracked by the adjudication of 2026-12-03.

**Requires:** none.

### A rerun of the engine release workflow can create a second draft, or stop at a draft whose upload failed

`tools/New-EngineDraft.ps1` treats any failure of its `gh release view` lookup as a sign that no release exists, and `gh release create --draft` keeps a draft whose asset upload failed, so a rerun of the release workflow after a transient failure can create a second draft or stop at an incomplete one. DLSS5-Bot's `tools/New-DraftRelease.ps1` has the same shape, and DLSS5-Bot's bug entry "A rerun of the release workflow can create a second draft, or stop at a draft whose upload failed" in [its backlog](https://github.com/astenlund/DLSS5-Bot/blob/main/.nightshift/BUGS.md#a-rerun-of-the-release-workflow-can-create-a-second-draft-or-stop-at-a-draft-whose-upload-failed) describes the defect and a fix that covers both scripts. This entry makes the defect visible from Pluri-Bot's backlog, so an engine release does not meet it unannounced. Found by the documentation review of the publication gate's adjudication rounds (2026-12-03); tracked by the review of deferred findings on 2026-12-04.

**Requires:** none.

## History

Fixed bugs are archived in [`BUGS_HISTORY.md`](BUGS_HISTORY.md), loaded on demand so the active list above stays scannable. When a bug is fixed, append its entry there rather than to this file, AND walk every other `**Requires:**` line in `FEATURES.md` / `BUGS.md`: remove the now-satisfied reference (if it was the only one, set the line to `**Requires:** none.`). The active `Requires:` lines describe what is *currently* blocking, so `/nightshift:ready` never has to consult the history file; the dependency graph settles as bugs are fixed.
