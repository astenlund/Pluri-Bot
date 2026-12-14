# Fixed-screen menu

Draw the engine's interactive screens in place within one fixed screen, using ANSI escape sequences, instead of printing new lines, so that the console never grows a scrollbar while the engine owns it (user idea, 2026-12-14). Today `Read-PluriBotChoice` in `engine/payload.ps1` prints its prompt and the whole choice list again after every key press, arrow keys included, so each move of the highlight adds about ten lines to the buffer. The header, the what's-changed box, Configure, the Stores view and the confirmations also print new lines.

## Settled design

- Every engine screen draws in place: the menu and its header, the choice lists, the what's-changed box, Configure, the Stores view and the confirmations (user direction, 2026-12-14).
- The engine keeps the fixed screen in the console's alternate screen buffer, which `ESC[?1049h` enters and `ESC[?1049l` leaves (user direction, 2026-12-14). The alternate screen has no scrollback, and leaving it shows the user's earlier output again. The engine does not resize the console buffer, because that works only in the classic console and changes a setting that the user owns.
- The engine leaves the alternate screen before it starts an AI host session or any other work that prints as a normal console program, and enters it again when the menu returns.
- The design keeps the drawing code as simple as the goals allow, because the engine travels inside every single `.cmd` package, and the package should not grow by megabytes without need (user direction, 2026-12-14). The components and renderers that the proposed direction describes are held to that limit, so the design chooses the smallest set of components that covers the engine's screens rather than a general-purpose UI framework.

## Proposed direction

- A resizable text component holds text that can be taller than the window. It shows the text one page at a time and reflows it when the user resizes the window (user idea, 2026-12-14). This would answer the questions of what a screen does with content taller than the window and how a screen redraws after a resize.
- Each kind of component has a dedicated renderer that formats the component's content for the current window size, so that, for example, the header, a choice list and a text region each handle their own layout (user idea, 2026-12-14). A screen would then be a header, a text region and a footer for choices or key hints that stays at the bottom, and the engine would lay out the screen again from the current window size on every redraw.

## Open questions

- Which kinds of component the engine needs, and what the screen layout does when the header and the footer alone do not fit the window, such as a minimum window size or a simpler fallback layout.
- What the text component receives. Today callers pass `Write-PluriBotLine` finished lines, some of them indented by hand, such as the `  New package:` line of the what's-changed box. To reflow text, the component needs paragraphs and the indent that each paragraph keeps when it wraps, such as a hanging indent for a list item, so every screen's output changes its form, not only the long content.
- How the engine detects a resize. .NET's `ReadKey` is expected to drop the console's resize events, but nobody has checked this. The simple route is to compare `[Console]::WindowWidth` and `[Console]::WindowHeight` while the engine waits for a key and to redraw when they change, so the loop that reads keys would poll instead of block.
- Which keys page through a text region, such as PageUp, PageDown, Home and End, so that they do not clash with the letter shortcuts and arrow keys of the choice lists, and which component the arrow keys move when a screen shows both a text region and a choice list.
- What happens to output that is still being produced, such as a running test: a live region that follows the end of the text, or leaving the alternate screen while the output prints. The proposed text component suits text that already exists, such as release notes or a merge's list of changes.
- How the engine makes sure that it leaves the alternate screen on every exit path, including an error, Ctrl+C and a closed window, and how it shows a message that it writes just before it exits, since leaving the alternate screen discards what the screen showed.
- Whether the console that the wrapper starts always processes escape sequences. PowerShell 7 is expected to turn on virtual terminal processing in the classic Windows Console Host, but nobody has checked this for the engine's launch.
- What the engine does when its output is not a console, such as redirected output, where it should print plain lines.
- How the release suite keeps its substituted console: `Write-PluriBotLine` adds each line to `$script:PluriBotConsole.Output` when a test substitutes the console, and the suite's cases assert on those lines, so the drawing layer must keep a form that the cases can read. If the components keep their content as logical text and the renderers apply a window width only when they draw, the cases can assert on that logical text without depending on the window size.

Captured 2026-12-14.
