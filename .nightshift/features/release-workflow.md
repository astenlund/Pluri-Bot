# Release workflow

Automate the engine release procedure in a GitHub Actions workflow, so that a release no longer depends on this machine for its build, tests and publication (user idea, 2026-12-14). Today `.github/workflows/release.yml` already builds the files of a pushed `v<n>` tag, checks them against the release record and creates a draft. The candidate build, the two test runs, the record commit, the tag push, the publication and the outcome commit are manual steps that the release procedure in `AGENTS.md` describes.

## Settled design

- A pushed candidate branch named `r/v<n>` starts the workflow (user direction, 2026-12-14). The user chose a branch over a candidate tag because Git does not reliably delete a tag that other clones have fetched, while `git fetch --prune` removes a remote-tracking branch after the remote branch is deleted. A failed run leaves the branch in place, and a fix commit on the branch starts the workflow again. A successful run creates the `v<n>` tag and deletes the branch.
- A GitHub tag ruleset lets only the workflow create `v*` tags, so that a tag pushed by hand cannot skip the tests, and the design keeps published release tags from being moved or deleted (user direction, 2026-12-14).
- Engine v3 is the workflow's first release. The user chose to wait for the workflow instead of releasing v3 by the current procedure (user direction, 2026-12-14).
- The release suite and the hello-world base test run on a GitHub-hosted runner. On 2026-12-14, a spike workflow built the dev kind of the hello-world base on `windows-latest`. The release suite ran against that build through the off-screen runner and reported `ALL TESTS PASSED (17)` in under five minutes. The hello-world base test ran directly against the same build and passed in 25 seconds. The runner ran in interactive session 2 as `runneradmin`. The spike branch is deleted, and its run is https://github.com/astenlund/Pluri-Bot/actions/runs/49395625657.

## Proposed direction

- The workflow builds the release-candidate base from the branch head and runs the release suite and the hello-world base test. It then commits the release record with the tested hashes on top of the tested commit, as the step "Record the tested hashes" of the release procedure in `AGENTS.md` does today.
- A GitHub environment names the user as its required reviewer, so that the user can approve release steps from GitHub without anyone at this machine.
- The workflow creates the `v<n>` tag and publishes the release with the user's approval for each action. Before it publishes, the workflow reruns the release checks on the files in the draft release and publishes only when they pass, as `tools/Publish-EngineRelease.ps1` does today. After publication, the workflow reads the files back against the record, commits the outcome and deletes the candidate branch.
- The review gate stays outside the workflow: the candidate passes a clean review before the user pushes the branch.

## Open questions

- How the record commit and the outcome commit reach `main`. The release procedure says downstream projects read a published engine's record from `main`, so the workflow has to put both commits there, and `main` may have moved since the candidate branched.
- Which existing tools the workflow reuses as they are: `tools/Build-Release.ps1`, `tools/Test-EngineRelease.ps1`, `tools/New-EngineDraft.ps1` and `tools/Publish-EngineRelease.ps1`, and what becomes of `release.yml`, which a `v<n>` tag starts today.
- What the release procedure in `AGENTS.md` says afterwards, including the steps that the workflow takes over and the recovery steps for a failed run. Today the release procedure calls for deleting the tag if the release checks find that it marks the wrong commit. A deletion rule that targets `v*` applies as soon as the tag exists, so GitHub blocks that recovery for anyone without a bypass.
- Whether the user wants to keep separate approvals for tagging and publication or give one explicit approval for both. The release procedure today asks the user to approve the tag push first and to approve publication once the draft is ready.
- Where the workflow runs the privacy sweep that the working rules require before every push, since the sweep's literal terms live outside the repository, in this machine's LocalAppData.
- Which identity and token the workflow uses to push commits and tags, and how the design lets that identity create release tags while it protects published tags from moves and deletions. This needs care because GitHub applies a bypass to every rule in the ruleset that grants the bypass. If the workflow pushes the release record commit to the candidate branch with a GitHub App installation token or a personal access token, the push can start another run on that commit.
- How each run relates to the branch head that it tested. A fix commit can start a second run on `r/v<n>` while an earlier run waits for approval, and the workflow's own push of the release record can also start a run. The design has to settle which of these runs may tag, publish and delete the branch, because an earlier run that deletes the branch by name also removes a newer candidate that the branch holds.
- The spike's run warned that `actions/checkout@v4` and `actions/upload-artifact@v4` target Node.js 20, which GitHub has deprecated and now forces onto Node.js 24.
