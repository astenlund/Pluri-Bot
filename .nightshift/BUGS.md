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

### An unverified shared copy can block staging of a release with the same pair

The worker fetches and verifies a release on the game copy's engine. The game copy has no verified own release. The `own-release` branch requires readable STATE with no mission edit or `own_release` entry. It also requires the game copy's published-form hash to match the fetched release's. If the staging decision skips that branch and reaches its pair comparison, an unverified shared copy at that pair makes `Get-PluriBotStageDecision` (`engine/payload.ps1`) return `no-update`. The worker therefore records no trust, and startup cannot apply the release from the shared copy. Startup also omits the canonical recovery message for an untrusted shared copy on the game copy's engine. The staging decision predates the Local engine changes phase, whose code review found it (2026-11-26); deferred by the user's decision. The fix records trust for the verified release in that case, or reports the blocked slot with its remedy.

**Requires:** none.

### A launch fails when its copy's engine is replaced as it starts

The launcher (`engine/payload.ps1`) records the running engine from the payload the wrapper extracted, then reads the game copy again for its identity, so a trusted write between the two that changes the copy's engine version or engine hash, such as an approved adoption of a changed local engine or another launch's update to a release on another engine, makes that launch exit with `Executing payload and source versions disagree.` (exit 4) before startup reaches its check for a copy changed meanwhile. Nothing is written, and the next launch runs the new copy. The window predates the v1-1 work; the code review of the Local engine changes phase of step 2 found it (2026-11-27), and the user chose to track it. The fix lets that check see a trusted replacement, or names the remedy, a fresh launch, in the message.

**Requires:** none.

### A failed readback download erases an earlier failing readback

`tools/Publish-EngineRelease.ps1` keeps an earlier passing readback when a retry's download fails, but not an earlier failing one: when an attempt's readback finds a published file that differs from the record, `publication.json` records `readback: fail` with the actual hashes, and when a retry's download then fails, the `finally` block overwrites that record with `readback: unanswered` and null hashes. The release stays published either way, and the first attempt's output said that the readback failed, but the stored evidence that the published release is bad is gone, and the retry asks only for another try once GitHub answers. Found by the code review of the engine v2 release candidate (2026-12-10) and deferred by the user's decision; the fix keeps an earlier `fail` record, with its hashes, when a later download fails, as the tool already does for an earlier `pass`.

**Requires:** none.

### The changes box reports a changed mission to an edited copy that already had it

When an update finds an edited copy whose mission is byte-identical to the release's mission, the copy takes the release whole, but `New-PluriBotUpdatedCopyBytes` (`engine/payload.ps1`) records the mission that the edit replaced as the update's `FromMissionHash`. `Write-PluriBotChangesBox` compares that hash with the new mission and, when they differ, tells the user `THE MISSION CHANGED. Review it before arming.`, although the mission is the one the copy already ran. Nothing wrong is written, and arming still works; the message only asks for a review the user does not need. Engine v2 routes an edited DLSS copy into this case for the first time. Found by the code review of the engine v2 release candidate (2026-12-10) and deferred by the user's decision; the fix reports the mission as unchanged when the copy's own mission equals the release's.

**Requires:** none.

## History

Fixed bugs are archived in [`BUGS_HISTORY.md`](BUGS_HISTORY.md), loaded on demand so the active list above stays scannable. When a bug is fixed, append its entry there rather than to this file, AND walk every other `**Requires:**` line in `FEATURES.md` / `BUGS.md`: remove the now-satisfied reference (if it was the only one, set the line to `**Requires:** none.`). The active `Requires:` lines describe what is *currently* blocking, so `/nightshift:ready` never has to consult the history file; the dependency graph settles as bugs are fixed.
