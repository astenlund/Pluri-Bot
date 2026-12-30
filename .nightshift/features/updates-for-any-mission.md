# Updates for any mission

A published package with one mission other than `dlss5` updates itself from its own release repository. The author of such a mission can then release it from a repository of their own, without DLSS5-Bot.

Today the engine names `astenlund/DLSS5-Bot` as its only release repository, and only a package with the mission ID `dlss5` can update itself. The [shared release tools](shared-release-tools.md) let another mission build and test its package, but its release run fails at the live check or at the interop cases, because both depend on the engine's updates.

This work was part of the slice "Updates for published bundles" of [Multi-mission packages](multi-mission-packages.md). On 2026-12-30, the user decided to make it a feature of its own, because a package with one mission does not need an engine that supports several missions. Updates for packages with several missions stay in that slice, which builds on this feature.

## Decisions

- A published package that holds one mission can update itself, whatever its mission ID is (user decision, 2026-12-28, on the inbox report `2026-12-27-dlss5-bot-shared-release-tools.md`).
- The package declares its own release repository, as it declares its own file name.
- A release run of the shared release tools can pass the live check and the interop cases for such a mission.
- DLSS5-Bot's packages keep updating from DLSS5-Bot's releases.
- The change alters the engine, so it needs a new engine version.

## Open questions

The user settles the first question before the building starts.

- What does the engine check before it trusts a release from a repository that the package itself declares? The answer decides whose code the engine installs automatically.
- What happens when the user has edited the mission of such a package? For DLSS5-Bot, the engine updates itself and keeps the edited mission. For packages with several missions, the user decided that a changed package only reports a newer release.
- What does a package do when it declares no release repository, such as one that somebody built only for their own use?
