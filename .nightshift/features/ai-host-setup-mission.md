---
status: exploring
---

# AI host setup mission

A new mission would install an AI host on a computer that has none (user idea, 2026-12-13). A user would run it before any other mission on a computer that has not used AI tools before, or together with another mission (user idea, 2026-12-13). Today the engine needs an AI host, Claude Code or Codex CLI, to run the agent of every mission. When default host selection finds neither command, the engine stops with the message "Install Claude Code or Codex CLI, sign in, then run the launcher again." This mission supersedes the feature [Offer AI host install](offer-ai-host-install.md), which planned an engine offer to install a host at that point (user direction, 2026-12-13). When choosing to move the design into this mission, the user noted that the old feature predated the [Multi-mission packages](multi-mission-packages.md) draft. The motivating case stays the same: a support mission on a computer that the user does not own or did not set up, such as a client's PC or a relative's laptop, where the launch should get from a double-click to a running agent without a separate setup trip.

## Directions

- The mission would be its own package (user direction, 2026-12-13).
- The mission would run without an agent, as a mission in the scripted execution mode that the [Composable AI bootstrap builder](composable-bootstrap-builder.md) plans (user direction, 2026-12-13). That mode suits the mission, because no agent can run before a host is installed. The engine does not have that mode yet.
- On a computer without an AI host, a failed step makes the mission fail (user direction, 2026-12-13). Where a host is available, falling back to an agent can be an option (user direction, 2026-12-13).
- The mission would also handle sign-in, so that an AI-driven mission can run once the host is installed, either on its own or as part of a combined launch (user direction, 2026-12-13).
- A setting in the package would decide how much the mission leaves on the target computer: nothing, the host signed out, or the host with its sign-in token (user direction, 2026-12-13). The person who packages the bot chooses the setting.

## Carried over from Offer AI host install

These decisions were settled for the engine offer on 2026-11-01. They apply to this mission unless later design changes them.

- Install route: the mission uses each host's official per-user install route, without elevation. Design settles the exact route for each host and its integrity check, a pinned hash or a signature check, from the vendor's current documentation. When the mission cannot verify the installer, it refuses to install and shows the install-and-sign-in message quoted above.
- Missing versus ambiguous: host detection distinguishes a computer with no candidate host from one with more than one matching `claude` or `codex` command on PATH. Only a computer with no candidate host gets an install. The ambiguous case gets its own error, which lists the conflicting paths.
- Unattended launches: the mission installs nothing without an explicit yes from a person. When nobody can answer, such as with redirected input or a package in non-interactive mode, the mission stops with the install-and-sign-in message, because sign-in needs a person anyway.
- Removal: the mission records what it installed on the computer. It never removes a host that it did not install.
- Sign-in on another device: in a support case, the person at the computer may have no account of their own and may be told to use the account of whoever sent them the file. The mission therefore lets someone complete the login on another device. It shows the host's login link or device code as a QR code in the console, beside the plain link, so that the user can photograph it and send it to the account owner.

## Open questions

- Who decides whether the mission falls back to an agent where a host is available? One idea is to combine settings with user approval (user idea, 2026-12-13). Who would give that approval remains open.
- The [builder's scripted execution mode](composable-bootstrap-builder.md#scripted-execution-and-export) leaves open whether a signed-out host counts as available for agent fallback. The setup mission can reach that case if it installs a host and sign-in then fails.
- Today the wrapper exits without a message before it runs mission code if it cannot find `pwsh.exe`. Should the setup package require PowerShell 7, or should it also start on a computer without it?
- Which hosts the mission installs, and how the user or the person who packages the bot chooses between them.
- What the mission does on a computer that already has one host, whether that host is signed in or signed out, such as a host that an earlier run kept or that someone installed by other means. Under the carried-over rules, the mission installs a host only on a computer with no candidate host, and it never removes a host that it did not install. But those rules do not say whether the package setting may sign out such a host or remove its sign-in token.
- Which login flows each host offers that someone can complete on another device, such as a device-code flow or an OAuth link whose callback does not need the local browser, and how the mission obtains the link or code. Check each host's current CLI before design.
- How the mission renders the QR code in the console: whether the engine or the mission carries an encoder, which block characters the classic Windows Console Host displays, and what the user sees when the console is too small.
- The risk of a login that someone completes remotely: the sender's account and its credentials end up on a computer that the sender does not control. What the mission warns about, and how that risk bears on the setting that decides what stays on the computer.
- When the setting removes the host or the sign-in token, whether the mission removes them after its own run or after the next mission of a combined launch ends. If a standalone setup package applies the setting "nothing" at the end of its run, it removes the host before a separate mission can use it. How should a standalone run apply that setting?
- What the mission does when the install succeeds but sign-in fails, for example because a device code expires. Should the mission remove the host that it installed, or should a later run find the installed host and resume sign-in?
- Should the mission offer to uninstall the host it installed and remove the host's stored sign-in when the session ends? This offer remains an option beside the package setting that controls what the mission leaves on the computer (user direction, 2026-12-13).
- How an installed host fits the engine's trust and auto-update model, and where the record of what the mission installed lives.
- The [Multi-mission packages](multi-mission-packages.md) draft starts combined launches with research agents. How does the engine run setup and sign-in before it can start those agents on a computer without a host? How does the engine find the newly installed host and start the next mission in the same launch? If an installer adds the host's folder to the user's PATH setting, the running launcher keeps its original PATH. The engine may then miss the host when it looks up the command by name.
- Whether the mission also writes the engine's machine settings for the new host, such as the host path, model and effort in `machine-config.json`.
- How should a package that does not carry this mission respond when default host selection finds no host?
- What should the engine do when it cannot resolve a host named by `--host`, `PLURI_BOT_AGENT_HOST`, the machine configuration or the package's seed? This question also applies to the setup mission. Today, if the machine configuration names a host that has been uninstalled, the engine refuses Execute before it starts a session.
- What the mission tells the user when it refuses to install. The carried-over rules show the engine's install-and-sign-in message, which ends with "run the launcher again". When a standalone setup package shows that message, a user who follows it runs the setup package again instead of the mission that needed the host.

Captured 2026-12-13.
