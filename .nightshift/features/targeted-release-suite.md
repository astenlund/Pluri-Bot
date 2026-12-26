---
status: exploring
---

# Targeted release suite

Before an engine release, Pluri-Bot could run a selected part of its release suite instead of every case. DLSS5-Bot suggested this in the inbox report `2026-12-24-targeted-suite-for-engine-releases.md`, because its own release checks worked this way at the time. On 2026-12-24, the user chose to track the suggestion as a draft and to leave the release procedure unchanged, so every engine release still runs the full suite. On 2026-12-25, the user agreed that DLSS5-Bot drops its targeted run and runs every case in every release. So this draft describes an approach that no project uses now. On 2026-12-25, the user chose to keep the draft as a record of that approach.

## How the targeted run worked in DLSS5-Bot

DLSS5-Bot built its targeted run when its release suite took over an hour. The targeted run covered these cases:

- the cases that the release added or changed;
- the cases and test files that the author selected, each with a reason that the reviewer assessed;
- the cases in test files that had changed since the baseline release, and the cases that read the state of the machine;
- a rotating sample of a tenth of all cases, taken from the unselected cases that last ran longest ago.

The targeted run took every other result from the baseline release, which was the latest release that had passed both its readback and its live check. It ran every case instead when the code that the cases share had changed, when the earlier results were not usable, or when the author asked for a full run.

DLSS5-Bot dropped the targeted run after its engine cases had moved to Pluri-Bot. Its suite became much shorter, so the time saved no longer justified the machinery and the risk. Only one release, v3-1, was made while DLSS5-Bot used the targeted run. Every case ran for that release, because code that the cases share had changed, so the targeted run never saved time in a real release.

## Why it could still help here

- Pluri-Bot now holds the engine cases that made DLSS5-Bot's suite long. By default, the full suite keeps about half of the logical processors busy for many minutes.
- The [release workflow](release-workflow.md) runs the full suite on a GitHub-hosted runner for every candidate. On 2026-12-25, the suite took 36 minutes there with four worker processes, one for each logical processor of the runner. A shorter run would shorten the time from the push of a candidate to its release.

## Objections

- An engine release changes the engine, and most of the cases exercise the engine. DLSS5-Bot's rules for reusing results compared test files and ignored the package, so they did not notice when a change to the engine made an earlier result invalid. Only the author's selection could pick a case because the engine had changed. The rotating sample picked cases by the age of their last run, so it could find a case that the author missed only by chance.
- A regression in a case that nothing selects stays hidden until a later release runs that case. The user has made no decision to accept this risk for Pluri-Bot.
- DLSS5-Bot does not run the engine cases itself. It relies on Pluri-Bot's release procedure, which requires every case to pass on an engine before publication. A targeted run would weaken what DLSS5-Bot relies on, so DLSS5-Bot would have to be told of the change.

## Open questions

- Whether the 36 minutes that the full suite takes on the hosted runner justify the risk.
- Whether the author can select reliably which cases an engine change affects, or whether a rule has to derive the selection from the engine code that changed.
- Which earlier release the results may come from, and how the suite records them so that a later release can reuse them.
