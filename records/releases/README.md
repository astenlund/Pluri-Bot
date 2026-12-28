# Release records

Each Pluri-Bot engine release of the new line has one record here, `<tag>.json`, named by its tag (`v<engine>`). The record is public, so it holds only the release's tag, commit, engine version, asset hashes and the pass or fail outcome of each check. The downstream projects that the repository's `README.md` lists read these records from this repository's `main` branch. A downstream project checks a published engine's hash against its record there, and it adopts the engine only after the passing readback is recorded there, so a release's outcomes reach `main` before any downstream project relies on it.

The release workflow writes the record in the commit that the tag marks, on top of the commit whose build passed the tests. Every field but `commit`, `outcomes` and `superseded` is final there, and the workflow publishes nothing unless the files that it builds from the tag have the SHA-256 that the record names. Once the tag exists, the workflow fills in `commit` and the outcomes that the run reached in a later commit, also when a later step of the run failed. A record with a `commit` therefore shows only that the tag exists, and passing `publication` and `readback` outcomes show that the release was published and read back. A missing outcome means that the record does not confirm the result, for example because GitHub did not answer. It does not mean that the step failed. The section "When a run fails" of `AGENTS.md` says how to go on from a failed run. The author fills in `superseded` by hand. The author wrote the records of v1 to v3 by hand, before this workflow existed.

| Field | Content |
| --- | --- |
| `schema` | `1` |
| `tag` | The release tag, `v<engine>`. |
| `engine_version` | The engine version the tag names, which the engine file declares. |
| `engine_sha256` | The SHA-256 of the engine file, `engine.cmd`, which is the engine hash of every package assembled from it. |
| `base_sha256` | The SHA-256 of the hello-world base, `Pluri-Bot.cmd`, assembled as the release kind. |
| `commit` | The commit the tag marks, filled in once the tag exists, or `null`. |
| `outcomes` | Each check's outcome, `pass` or `fail`, as the release reaches it: `review` (the author states it by pushing the candidate branch), `workflow` (the release checks on the files built from the tagged commit; a pass shows that the build gave the recorded SHA-256 again and is deterministic, and a failure can also come from another of these checks, such as a release listing that GitHub did not return), `publication` (recorded only as `pass`; when it is missing, the log of the workflow run shows why) and `readback`. |
| `superseded` | `null`, or the reason a later release supersedes this one, for a failed readback, a defect found later, or a version that was tagged but can no longer be finished. No downstream project should adopt a version whose `superseded` is filled in. A record without this field counts as not superseded. |
