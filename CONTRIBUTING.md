# Contributing to Lightweight Notes

The most useful fixes start with a task that feels slower or less reliable than it should. A three-step example and your macOS version are enough to open an [issue](https://github.com/HarshyChoc/lightweight-notes/issues).

## Work in a temporary library

Use macOS 26 and Xcode 26 or later. Fork the repository, clone your fork and open `Package.swift` in Xcode, or work in Terminal. From the project root, quit any running copy of Lightweight Notes, then run the following commands.

```sh
./scripts/build-app.sh debug
trial="$(mktemp -d)"
open "$PWD/dist/Lightweight Notes.app" --args --library "$trial"
```

The `--library` argument takes a directory. A running copy can receive a reopen event instead of the new launch arguments, which is why it matters to quit first. Use the same directory when testing persistence. Use made-up notes, including in screenshots and recordings.

## Before opening a pull request

1. Explain the behavior you changed and how to reproduce it. Include a regression test for a bug fix where practical.
2. Run the same checks as [CI](.github/workflows/macos.yml).

   ```sh
   swift test --configuration release
   ./scripts/build-app.sh release
   ./scripts/qc-bundle.sh "dist/Lightweight Notes.app"
   ```

3. For UI changes, check both appearances and the minimum window size. For shortcut changes, try ⌥⌘ in a full-screen app, then try ⌥⌘F. Only the two-key gesture should toggle the panel.
4. For storage changes, reopen an existing test library and verify the final edit, attachments, locked notes and recovery from Recently Deleted.

The [QC guide](docs/qc.md) and [live test record](docs/user-test.md) cover more cases. Keep personal notes, databases, signing keys and private screenshots out of commits and issues.
