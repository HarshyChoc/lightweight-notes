# Real-user checks

These checks use a disposable local notes library and an empty native Mac window. Keep Apple Notes and any regular Lightweight Notes instance out of the test. Launch the built application with a new directory for the first run and reuse it for the relaunch.

Run from the project root, in a terminal with a GUI session.

```sh
trial="$(mktemp -d /private/tmp/lightweight-notes-ui.XXXXXX)"
app="$PWD/dist/Lightweight Notes.app"
swiftc scripts/user-test-host.swift -o "$trial/NotesFocusProbe"
"$trial/NotesFocusProbe" "$app" &
open "$app" --args --library "$trial/library"
```

The probe logs changes to focus, full-screen state and window order. It exits after 20 minutes or when closed. In a successful full-screen test, the log reports `fullscreen=true`, `probeOnScreen=true` and `notesAboveProbe=true` together. Hiding the panel should return `typingInProbe=true`. Keep the terminal open for the log and to reuse `$trial` on relaunch.

## Journeys

1. Begin typing in the empty probe. Press ⌥⌘, release, write a title and body, then hide the panel and continue typing in the probe. Repeat with Command down first. Holding the keys must trigger only once, and an ordinary three-key shortcut must leave visibility unchanged.
2. Put just the probe into full screen. Show the notes panel, put the cursor back into the probe, and verify the panel stays above it. Hide the panel, verify keyboard focus, then exit full screen.
3. Compose a note with a first-line title, a second line, accented text and a tag. Apply formatting, continue a checklist with Return, check one item and leave another unchecked. Hide and return without saving explicitly.
4. Create a folder and second note. Pin one note, search by a body word, try a missing term, clear search and check the expected folder, selection and text.
5. Delete a test note. Confirm isolation in Recently Deleted, read-only state and recovery to the correct folder.
6. Edit and quit promptly. Relaunch using `open "$app" --args --library "$trial/library"`. Check text, selection, rich formatting, checklist state and folder membership.

## Observations on macOS 26.6.1, Apple silicon

I exercised a locally packaged build using a disposable library. The first launch opened an empty note with the insertion point ready. Return changed the title to body text. I made two checklist items using ⇧⌘L and Return, checked the second with ⇧⌘U, and saw the tag appear in the sidebar. ⌥⌘F found a word in a checklist, highlighted it, displayed No Results for a missing word, and cleared on Escape. The panel stayed open throughout that shortcut.

I created a folder with ⇧⌘N, made a new note inside it with ⌘N, pasted an accented word and an emoji, and applied bold. The pin command moved it to Pinned. Deleting it moved it into Recently Deleted with a read-only editor. Recovering it restored the original folder, content and pin. I appended text and immediately pressed ⌘Q. The isolated database contained the last edit, both notes, the pin and the selected folder after exit.

The release build reopened that same test library at the edited note. The final line, bold text, Unicode, folder and pin survived. The corrected 1,000 × 661 window measured 228 pt and 279 pt for its first two panes. It displayed the entire clock and compact search button. The formatting popover opened with 15 controls and dismissed on Escape. ⌘2 showed both gallery cards. Double-clicking a card opened the right note and focused its editor. Its checked and unchecked items survived relaunch and supported clicking and ⌘Z.

One formatting edge case surfaced during the test. After a bold line ending in 🌷, Return and typing a new sentence left unusually wide spaces. The saved font runs confirmed that Apple Color Emoji applied to the spaces and a digit on that new line. The editor engineer added a fix and the regression test `testBodyAfterEmojiUsesNormalBodyFontAndSpacing`. I repeated the original steps on a fresh note in the final release. “Full screen entry 7pm” displayed with normal spacing and the persisted font run for the entire line used the regular body font.

In the final release I entered `2+2=` and pressed Tab, which produced `2+2= 4`. The new contrast, full timestamps and centered editor date were legible. ⌘W left the app running with zero visible windows. Calling `open -g lightweightnotes://toggle` restored one 1,000 × 664 window in the same process. The accessibility tree reported the editor focused before typing. Return and “Back in focus” appended a line to the same note without clicking, and the saved document contained it after quit.

The full-screen test used the app's local URL handler to exercise show and hide independently of physical key input. The following values came from the probe in one continuous cycle of `open -g lightweightnotes://hide` followed by two `open -g lightweightnotes://toggle` calls. The probe remained in full screen and on screen with its text area as its first responder throughout these four observations.

| System uptime in seconds | Notes panel visible | Notes above probe | Front application |
| --- | --- | --- | --- |
| 186827.15 | Yes | Yes | Probe |
| 186832.67 | No | No | Probe |
| 186833.27 | Yes | Yes | Probe |
| 186834.12 | No | No | Probe |

Native UI automation could type into both windows independently after showing the panel. Targeted input can set focus itself, so this check cannot establish where physical keystrokes go. The automation service rejected a modifier-only key press with `keyPressIncludedNoNonModifierKeys`. Physical ⌥⌘ handling, different release orders and long holds require a separate check. The full-screen test covers a standard AppKit full-screen window.
