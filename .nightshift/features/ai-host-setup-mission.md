# AI host setup mission

A new mission would install an AI host on a computer that has none (user idea, 2026-12-13). A user would run it before any other mission on a computer that has not used AI tools before, or together with another mission (user idea, 2026-12-13). Today the engine needs an AI host, Claude Code or Codex CLI, to run the agent of every mission. When default host selection finds neither command, the engine stops with the message "Install Claude Code or Codex CLI, sign in, then run the launcher again." This mission supersedes the feature [Offer AI host install](offer-ai-host-install.md), which planned an engine offer to install a host at that point (user direction, 2026-12-13). When choosing to move the design into this mission, the user noted that the old feature predated [Multi-mission packages](multi-mission-packages.md). The motivating case stays the same: a support mission on a computer that the user does not own or did not set up, such as a client's PC or a relative's laptop, where the launch should get from a double-click to a running agent without a separate setup trip.

The feature has four slices:

1. **PowerShell 7 offer.** The wrapper of every package offers to install PowerShell 7 when it is missing. This slice is built in engine v5 but has not shipped. The test that the section "Test of the real installation" describes has passed, so the slice ships when engine v5 is released. The section "PowerShell 7 offer as built" describes it.
2. **Install and sign in.** The setup mission installs an AI host, signs the user in and offers clean-up. It waits for the scripted execution mode.
3. **Setup in a combined launch.** The setup mission runs before the other missions of a combined launch.
4. **PowerShell 7 removal.** Clean-up also removes PowerShell 7 when the setting is "nothing" and the package installed it. This slice has a low priority and may never be built (user decision, 2026-12-28). The other slices do not wait for it.

## Directions

- The mission would be its own package (user direction, 2026-12-13).
- The mission would run without an agent, as a mission in the scripted execution mode that the [Composable AI bootstrap builder](composable-bootstrap-builder.md) plans (user direction, 2026-12-13). That mode suits the mission, because no agent can run before a host is installed. The engine does not have that mode yet.
- On a computer without an AI host, a failed step makes the mission fail (user direction, 2026-12-13). Where a host is available, falling back to an agent can be an option (user direction, 2026-12-13).
- The mission would also handle sign-in, so that an AI-driven mission can run once the host is installed, either on its own or as part of a combined launch (user direction, 2026-12-13).
- A setting in the package would decide how much the mission leaves on the target computer: nothing, the host signed out, or the host with its sign-in token (user direction, 2026-12-13). The person who packages the bot chooses the setting.

## Decisions at graduation

The user settled these decisions on 2026-12-26 and 2026-12-27, except where an entry names another date.

PowerShell 7:

- The engine needs PowerShell 7, and Windows includes only Windows PowerShell 5.1. Up to engine v4, the wrapper exited without a message when it could not find `pwsh.exe`. Instead, the wrapper says what is missing, asks the user, installs PowerShell 7 from Microsoft's official source and continues. When nobody can answer, it installs nothing and explains how to get PowerShell 7.
- The oldest version that a package runs in is PowerShell 7.4. When the package finds an older version, it stops before it loads the payload, names the version it found and the minimum, and says how to update. It does not offer to update PowerShell. The user decided this on 2026-12-28.
- The package records that it installed PowerShell 7, so that clean-up can tell.

Hosts and sign-in:

- The mission supports Claude Code and Codex CLI. The person who packages the bot either sets a default, which the person at the computer can change, or limits the package to one host.
- On a computer that already has a host that the mission did not install, the mission offers to sign in if the host is signed out. It later removes only a sign-in that it made itself. It never signs out an account that was already there.
- The mission always shows the login link or code as text. It adds the QR code only when the console is large enough.
- Before someone signs in remotely, the mission warns that their account and its credentials will be on this computer.
- When sign-in fails, the mission offers to try again. If the user gives up, the host stays installed, the run counts as failed, and a later run resumes with the sign-in.
- The mission does not write the engine's machine settings.

Clean-up:

- The setup run leaves the host in place and records what it installed. Running the setup package again offers clean-up, which applies the package setting. If nobody runs the package again, the host and its sign-in stay on the computer.
- When the packager chooses no value for the setting, clean-up signs the host out and leaves it installed.
- Clean-up removes PowerShell 7 only when the setting is "nothing" and the package installed it. Every other Pluri-Bot package on that computer then has to offer to install it again. The slice PowerShell 7 removal holds this work. Until that slice is built, clean-up with the setting "nothing" leaves PowerShell 7 installed and tells the user so (user decision, 2026-12-28).

Failures:

- A setting in the package, which the person who packages the bot chooses, says whether an agent may take over after a failed step. If the setting allows it and a host is available, the engine shows the failure and asks the person at the computer. When nobody can answer, the run fails. A host that is signed out does not count as available.
- A package that does not carry this mission still stops when it finds no host, but its message also mentions the setup package.

## PowerShell 7 offer as built

The wrapper, `engine/wrapper.cmd`, does all of this before it loads the payload:

- When `pwsh.exe` is not on the PATH, the wrapper looks in `%LOCALAPPDATA%\Microsoft\WindowsApps` and then in `PowerShell\7` under the Program Files folder for 64-bit programs and under the one for 32-bit programs. On 64-bit Windows, `%ProgramW6432%` and `%ProgramFiles(x86)%` name these two folders in every console. A 32-bit Windows sets neither name, so there the wrapper uses `%ProgramFiles%`. A console keeps the PATH that it started with, so the wrapper repeats this search right after an installation. If none of these folders holds `pwsh.exe` then, the wrapper asks the user to start the package again in a new window. The wrapper starts the `pwsh.exe` that it found by its full path. It does not change the PATH, because PowerShell 7 puts its own folder on the PATH of its process when it starts.
- The wrapper asks the `pwsh.exe` that it found for its version before it loads the payload. If the version is older than 7.4, the wrapper names the version and the path, asks the user to update PowerShell and stops. It does not offer to update PowerShell itself. Version 7.4 runs on .NET 8. The versions before 7.3 pass quotation marks to other programs in another way, so an argument for Git or an AI host could arrive changed.
- When PowerShell 7 is still missing and the wrapper finds WinGet, it asks, and only `yes` or `y` installs it. The question goes to the console itself, so a person sees it also when the output is redirected. The wrapper does not ask when its input is redirected, when `LOCALAPPDATA` is not set, or for an internal mode or a payload dump, also when `--host` or `--model` stands in front of it.
- WinGet installs the package `Microsoft.PowerShell` from the source `winget`. [Microsoft's install page](https://learn.microsoft.com/en-us/powershell/scripting/install/install-powershell-on-windows) recommends WinGet for Windows clients. A policy or a user can give another source the name `winget`, and WinGet then uses that source instead of Microsoft's. So the wrapper first asks WinGet for the address behind that name, and it installs nothing unless the address is `https://cdn.winget.microsoft.com/cache`, which Microsoft uses. It asks again right before the installation, because every WinGet call looks the name up anew. A change in the moment between that answer and the installation would still go unnoticed, because WinGet selects a source only by its name. The wrapper does not check the package itself and relies on the checks that WinGet makes.
- Before it installs anything, the wrapper asks WinGet whether PowerShell is already installed. It goes on only when WinGet answers that it found no package. Otherwise WinGet could upgrade an installation that the user made, and the record would claim that installation for the package. The installation also runs with `--no-upgrade`, in case another installer finishes between the check and the installation.
- The record is `%LOCALAPPDATA%\Pluri-Bot\engine\installed-powershell.json`, which names the WinGet package `Microsoft.PowerShell` and the WinGet source `winget`. Before the installation, each launch creates a folder of its own beside it, `installed-powershell.<number>.tmp`, prepares the record there, and installs nothing when that fails. Only after a successful installation does the wrapper move the prepared record to its place. If it cannot move it, the wrapper prints a warning and goes on, so a missing record does not prove that no package installed PowerShell 7. A `.tmp` folder that is left proves nothing about an installation. No engine code reads this file yet. It exists for the slice PowerShell 7 removal.
- When the wrapper cannot find or install PowerShell 7, when it finds an older version, or when the `pwsh.exe` that it found does not start, it says why it stopped, shows the address of the install page and ends with exit code 1. It waits for a key first when a person can answer, so that a double-clicked window stays open. An internal mode or a payload dump ends without waiting.

When WinGet is missing, the wrapper does not download PowerShell 7 in another way. The user agreed to that limit on 2026-12-27.

## Test of the real installation

Engine v5 is not released until this test has passed (user decision, 2026-12-28). The suite tests the wrapper against a stub WinGet, so this test is the only one that installs PowerShell 7. A result counts only for the engine whose SHA-256 it names, so a change to the engine needs a new test.

The test needs a Windows computer or a virtual machine that has WinGet and no PowerShell 7. Sign in with a standard Windows account, not an administrator account. Use an account under which no Pluri-Bot package has run, because an earlier run can leave an installation record or trust in an engine. On a virtual machine, take a snapshot first, so that the test can be repeated.

1. On the development computer, build the package from the commit that is meant for the release. Run `pwsh -NoProfile -File tools/Build-Release.ps1 -ReleaseCandidate HEAD`, and copy `build/Pluri-Bot.cmd` to a folder on the test computer. Keep the file name.
2. On the test computer, open a Command Prompt in the ordinary way, not as administrator, and check the starting state:
   - `where winget` shows a path.
   - `where pwsh` finds nothing, and none of the folders `%LOCALAPPDATA%\Microsoft\WindowsApps`, `%ProgramFiles%\PowerShell\7` and `%ProgramFiles(x86)%\PowerShell\7` holds a `pwsh.exe`. The package also looks in these folders.
   - `whoami /groups | findstr S-1-5-32-544` shows nothing. If it shows a line, the account belongs to the administrators, and Windows can then be set to give an installation administrator rights without a question. Use a standard account instead.
   - The folder `%LOCALAPPDATA%\Pluri-Bot` does not exist. If it exists, use another account.
3. Double-click `Pluri-Bot.cmd`. The package says that it did not find PowerShell 7 and asks whether to install it. Answer `yes`.
4. Wait for the installation. Note whether Windows asks for permission or for the password of an administrator.
5. Check that the same window goes on without an error or a warning and asks whether to trust the engine of the package. Note the SHA-256 in the question. Leave the question open for the next step.
6. In a new Command Prompt, run `powershell -NoProfile -Command "Get-Process pwsh | Select-Object -ExpandProperty Path"` and note the path. If the path contains a folder named `WindowsApps`, the package started PowerShell 7 through its alias in `%LOCALAPPDATA%\Microsoft\WindowsApps`. If the path ends with `PowerShell\7\pwsh.exe`, WinGet used the MSI installer. Both are a pass. Then choose "Do not trust it" in the window of the package, which ends the launch.
7. Check that the file `%LOCALAPPDATA%\Pluri-Bot\engine\installed-powershell.json` exists and that its folder holds no folder whose name starts with `installed-powershell.` and ends with `.tmp`.
8. Double-click the package again. It must not offer the installation again, and it must ask the same question about trust. Choose "Do not trust it" again.
9. Open a new Command Prompt. Run `winget list --id Microsoft.PowerShell --exact --source winget` and then `echo %ERRORLEVEL%`, which must show 0.
10. In the same window, run `winget install --id Microsoft.PowerShell --exact --source winget --no-upgrade` and then `echo %ERRORLEVEL%`. WinGet must say that the package is already installed, and the number must not be 0. [WinGet's list of return codes](https://github.com/microsoft/winget-cli/blob/master/doc/windows/package-manager/winget/returnCodes.md) gives -1978335135 for that. If WinGet stops for another reason, such as a lost connection, repeat this step. The wrapper relies on this refusal, because it would take 0 as a sign that it installed PowerShell 7 itself.

The test has passed when every step gives the result that it describes. If the package stops instead, note its message and the code that the message names. If Windows asks for permission in step 4, the user decides whether version 5 can be released like that. Record these points in this section: the result, the date, the SHA-256 from step 5, the answer from step 4, the path from step 6, and the versions of Windows, WinGet and PowerShell.

### Result on 2026-12-28

The test passed: every step gave the result that it describes. It ran in a new Hyper-V virtual machine, under a standard account that had not run a Pluri-Bot package before.

- Engine SHA-256 from step 5: `b5430ef80fed99d984b6e63d92caa3f65f1d4645b2e43246db383ad94f58533d`.
- Permission in step 4: Windows asked neither for permission nor for the password of an administrator.
- Path from step 6: `C:\Program Files\WindowsApps\Microsoft.PowerShell_7.7.1.0_x64__8wekyb3d8bbwe\pwsh.exe`. WinGet installed the MSIX package, and the package started PowerShell 7 through its alias.
- Return code from step 10: -1978335135, with the message "A package version is already installed. Installation cancelled."
- Versions: Windows 11 Enterprise Evaluation 10.0.26300.10251, WinGet 1.6.10121 and PowerShell 7.7.1.

The test did not cover an installation through the MSI installer, because WinGet chose the MSIX package.

## Testing the setup mission

A temporary Windows account on the development computer is enough to test the installation of a host, the sign-in and the clean-up of both (user decision, 2026-12-28). These tests need no virtual machine. Only a test of the slice PowerShell 7 removal needs a computer or a virtual machine that has no PowerShell 7 at the start.

## Carried over from Offer AI host install

These decisions were settled for the engine offer on 2026-11-01. They apply to this mission unless later design changes them.

- Install route: the mission uses each host's official per-user install route, without elevation. Design settles the exact route for each host and its integrity check, a pinned hash or a signature check, from the vendor's current documentation. When the mission cannot verify the installer, it refuses to install and shows the install-and-sign-in message quoted above.
- Missing versus ambiguous: host detection distinguishes a computer with no candidate host from one with more than one matching `claude` or `codex` command on PATH. Only a computer with no candidate host gets an install. The ambiguous case gets its own error, which lists the conflicting paths.
- Unattended launches: the mission installs nothing without an explicit yes from a person. When nobody can answer, such as with redirected input or a package in non-interactive mode, the mission stops with the install-and-sign-in message, because sign-in needs a person anyway.
- Removal: the mission records what it installed on the computer. It never removes a host that it did not install.
- Sign-in on another device: in a support case, the person at the computer may have no account of their own and may be told to use the account of whoever sent them the file. The mission therefore lets someone complete the login on another device. When the console is large enough, it shows the host's login link or device code as a QR code beside the plain text, so that the user can photograph it and send it to the account owner.

## Open questions

### PowerShell 7 removal

- Whether clean-up may treat an installation by any Pluri-Bot package as its own. The record says that a package installed PowerShell 7, but it does not say which package did. It also does not show that the PowerShell 7 that is there now is that installation, because the user may have removed it and installed PowerShell 7 again since.

### Install and sign in

- Whether the mission can install Codex CLI under the carried-over rule that it refuses an installer that it cannot verify. A check of the official documentation on 2026-12-26 found no published checksum or signature. For [Claude Code](https://code.claude.com/docs/en/setup), the documentation describes a signed manifest with SHA-256 values and a signed Windows binary.
- Which login flows someone can complete on another device, and how the mission obtains the link or code. On 2026-12-26, [the Codex documentation](https://learn.chatgpt.com/docs/auth) described a device-code login that is in beta and that must first be enabled in the ChatGPT account. The [Claude Code documentation](https://code.claude.com/docs/en/authentication) described a login URL that the user can copy and a prompt that accepts a pasted code, but it did not say that this works from another device. Test both before design.
- Whether the engine or the mission carries the QR encoder, and which block characters the classic Windows Console Host displays.
- Whether the engine may offer an agent on another host when the user gives up a failed sign-in and that other host is signed in. The decisions above say that such a run counts as failed and that a later run resumes the sign-in. They also say that an agent may take over after a failed step if the package allows it, and they do not say which rule applies here.
- How the setup package offers clean-up when it runs again after a failed sign-in. The decisions above say that such a run resumes the sign-in and that running the package again offers clean-up, but they do not say how the two offers combine.
- Whether a remote sign-in changes what the mission leaves on the computer, or how strongly it offers clean-up, because the account then belongs to someone who is not at the computer.
- What the mission does when the package is limited to one host and the computer has only the other host. The carried-over rules install a host only on a computer that has none, and the decisions above do not say whether the mission then uses the host that is there, installs the other one or stops.
- Where the record of what the mission installed lives, and how an installed host fits the engine's trust and auto-update model.
- What the mission tells the user when it refuses to install. The carried-over rules show the engine's install-and-sign-in message, which ends with "run the launcher again". When a standalone setup package shows that message, a user who follows it runs the setup package again instead of the mission that needed the host.
- What the engine does when it cannot resolve a host named by `--host`, `PLURI_BOT_AGENT_HOST`, the machine configuration or the package's seed. Today, if the machine configuration names a host that has been uninstalled, the engine refuses Execute before it starts a session. Clean-up can cause that state when the user configured the installed host.

### Setup in a combined launch

- The combined launch of [Multi-mission packages](multi-mission-packages.md) starts with research agents. How does the engine run setup and sign-in before it can start those agents on a computer without a host?
- How does the engine find the newly installed host and start the next mission in the same launch? If an installer adds the host's folder to the user's PATH setting, the running launcher keeps its original PATH. The engine may then miss the host when it looks up the command by name.
- Whether a combined launch also offers clean-up when it ends, since the other missions no longer need the host then. Unless the user decides otherwise, clean-up waits until the setup package runs again, as the decisions above say.

Captured 2026-12-13. Graduated 2026-12-27 with the slices and decisions above.
