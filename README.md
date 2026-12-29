# Pluri-Bot

Pluri-Bot is the engine of a composable AI bootstrap for Windows: one self-contained `.cmd` file that carries a shared engine and the mission of one task, launches Claude Code or Codex CLI with that mission's prompt, and keeps the package's trust, tests, stores and updates. A mission is a small set of files (a `MISSION.md` prompt template, a `PROJECT.json` and optional instruction and test files), so a new task needs no engine changes.

This repository holds the engine source and the hello-world mission, from which each release builds:

- `engine.cmd`, the engine file, which holds no mission and, from v1, only assembles packages, and whose SHA-256 is the engine hash of every package built from it;
- `Pluri-Bot.cmd` (from v1; `legacy-v67` published it as `DLSS5-ADDER.cmd`), the hello-world base, a harmless starting package for a new mission.

From v5, both files need PowerShell 7.4 or later. Engines up to v4 need PowerShell 7.5 or later and do not check the version. If a computer does not have a suitable version, this happens from v5:

- **PowerShell 7 is missing.** When you start a package, it can offer to install PowerShell 7 through WinGet. When it cannot offer that, it says why and shows Microsoft's install page. A run with `--internal-assemble` never offers the installation, so install the latest stable version yourself before you assemble a package.
- **PowerShell 7 is older than 7.4.** Both files name the version that they found, show Microsoft's install page and stop. Update PowerShell yourself.

The imported legacy v67 engine is released here as `legacy-v67`. The engine's new version line starts at v1, in which the engine file assembles packages itself. Each release of the new line is tagged `v<engine>`, and `records/releases/` holds its record. See `AGENTS.md` for the layout and the working rules, and `docs/repository-home/` for the design of this repository's creation.

## Mission repositories

A project that releases a mission of its own keeps the mission in its own repository and uses this repository's tools and release workflow. [docs/mission-repositories.md](docs/mission-repositories.md) describes what such a repository holds and how it releases.

## Downstream projects

These projects vendor the engine. Each one adopts a published engine release when it next ships a release of its own. A new downstream project may take the Foo-Bot form.

- [DLSS5-Bot](https://github.com/astenlund/DLSS5-Bot), the DLSS 5 mission.
