<p align="center">
  <img src="docs/images/cover.jpg" width="100%" alt="Lightweight Notes — the Option and Command keys floating over a yellow notepad">
</p>

<p align="center">
  <strong>A native Mac notepad that floats over full-screen apps.</strong><br>
  Press <kbd>⌥ Option</kbd> + <kbd>⌘ Command</kbd> to bring it up. Press them again to put it away.
</p>

<p align="center">
  <a href="#get-started">Get started</a> &nbsp;·&nbsp;
  <a href="#shortcuts">Shortcuts</a> &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;·&nbsp;
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <a href="https://github.com/HarshyChoc/lightweight-notes/actions/workflows/macos.yml"><img alt="macOS build and tests" src="https://github.com/HarshyChoc/lightweight-notes/actions/workflows/macos.yml/badge.svg?branch=main"></a>
  <a href="Package.swift"><img alt="Swift 6.2 or newer" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&amp;logoColor=white"></a>
  <img alt="macOS 26 or newer" src="https://img.shields.io/badge/macOS-26%2B-252525?logo=apple&amp;logoColor=white">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/License-MIT-FAC43C"></a>
</p>

Watching a lecture in full screen? Tap **⌥⌘**, jot down a timestamp and tap **⌥⌘** again. The lecture stays on the same desktop. When you bring the note back, the cursor is where you left it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/notes-dark.png">
  <img src="docs/images/notes-light.png" width="100%" alt="Lightweight Notes showing a pinned Kyoto itinerary with folders, tags, a checklist and a link to a second note">
</picture>

## Get started

You’ll need **macOS 26 or later** and **Xcode 26 or later** with Swift 6.2 or newer. The app uses only system frameworks. There are no package dependencies or accounts to set up.

```sh
git clone https://github.com/HarshyChoc/lightweight-notes.git
cd lightweight-notes
./scripts/build-app.sh release
open "dist/Lightweight Notes.app"
```

The script builds and signs the app locally. To keep it, quit the app and move `dist/Lightweight Notes.app` into Applications. Launch it from there and choose **Open at Login** from the notes icon in the menu bar if you want the shortcut available after a restart.

**Using the shortcut**

Press Option and Command together in either order. Releasing either key toggles the panel once. Release both before the next tap. Closing the window with the red button or ⌘W keeps the shortcut active. Quitting with ⌘Q stops it.

## Inside the app

- **Write.** Start with a title and press Return for body text. Add headings, highlights, checklists, tables, links and files. Type `(12 + 8) / 4 =` and press Tab to insert the suggested result.
- **Organize.** Pin a note, drag it into a folder or type a #tag. A smart folder can collect all the notes that match a search, such as `#film`.
- **Find.** Search titles, text, tags and attachment names. Link notes together, then use Back and Forward to retrace your steps.
- **Move notes in and out.** Import text, Markdown, HTML, RTF or RTFD. Export a note as Markdown or PDF, print it, or share a copy through macOS. HTML imports as text. Markdown exports include attachment names and flatten tables to text.

<details>
<summary><strong>See the gallery view</strong> &nbsp; ⌘2</summary>

<br>
<img src="docs/images/gallery.png" width="100%" alt="Six sample notes in the gallery, with a pinned itinerary and a sidebar of folders and tags">

Double-click a card to open it in the editor. Use ⌘1 to return to the list.

</details>

## Shortcuts

| Keys | Action |
| --- | --- |
| <kbd>⌥</kbd> + <kbd>⌘</kbd> | Show or hide the panel from another app |
| ⌘N · ⌥⌘N | Create a note · Create a Quick Note |
| ⇧⌘N · ⌘D | New folder · Duplicate the selected note |
| ⌘1 · ⌘2 · ⌘3 | List · Gallery · Attachments |
| ⌥⌘F · ⌘F | Search all notes · Find in this note |
| ⌘Return · Return | Focus the list · Edit the selected note |
| ⇧⌘L · ⇧⌘U | Start a checklist · Toggle the current item |
| ⌥⌘T · ⇧⌘A | Insert a table · Attach files |
| ⌘K · ⇧⌘K | Add a web link · Link to another note |
| ⌥⌘[ · ⌥⌘] | Go back · Go forward |

## How it works

**The shortcut.** [ModifierMonitor](Sources/LightweightNotes/App/ToggleGesture.swift) samples the Mac’s modifier flags about 60 times a second while the session is awake. It compares aggregate input counts to spot other keys, clicks or scrolling. That lets ⌥⌘F reach the app you’re using without opening a note. The monitor never reads which letters you type. Very short taps between samples can be missed.

**The window.** [NotesPanel](Sources/LightweightNotes/App/NotesPanel.swift) is a floating AppKit panel that can take keyboard focus without moving the other app out of its full-screen Space. When you summon it, it uses the screen under your pointer. Hiding the panel keeps the editor alive, preserving your selection and undo history for the current unlocked note.

**The editor.** [NotesViewController](Sources/LightweightNotes/Shell/NotesViewController.swift) connects the folder sidebar, list and gallery to an [NSTextView editor](Sources/LightweightNotes/Editor/NoteEditorController.swift). The editor uses TextKit for rich text, tables, attachments and undo.

**The library.** [NotesLibrary](Sources/LightweightNotes/Library/NotesLibrary.swift) autosaves while you type and saves pending edits on hide and quit. [SQLite transactions](Sources/LightweightNotes/Library/LibraryStore.swift) keep each rich-text document and its searchable summary in sync.

<details>
<summary><strong>Control the panel from Terminal or a launcher</strong></summary>

```sh
open -g lightweightnotes://toggle
open -g lightweightnotes://show
open -g lightweightnotes://hide
```

These commands use the same window as the keyboard shortcut. They also work with launchers that can open URLs.

</details>

## Your notes stay on your Mac

Lightweight Notes has a separate library from Apple Notes. It has no iCloud sync or live collaboration. Changes to one app don’t affect the other.

- **Storage** lives at `~/Library/Application Support/Lightweight Notes/Notes.sqlite`. Quit the app and copy the entire library folder for a backup that includes attachments.
- **Locked notes** use individual passwords. The app [encrypts the body](Sources/LightweightNotes/Library/NotePassword.swift) with AES-GCM and removes its title, text, tags and attachment names from the saved search summary. Hiding the window relocks protected notes. There’s no password recovery. Ordinary notes are stored unencrypted.
- **Recently Deleted** keeps notes for 30 days. Expired notes are removed when the library opens. You can recover a note earlier from its **•••** menu.

## Development

Open [Package.swift](Package.swift) in Xcode or run the checks from the repository root.

```sh
swift test --configuration release
./scripts/build-app.sh release
./scripts/qc-bundle.sh "dist/Lightweight Notes.app"
```

The tests use temporary libraries. The [live Mac checks](docs/user-test.md) cover full-screen window behavior and focus. The [contribution guide](CONTRIBUTING.md) explains how to test your changes with a throwaway library.

[Report a bug](https://github.com/HarshyChoc/lightweight-notes/issues/new?template=bug.yml) · [Read the QC guide](docs/qc.md) · [MIT license](LICENSE)
