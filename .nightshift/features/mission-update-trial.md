# Trial of mission updates on GitHub

The release suite replaces GitHub with recorded responses, so no mission other than `dlss5` has yet updated itself from a real release. This trial shows whether the path that [Updates for any mission](updates-for-any-mission.md) built works on GitHub.

The trial can only follow the release of engine v6, because a computer keeps an update only when the vendor of its engine has published that engine. The user decided on 2027-01-01 that it comes before another mission has its first release. A fault that it finds in the engine needs a new engine version.

## What the trial shows

- A small test mission in a repository of its own, built as [Mission repositories](../../docs/mission-repositories.md) describes, gets two releases through the shared release workflow. Both release runs pass, the live check included, and the second run also passes the interop cases.
- A copy of the first release finds the second one during a session, and its next launch installs the engine and the mission of the second release. For this, an unedited copy must run a session before the second release is published, and the session's check for a release must finish. The computer then records the first release. Without that record, the computer treats the copy as edited and keeps its mission.
- A copy with an edited mission keeps its mission and is offered the mission of the second release. The second release must change the mission for this, because a copy is offered nothing when the release holds the mission that the edit replaced.

To show that an update also takes a new engine, the two releases need two published engines from v6 on. With only one such engine, the trial covers an update of the mission alone.

Creating the repository and each release are the user's decisions. The user also decides whether the repository stays public after the trial.
