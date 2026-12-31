---
status: exploring
---

# Switch engine vendor

A user could move a mission on their computer from one engine vendor to another. The user raised this on 2026-12-31 as a possible later function, when they decided how [Updates for any mission](updates-for-any-mission.md) treats forks of the engine.

An engine names the GitHub repository of the vendor that publishes it. Since engine v6, the first run of a mission on a computer locks the mission to the vendor of its engine there. A package of that mission with an engine from another vendor is then refused, also when the user replaced the file by hand. The engine offers no way to change the lock, so a user who wants to move to a fork can do so only on a computer that has not locked the mission to a vendor yet.

## Open questions

- Where does the user switch, in the menu of the package with the new vendor's engine, or in the package that they have now?
- What does the user confirm, and what does the package show about the new vendor before that?
- Does the switch cover one mission or every mission on the computer?
- What happens to the version order? The versions of two vendors do not follow one numbering, but the engine never lets the version of a mission go backwards.
- Does the switch also let the user change the release repository that a mission is tied to?
