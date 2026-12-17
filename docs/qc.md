# Quality checks

Run these commands from the project root on macOS 26 with Xcode installed. The tests use temporary libraries and offscreen AppKit windows. They do not read Apple Notes or the normal Lightweight Notes library.

```sh
swift test
./scripts/build-app.sh release
./scripts/qc-bundle.sh "$PWD/dist/Lightweight Notes.app"
```

For a quick check of the overlay and integrated editing workflows, run `swift test --filter QualityTests`.

| Area | What the tests check |
| --- | --- |
| Shortcut | Both orders of Option and Command, both release orders, one toggle per hold, Caps Lock, other modifiers, intervening input, counter wrap and rearming |
| Floating window | Key focus eligibility, panel level, visibility on deactivation, full-screen and Spaces configuration, repeated moves between simulated displays and recovery from an offscreen position |
| Editing | Native typing, title and body styles, checklist changes, tables, links, attachments, temporary search highlights and undo boundaries between notes |
| Library | Selection while editing a search result, duplicate and move, nested folders, deletion and recovery, quick notes, autosave, immediate hide and reload, simultaneous writers, and damaged data |
| Passwords | Hide and lock with edits pending, cleared editor and undo history, unavailable share and export actions, incorrect passwords, failed saves, and absence of selected plaintext markers in the test library |
| Bundle | Info.plist, executable, host architecture, deployment target, icon, library paths, bundle identifier and code signature integrity |

## Checks that require running the app

Follow [the user workflow](user-test.md) for global keyboard input, real full-screen windows, menu commands and focus restoration. Compare the interface with [the observed Notes layout](notes-reference.md). Try a second display if available, including unplugging it while the panel is open.

The shortcut tests feed modifier samples directly to the gesture recognizer. They cannot establish how frequently macOS delivers samples in a busy session. Test short taps while another app is active, a shortcut such as ⌥⌘F, a long hold, and the first tap after wake. Confirm the other app remains in its full-screen Space throughout.

The password checks inspect the test database and UI state. They do not cover system snapshots, backups, user exports or clipboard history. A successful local signature check also leaves notarization and distribution to other Macs untested.
