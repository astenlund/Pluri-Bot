---
status: exploring
---

# Updates without the file name rule

A release would no longer have to declare the same package file name as the installed copy. The user raised this on 2027-01-01, when they decided on the follow-ups of [Updates for any mission](updates-for-any-mission.md).

The rule adds no security, because the engine vendor, the release repository and the mission ID identify a release. It does two practical things:

- It finds the package. The engine looks in a release for the file with the name that the copy's mission declares, and for the file with that name and `.sha256`.
- It keeps an unedited copy runnable. An update replaces the whole package, but the file on disk keeps its name. Every package refuses to start under another name than its mission declares. So a release with a new name would leave a copy that stops at its next launch and asks the user to rename it.

The rule also has a cost. An author can never rename a package, because the released copies would stop updating. An edited copy of a mission other than `dlss5` stops updating when its mission declares another name. An edited DLSS5-Bot copy does not, because the engine always looks for `DLSS5-Bot.cmd` in DLSS5-Bot's releases.

## Open questions

- How does the engine find the package in a release without knowing its name? A release could hold exactly one package, or it could name its package in a way that the engine reads.
- What happens to an unedited copy when the release declares a new name? The engine could rename the copy and its backups, or it could stop refusing a package under another name.
- Today all copies of a mission share one download, and a copy of a mission other than `dlss5` applies it only when the download declares the file name of that copy. Does one download then serve every copy?
- How do copies on engine v6, which enforces the rule, get past a rename?
