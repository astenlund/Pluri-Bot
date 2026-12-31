# Bugs

Known bugs awaiting attention. Short entries live here; bugs that need more than a few lines of description graduate to a dedicated file under `.nightshift/bugs/<slug>.md`; keep the entry here consistent with that file.

This file is **one of four repo-local indexes** agents consult on demand when relevant (alongside `QUICK_WINS.md`, `FEATURES.md`, `PATTERNS.md`). When a bug is fixed or retired, append its entry to [`BUGS_HISTORY.md`](BUGS_HISTORY.md); do not keep a `## Fixed` section inline.

Readiness and graduation are not approval. Agree meaningful commitments through an investigated understanding readback or concise spec; preserve valid agreement through compatible corrections and compaction.

Backlog prose is one paragraph or one bullet per physical line, never hard-wrapped at a column: a search hit then shows the whole entry, the parsers anchor on whole lines, and an edit shows as one changed line instead of a reflowed block. `/nightshift:ready` reports a hard-wrapped file as a notice so it can receive a scoped repair before handover, such as the targeted unwrap `/nightshift:init-backlog` describes, run on request against the files ready names; inspect the repair's diff and run `/nightshift:ready` again afterwards, since a join can change a hyphenated word or a path without a notice.

**Before adding an entry, look for a feature to fold it into.** If an active feature in `FEATURES.md` would remove or rewrite the lines the fix touches, so that the fix would not survive the feature in its current form, add the fix as one line under that feature record's `## Carried fixes` heading, beginning with the name of the slice whose work removes those lines when the feature is sliced, giving the observed failure, its location, what the replacement must do and a link to the evidence, and create no entry here. When the feature would remove only part of what the fix changes, and that part fails and can be verified on its own, carry that part the same way and add an entry here for the rest that names the part carried and links the feature's `## Carried fixes` heading, while the carried line links its evidence rather than that entry, so either can ship first; a fix whose parts cannot be separated stays whole. A feature that merely touches the same module does not qualify, and neither does an Exploring draft, which has not settled what it replaces. A repeat adds a date to that line, never a paragraph. A tenuous match, or a feature invented so there is somewhere to fold into, means an entry here as before. A defect that blocks runs now gets the smallest stopgap, noted on its carried line, without an entry of its own. `FEATURES.md` describes how carried fixes ship and what happens to them when a feature is retired.

## Requires lines

**Every open bug entry carries a `**Requires:**` line** declaring what must be in place before the fix can land. Dependencies are declared here, never in the breakout file. Comma-separated on one physical line, same shape as `FEATURES.md` (the parser joins a wrapped line, but the line discipline above forbids wrapping):

- A markdown link to a feature, quick win, or bug. The reference is a current blocker; under the walk-and-remove convention below, a satisfied dependency is edited out of the line at the moment it ships or is fixed.
- The literal word `none.` if the fix is unblocked. An empty label is a structural error; `none.` is the only empty form.

Bare text in `**Requires:**` is a structural error. An external primitive (driver release, vendor support, user decision) goes on a separate, optional `**External:**` line directly below it, same grammar; `none.`, an empty label, or a link in it is a structural error. Every structural error names its remedy.

A missing `Requires:` line is a structural error. `/nightshift:ready` parses these lines. History entries carry neither line.

**After adding a new entry (or a bug breakout file), run `/nightshift:ready`** from the repo root to confirm the new entry parses and its `**Requires:**` line resolves against the real grammar in `skills/ready/ready.js`. A malformed line (wrapped without the parser's join rule, a misplaced `none.`, a broken or ambiguous link target, or a missing line entirely) otherwise sits in the backlog until the next readiness pass surfaces it.

**When a bug is fixed or retired**, move its entry to [`BUGS_HISTORY.md`](BUGS_HISTORY.md) with a brief note on the fix and the commit it landed in, or the reason for retirement, never recording a retired bug as fixed; drop its `Requires:` and `External:` lines in the move. If the bug had its own file, keep the file in place as a historical record of the diagnosis.

**Then walk every other `**Requires:**` line in `FEATURES.md` and `BUGS.md`** and remove references to the just-fixed bug: if it was the only item on the line, set the line to `**Requires:** none.`. Mirror of the `FEATURES.md` walk-and-remove convention; `/nightshift:ready` never has to consult `BUGS_HISTORY.md` to resolve dependencies. A retired bug satisfies nothing: re-decide each reference to it as `FEATURES.md` describes for a retired feature. Run `/nightshift:ready` after the move to confirm the walk left no stale reference.

## Open

### An update can block another launch while the new engine checks the package

Before an update is installed, `Invoke-PluriBotReleaseCheck` runs the new engine once to check the finished package. `Invoke-PluriBotStartupReconciliation` and `Invoke-PluriBotMissionUpdatePass` make that check while they hold the bootstrap lock, which covers the whole computer. Another package that starts at that moment can give up waiting for the lock, and the user must start it again. Nothing is lost. A repair makes the check outside the lock, and then confirms under the lock that the package, the download and the records are still those that it checked. The repair changes the engine, so it needs a new engine version once engine v6 is released. Two reviewers found this while engine v6 was built, and the user decided on 2027-01-01 to track it.

**Requires:** none.

### A newer download ends the offer of a release's mission

A copy of a mission other than `dlss5` with an edited mission gets only the engine of a release, and then offers the release's mission to take or merge. The offer names one exact release, whose mission the engine reads from the download of that mission, and the computer keeps only one such download. If a session downloads a newer release before the user answers, Take and Merge fail, and the user must dismiss the offer. The edit is safe, and the copy's next update makes a new offer. A repair must decide whether the computer keeps the older download or the offer moves to the newer release. The repair changes the engine, so it needs a new engine version once engine v6 is released. A reviewer found this while engine v6 was built, and the user decided on 2027-01-01 to track it.

**Requires:** none.

### A package that is replaced during a restart can take over a task

The engine starts a package again after an update to another engine and after it repairs the line endings of the package, and it hands the task of the launch to the new process. If another program replaces the file just before the new process opens it, the task can run under other mission instructions. Two cases remain. After an update, `Read-PluriBotReexecutionGuard` compares only the engine and the mission ID, so it accepts a package with the same mission ID and another mission text. After a repair, a package on engine v5 does not know the value that names the repaired package, so it takes the task without that check. In both cases, the other package must already be armed, and the computer must trust its engine. Engine v5 has both gaps too. A repair lets the update hand over the key of its package, as the line ending repair does, and hands the task over in a form that engine v5 refuses. The repair changes the engine, so it needs a new engine version once engine v6 is released. Two reviewers found this on 2027-01-01 while engine v6 was built.

**Requires:** none.

### A session does not say that it could not download a release that it found

For a mission other than `dlss5`, a session tells the user why a check for a release ended without an update, but it says nothing when GitHub gave no answer while the session looked for the release or downloaded it. A vendor check without an answer is told. `Invoke-PluriBotBackgroundFetch` decides this by the category of the failure. So it also says nothing when GitHub named a newer release and then failed to deliver one of its files. The copy stays as it is, `last-failure.json` holds the reason, and the next session checks again. A repair decides by whether the check found a release. The repair changes the engine, so it needs a new engine version once engine v6 is released. A reviewer found this on 2027-01-01 while engine v6 was built.

**Requires:** none.

## History

Fixed bugs are archived in [`BUGS_HISTORY.md`](BUGS_HISTORY.md), loaded on demand so the active list above stays scannable. When a bug is fixed or retired, append its entry there rather than to this file, AND walk every other `**Requires:**` line in `FEATURES.md` / `BUGS.md`: remove a fixed bug's now-satisfied reference (if it was the only one, set the line to `**Requires:** none.`) and re-decide each reference to a retired one as `## Requires lines` describes. The active `Requires:` lines describe what is *currently* blocking, so `/nightshift:ready` never has to consult the history file; the dependency graph settles as bugs are fixed.
