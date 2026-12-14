# Fixed-screen menu

Draw the engine's interactive screens in place within one fixed screen, using ANSI escape sequences, instead of printing new lines, so that the console never grows a scrollbar while the engine owns it (user idea, 2026-12-14). Today `Read-PluriBotChoice` in `engine/payload.ps1` prints its prompt and the whole choice list again after every key press, arrow keys included, so each move of the highlight adds about ten lines to the buffer. The header, the what's-changed box, Configure, the Stores view and the confirmations also print new lines.

## Settled design

- Every engine screen draws in place: the menu and its header, the choice lists, the what's-changed box, Configure, the Stores view and the confirmations (user direction, 2026-12-14).
- The engine keeps the fixed screen in the console's alternate screen buffer, which `ESC[?1049h` enters and `ESC[?1049l` leaves (user direction, 2026-12-14). The alternate screen has no scrollback, and leaving it shows the user's earlier output again. The engine does not resize the console buffer, because that works only in the classic console and changes a setting that the user owns.
- The engine leaves the alternate screen before it starts an AI host session or any other work that prints as a normal console program, and enters it again when the menu returns.

## Open questions

- What a screen does when its content is taller than the window, such as long release notes, a merge's list of changes or test output: page within the fixed screen, or leave the alternate screen while the output prints (left to design, 2026-12-14).
- How the engine makes sure that it leaves the alternate screen on every exit path, including an error, Ctrl+C and a closed window, and how it shows a message that it writes just before it exits, since leaving the alternate screen discards what the screen showed.
- Whether the console that the wrapper starts always processes escape sequences. PowerShell 7 is expected to turn on virtual terminal processing in the classic Windows Console Host, but nobody has checked this for the engine's launch.
- What the engine does when its output is not a console, such as redirected output, where it should print plain lines.
- How a screen redraws after the user resizes the window.
- How the release suite keeps its substituted console: `Write-PluriBotLine` adds each line to `$script:PluriBotConsole.Output` when a test substitutes the console, and the suite's cases assert on those lines, so the drawing layer must keep a form that the cases can read.

Captured 2026-12-14.
