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

### A failed readback download erases an earlier failing readback

`tools/Publish-EngineRelease.ps1` keeps an earlier passing readback when a retry's download fails, but not an earlier failing one: when an attempt's readback finds a published file that differs from the record, `publication.json` records `readback: fail` with the actual hashes, and when a retry's download then fails, the `finally` block overwrites that record with `readback: unanswered` and null hashes. The release stays published either way, and the first attempt's output said that the readback failed, but the stored evidence that the published release is bad is gone, and the retry asks only for another try once GitHub answers. Found by the code review of the engine v2 release candidate (2026-12-10) and deferred by the user's decision; the fix keeps an earlier `fail` record, with its hashes, when a later download fails, as the tool already does for an earlier `pass`.

**Requires:** none.

### Git checks compare the copy's path in exact letter case

The engine accepts a copy under its declared file name in any letter case, but several places in `engine/payload.ps1` compare the launch spelling of the copy's path, or of a file that the engine names after the copy, with Git's index or Git's output in exact letter case. When Git indexes the copy under another spelling than the launch path, such as `dlss5-bot.cmd` beside a launch of `DLSS5-Bot.cmd`, the query in `Get-PluriBotUpdaterGitGate` of whether Git tracks the copy and the gate's Git status query of the copy read the tracked copy as untracked, so the updater can replace or back up a tracked copy without the guards that apply to one. The Git preflight in `Get-PluriBotBaselineGitProtection` reads that copy as untracked too, but there the miss blocks too much rather than too little: `Get-PluriBotGitProtection` then does not apply its exception for a trusted, modified, tracked copy, and refuses the launch. The `.engine.bkp` check through `Test-PluriBotGitTracksPath` has its own trigger: it misses a tracked engine backup when Git indexes the backup under another spelling than the launch spelling plus `.engine.bkp`, whatever the copy's spelling, so a Take over a local engine can overwrite that backup.

Beyond these queries, the preflight compares Git's output with launch spellings in exact letter case in further places. The exception for a modified copy in `Get-PluriBotGitProtection`, and the game-notes exception in `Get-PluriBotSessionChanges`, compare a status entry with `' M '` plus the launch spelling, although Git names a tracked entry by its indexed spelling. `Get-PluriBotBaselineGitProtection` keeps the untracked paths that the engine owns in an ordinal set, and its status query uses the game directory's launch spelling as an exact-case pathspec. Nobody has checked which of these places a real launch reaches.

The skeptics of the engine v3 review (2026-12-11) found these places while they checked the same defect in the gate's `.bkp` query, which v3 fixed with `Invoke-PluriBotGitTrackedPathQuery -IgnoreCase`; the user decided in triage to track the rest here. Nobody has measured how often a real launch meets this, and nobody has checked whether `%~f0` in `engine/wrapper.cmd` keeps the letter case of a name typed in a terminal, which bears on how often a launch reaches it. The fix first checks that. It then makes every comparison of a launch spelling with Git's index or output ignore letter case, or use the spelling that Git reports, so the queries are not the only places that change. Each place gets a suite case that asserts the end behavior: for the preflight, that it lets the trusted, modified, tracked copy through, and for the `.engine.bkp` check, a backup that Git indexes under another spelling.

**Requires:** none.

## History

Fixed bugs are archived in [`BUGS_HISTORY.md`](BUGS_HISTORY.md), loaded on demand so the active list above stays scannable. When a bug is fixed or retired, append its entry there rather than to this file, AND walk every other `**Requires:**` line in `FEATURES.md` / `BUGS.md`: remove a fixed bug's now-satisfied reference (if it was the only one, set the line to `**Requires:** none.`) and re-decide each reference to a retired one as `## Requires lines` describes. The active `Requires:` lines describe what is *currently* blocking, so `/nightshift:ready` never has to consult the history file; the dependency graph settles as bugs are fixed.
