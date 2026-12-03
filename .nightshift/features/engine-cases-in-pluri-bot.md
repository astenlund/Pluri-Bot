# Engine cases in Pluri-Bot

Move the release suite's engine cases, the ones that test engine behavior on any mission rather than the DLSS mission's own prompt and stores, from DLSS5-Bot into Pluri-Bot with the shared test harness, so Pluri-Bot owns the harness and the copy of its helpers in `tests/Test-PluriBotBase.ps1` ends.

## Context

The repository-home design's step 1 moved only the release-suite cases that read the hello-world base into Pluri-Bot, and named moving the other engine cases as later work tracked as its own backlog entry; this is that entry. Until it ships, `tests/Test-PluriBotBase.ps1` holds copies of the DLSS5-Bot suite helpers its hello-world base cases and its build-tool case need, unchanged apart from their DLSS names made neutral and the hello-world base's file and display names, and from the launch fixture recording no release for its copy, and DLSS5-Bot's release suite still tests engine behavior through the DLSS package.

## Open questions

- Which cases count as engine cases: those that exercise the engine through a fixture mission, as against those that assert the DLSS mission's prompt, stores or post-run checks.
- How DLSS5-Bot then runs the moved cases against its package, or whether its release relies on Pluri-Bot's run of the pinned engine.
- How the harness is shared without a second copy: vendored into DLSS5-Bot beside the engine, or published with each Pluri-Bot release.

## Carried fixes

- The shared-pair case never reaches the comparison it exists for: `package a hello-world base and a DLSS package sharing a pair launch in either order on a fresh store` in `tests/Test-PluriBotBase.ps1` runs only `--internal-status` launches and no worker, so no release record for the shared pair ever exists, and a wrong lookup of the base's identity against a DLSS release record of the same pair would pass. A real sequence reaches that comparison when a DLSS copy's worker records the release before the base launches, and the hello-world base of Pluri-Bot v1 and DLSS5-Bot v1-1 share the pair 1-1. The moved case records a DLSS release of the shared pair as a worker does before the base launches, and asserts the base's outcome. Evidence: the case in [`tests/Test-PluriBotBase.ps1`](../../tests/Test-PluriBotBase.ps1), found by the code review of the Suite phase of step 2 and carried here by the adjudication of 2026-12-03.
- The newer-release case never uses a newer engine: `package a hello-world launch beside a newer DLSS release leaves its mission and the shared AppData copy unchanged` in `tests/Test-PluriBotBase.ps1` builds its newer DLSS release through `New-PluriBotDlssPackageBytes`, which always uses the base's own engine, with only the mission version raised. A regression that let a plain copy take an engine-only update from a DLSS slot with a newer engine would therefore pass, although the case establishes its acceptance commitment as written. The moved case also places a DLSS release with a newer engine beside the base and asserts that the base keeps its engine version, its engine hash and its mission, and that the shared copy stays unchanged. The engine assertions are the ones that catch an engine-only update, which keeps the mission and leaves the shared copy alone. Evidence: the case in [`tests/Test-PluriBotBase.ps1`](../../tests/Test-PluriBotBase.ps1), found by the code review of the Suite phase of step 2 and carried here by the adjudication of 2026-12-03.
