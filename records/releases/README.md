# Release records

Each Pluri-Bot engine release of the new line has one record here, `<tag>.json`, named by its tag (`v<engine>`). The record is public, so it holds only the release's tag, commit, engine version, asset hashes and the pass or fail outcome of each check; the machine-generated outputs stay on the author's machine in the LocalAppData `release-records\` folder. The downstream projects that the repository's `README.md` lists read these records from this repository's `main` branch. A downstream project checks a published engine's hash against its record there, and it adopts the engine only after the passing readback is recorded there, so a release's outcomes reach `main` before any downstream project relies on it.

The author writes the record before tagging, in the commit the tag will mark, with every field but `commit`, `outcomes` and `superseded` final: the release workflow refuses unless the files it builds from that commit have the SHA-256 the record names. After the release, a later commit fills in `commit`, the outcomes and, for a superseded release, `superseded`.

| Field | Content |
| --- | --- |
| `schema` | `1` |
| `tag` | The release tag, `v<engine>`. |
| `engine_version` | The engine version the tag names, which the engine file declares. |
| `engine_sha256` | The SHA-256 of the engine file, `engine.cmd`, which is the engine hash of every package assembled from it. |
| `base_sha256` | The SHA-256 of the hello-world base, `Pluri-Bot.cmd`, assembled as the release kind. |
| `commit` | The commit the tag marks, filled in after the release, or `null`. |
| `outcomes` | Each check's outcome, `pass` or `fail`, as the release reaches it: `review`, `workflow` (the workflow built the recorded SHA-256 from the tagged commit, which also shows the build deterministic), `publication` and `readback`. |
| `superseded` | `null`, or the reason a later release supersedes this one, for a failed readback or a defect found later. |
