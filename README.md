# Lightweight Notes

A Swift and AppKit notes app for macOS 26. Open **Lightweight Notes.app** once, then press **Option and Command together** and release either key to show or hide the window. Both keys must be up before the next toggle. The panel follows the pointer to the active display. It remains visible above standard full-screen apps when you click behind it.

The red close button and ⌘W hide the window. ⌘Q quits the app and stops the shortcut. The note icon in the menu bar lets you bring the window back, create notes and opt into **Open at Login**. Login startup is off by default.

## Working with notes

| Action | Shortcut |
| --- | --- |
| Show or hide | ⌥⌘ |
| New note or Quick Note | ⌘N or ⌥⌘N |
| New folder | ⇧⌘N |
| Switch to list, gallery or attachments | ⌘1, ⌘2 or ⌘3 |
| Focus the list or edit a selected note | ⌘Return or Return |
| Search the library or find within a note | ⌥⌘F or ⌘F |
| Start a checklist or check an item | ⇧⌘L or ⇧⌘U |
| Insert a table or attach files | ⌥⌘T or ⇧⌘A |
| Link to a URL or a local note | ⌘K or ⇧⌘K |
| Back or forward through notes | ⌥⌘[ or ⌥⌘] |

Use the first line for a title. Return starts body text. Click the date to switch between creation and edit times. Type an expression such as `(12 + 8) / 4 =` and press Tab to accept the suggested result. The Format menu controls this behavior.

Use the note’s **•••** menu to pin, move, protect, share a copy, print or delete it. Use the folder’s **•••** menu for sorting, grouping and previews. Drag notes to folders and use #tags to organize them. Recently Deleted keeps deleted items for 30 days. The app removes expired items when the library opens.

## Storage and compatibility

The local database is `~/Library/Application Support/Lightweight Notes/Notes.sqlite`. Changes autosave during typing and flush on hide and quit. Quit the app before copying the library for backup. Each locked note has its own password. Keep the password somewhere safe because there is no recovery service. Hiding the panel relocks protected notes.

The app has its own library. It does not read the Apple Notes database, connect to iCloud, synchronize accounts or offer live collaboration. This version has one editing window. It supports file attachments and images. The Apple Notes document scanner, audio recorder, handwriting recognition and full Math Notes solver are outside this build. System Writing Tools depend on the Mac's configuration.

Import plain text, Markdown, HTML, RTF or RTFD from the File menu. HTML is imported as text. Markdown supports common headings, styles, links, quotes, lists and checklists. Markdown export reduces tables to text and includes attachment names. Use the library backup to retain original attachments and formatting.

## Build and verify

Use Xcode 26.6 or another toolchain with Swift 6.2 or newer and the macOS 26 SDK. No external packages are required.

```sh
cd "lightweight-notes"
swift test --configuration release
./scripts/build-app.sh release
./scripts/qc-bundle.sh "$PWD/dist/Lightweight Notes.app"
open "$PWD/dist/Lightweight Notes.app"
```

Open `Package.swift` in Xcode to work on the source. The build script creates a locally signed .app for the current Mac architecture. Distribution to other Macs would require separate signing and notarization.

The gesture uses the session's modifier flags and aggregate activity counters. It samples at 60 Hz while the session is awake. A chord shorter than one sample can be missed. Adding a third key or clicking during the chord cancels it, preserving shortcuts such as ⌥⌘F. The app never records keystroke contents. For automation, `open -g lightweightnotes://toggle`, `open -g lightweightnotes://show` and `open -g lightweightnotes://hide` control the same panel.

See the [sanitized design reference](docs/notes-reference.md), [automated QC guide](docs/qc.md) and [live user-test record](docs/user-test.md).
