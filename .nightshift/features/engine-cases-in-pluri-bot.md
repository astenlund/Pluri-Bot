# Engine cases in Pluri-Bot

Move the release suite's engine cases, the ones that would still hold with a small fixture mission in place of the DLSS mission, from DLSS5-Bot into Pluri-Bot with the shared test harness, so Pluri-Bot owns the harness and the copy of its helpers in `tests/Test-PluriBotBase.ps1` ends.

## Context

The repository-home design's step 1 moved only the release-suite cases that read the hello-world base into Pluri-Bot, and named moving the other engine cases as later work tracked as its own backlog entry. This feature is that entry.

Pluri-Bot's part is in place. Pluri-Bot owns the shared harness, [`tests/PluriBotHarness.ps1`](../../tests/PluriBotHarness.ps1), and the engine cases, which [`tests/Test-PluriBotEngine.ps1`](../../tests/Test-PluriBotEngine.ps1) runs against a package that it assembles from the base's engine and the fixture mission in `tests/fixtures/keyed-mission/`. [`tests/Test-PluriBotBase.ps1`](../../tests/Test-PluriBotBase.ps1) uses the same harness and keeps only the helpers that serve its own cases. [`tests/Test-PluriBotSuite.ps1`](../../tests/Test-PluriBotSuite.ps1) runs both as the release suite.

DLSS5-Bot's part is also done, as the section "What DLSS5-Bot's part changed" describes, so the feature is closed.

## Decisions

The user agreed these decisions on 2026-12-22.

- A case is an engine case when it would still hold with a small fixture mission in place of the DLSS mission. Cases of the display checks, the game fingerprint and the keyed notes are engine cases, because that code is in the engine. The cases that stay in DLSS5-Bot are those about its prompt, its mission files, its release tools and updates from its previous release, plus a few full launches of the real package.
- DLSS5-Bot does not run the moved cases again. Its release relies on Pluri-Bot's run of the pinned engine. The user accepts that a fault which only the real mission triggers can be missed outside the full launches that stay in DLSS5-Bot.
- DLSS5-Bot vendors the harness file from a pinned Pluri-Bot commit, so a Pluri-Bot release publishes no extra file and nobody maintains a second copy by hand.
- Pluri-Bot's part comes first, and it changes no engine bytes. An engine defect that a moved case exposes is tracked as its own entry. DLSS5-Bot's part, which removes the moved cases there and vendors the harness, belongs to that project. The feature stays open until both parts are done.

## What Pluri-Bot's part changed beyond the move

- The case `package a hello-world base and a DLSS package sharing a pair launch in either order on a fresh store` never reached the comparison it exists for, because no release record for the shared pair ever existed. It now records a DLSS release of the shared pair as a worker does, then launches and runs the base beside that record, and asserts that the base keeps its engine and mission and leaves the record alone.
- The case about a newer DLSS release always built that release on the base's own engine. It is now named `package a hello-world launch beside a newer DLSS release leaves its engine, its mission and the shared AppData copy unchanged`. One round has a newer mission and the other a newer engine, and each asserts that the base keeps its engine version, engine hash and mission and that the shared copy stays unchanged.
- Some moved cases passed without reaching the check that they name, because they accepted any refusal of the expected type or built a fixture that the engine refused earlier. So `Assert-PluriBotThrows` now takes the expected reason as well as the exception type, and it fails when a case names no reason. `Assert-PluriBotProcessRefused` does the same for a launched package, because one exit code serves many refusals.

## What DLSS5-Bot's part changed

DLSS5-Bot reported its part as finished in the inbox report `2026-12-24-engine-cases-removed-from-dlss5-bot.md`.

- DLSS5-Bot removed the moved cases from its suite, and it vendors `tests/PluriBotHarness.ps1` from a pinned Pluri-Bot commit. The remaining cases of its release suite run on that harness.
- DLSS5-Bot kept the part of each mixed case that asserts something about the DLSS mission's own text and files, such as the stores that the mission declares. The engine half of these cases moved here, where a fixture mission stands in for that text.
