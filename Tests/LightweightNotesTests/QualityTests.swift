import AppKit
import XCTest
@testable import LightweightNotes

/// Exercise real state transitions without monitoring keys, ordering a window
/// onscreen, reading Apple Notes or using the user's application support directory.
final class QualityTests: XCTestCase {
    private let chord: CGEventFlags = [.maskCommand, .maskAlternate]

    func testBothOrdersHoldReleaseAndRearm() {
        for first in [CGEventFlags.maskCommand, .maskAlternate] {
            for remaining in [CGEventFlags.maskCommand, .maskAlternate] {
                var gesture = ToggleGesture()
                let caps = CGEventFlags.maskAlphaShift
                XCTAssertFalse(gesture.sample(flags: caps, activity: 10))
                XCTAssertFalse(gesture.sample(flags: first.union(caps), activity: 10))
                for _ in 0..<50 {
                    XCTAssertFalse(gesture.sample(flags: chord.union(caps), activity: 10))
                }
                XCTAssertTrue(gesture.sample(flags: remaining.union(caps), activity: 10))
                // Repressing one modifier while holding the other must not toggle again.
                for flags in [remaining, chord, first, []] {
                    XCTAssertFalse(gesture.sample(flags: flags.union(caps), activity: 10))
                }
                XCTAssertFalse(gesture.sample(flags: chord, activity: 11))
                XCTAssertTrue(gesture.sample(flags: [], activity: 11))
            }
        }
    }

    func testShortcutClickAndUnrelatedModifiersCancelToggle() {
        for extra in [CGEventFlags.maskShift, .maskControl, .maskSecondaryFn] {
            for samples in [
                [chord.union(extra), chord, []],
                [chord, chord.union(extra), chord, []],
                [.maskCommand, chord, .maskAlternate.union(extra), []]
            ] {
                var gesture = ToggleGesture()
                XCTAssertFalse(gesture.sample(flags: [], activity: 0))
                for flags in samples {
                    XCTAssertFalse(gesture.sample(flags: flags, activity: 0))
                }
            }
        }
        // Activity counters also catch short key presses entirely between two samples.
        for transition in 1...3 {
            var gesture = ToggleGesture()
            for (n, flags) in [CGEventFlags.maskCommand, chord, chord, []].enumerated() {
                XCTAssertFalse(gesture.sample(flags: flags, activity: n < transition ? .max : 0))
            }
            XCTAssertFalse(gesture.sample(flags: chord, activity: 0))
            XCTAssertTrue(gesture.sample(flags: [], activity: 0))
        }
    }

    @MainActor
    func testOverlayConfiguredForEditingAcrossSpaces() async {
        _ = NSApplication.shared
        let panel = NotesPanel()
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertGreaterThan(panel.level.rawValue, NSWindow.Level.normal.rawValue)
        XCTAssertTrue(panel.collectionBehavior.contains([.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]))
        XCTAssertTrue(panel.collectionBehavior.intersection([.moveToActiveSpace, .primary, .auxiliary, .fullScreenPrimary, .fullScreenNone]).isEmpty)
    }

    @MainActor
    func testRefittingAcrossDisplaysPreservesSizeAndKeepsTitlebarReachable() async {
        let displays = [
            NSRect(x: -1513, y: -146, width: 1513, height: 920),
            NSRect(x: 0, y: 51, width: 1728, height: 1065)
        ]
        let original = NSRect(x: 240, y: 100, width: 1000, height: 661)
        var frame = original
        // Alternating even and odd screen widths can reveal a one-point
        // expansion each time a centered half-point origin gets rounded.
        for pass in 0..<20 {
            let display = displays[pass % displays.count]
            frame = NotesPanel.fittedFrame(frame, in: display, center: true)
            XCTAssertEqual(frame.size, original.size)
            XCTAssertTrue(display.contains(frame))
            XCTAssertEqual(frame.midX, display.midX, accuracy: 0.5)
            XCTAssertEqual(frame.midY, display.midY, accuracy: 0.5)
        }
        let unclamped = NSRect(x: -1024, y: 1300, width: 1000, height: 661)
        let clamped = NotesPanel.fittedFrame(unclamped, in: displays[1], center: false)
        XCTAssertEqual(clamped.size, original.size)
        XCTAssertEqual(clamped.minX, displays[1].minX)
        XCTAssertEqual(clamped.maxY, displays[1].maxY)
        let smaller = NSRect(x: 320, y: 60, width: 840, height: 580)
        XCTAssertEqual(NotesPanel.fittedFrame(frame, in: smaller, center: false), smaller)
    }

    @MainActor
    private func inTemporaryLibrary(_ operation: (URL) throws -> Void) throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try operation(directory)
    }

    @MainActor
    func testRapidEditsDuplicateMoveAndReopenKeepIndependentSnapshots() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let folder = try XCTUnwrap(library.createFolder(named: "Archive"))
            let note = library.createNote(in: NoteFolder.defaultID)
            let edited = NSMutableAttributedString(string: "Café 🖋️\n")
            for n in 1...80 {
                edited.append(NSAttributedString(string: "第\(n)行\n"))
                library.updateContent(edited, for: note.id)
            }
            let before = edited.string
            let copy = try XCTUnwrap(library.duplicateNote(note.id))
            XCTAssertNotEqual(note.id, copy.id)
            library.moveNote(copy.id, to: folder.id)
            edited.append(NSAttributedString(string: "Only the original has this."))
            library.updateContent(edited, for: note.id)
            let after = edited.string
            edited.append(NSAttributedString(string: "Never committed"))
            library.flush()
            XCTAssertNil(library.lastError)
            let reopened = NotesLibrary(directory: directory)
            XCTAssertEqual(reopened.content(for: note.id).string, after)
            XCTAssertEqual(reopened.content(for: copy.id).string, before)
            reopened.selectScope(.folder(folder.id))
            XCTAssertEqual(reopened.visibleNotes.map(\.id), [copy.id])
        }
    }

    @MainActor
    func testEditorSelectionTrashRestoreAndImmediateHide() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let first = library.createNote().id
            let shell = NotesViewController(library: library)
            let panel = NotesPanel()
            panel.contentViewController = shell
            shell.installToolbar(on: panel)
            XCTAssertEqual(shell.splitViewItems.count, 3)
            let text = shell.editor.textView
            text.insertText("Study 📖", replacementRange: text.selectedRange())
            text.insertNewline(nil)
            text.insertText("Finish #reading", replacementRange: text.selectedRange())
            shell.editor.toggleChecklist()
            shell.editor.toggleChecked()
            let original = text.string
            XCTAssertTrue(original.contains("✓ Finish #reading"))
            XCTAssertEqual(library.selectedNote?.title, "Study 📖")
            XCTAssertEqual(library.count(in: .tag("reading")), 1)
            XCTAssertEqual(shell.listRows.compactMap(\.note).first?.id, first)
            shell.newNote(nil)
            let second = try XCTUnwrap(library.selectedNoteID)
            XCTAssertNotEqual(first, second)
            text.insertText("Second", replacementRange: text.selectedRange())
            library.selectNote(first)
            XCTAssertEqual(text.string, original)
            shell.deleteNote(nil)
            XCTAssertEqual(text.string, "Second")
            shell.select(.trash)
            XCTAssertFalse(text.isEditable)
            XCTAssertEqual(text.string, original)
            shell.restoreNote(nil)
            shell.select(.all)
            library.selectNote(first)
            XCTAssertTrue(text.isEditable)
            XCTAssertEqual(text.string, original)
            shell.prepareToHide()
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(library.hasUnsavedChanges)
            let reopened = NotesLibrary(directory: directory)
            XCTAssertEqual(reopened.content(for: first).string, original)
            XCTAssertEqual(reopened.content(for: second).string, "Second")
        }
    }

    @MainActor
    func testNestedFolderDeletionThenRestoreRetainsContentAndValidDestination() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let parent = try XCTUnwrap(library.createFolder(named: "Work"))
            let child = try XCTUnwrap(library.createFolder(named: "Research", parentID: parent.id))
            library.moveFolder(parent.id, to: child.id)
            XCTAssertNil(library.folders.first { $0.id == parent.id }?.parentID)
            let note = library.createNote(in: child.id)
            library.updateContent(NSAttributedString(string: "Experiment\nResults"), for: note.id)
            library.deleteFolder(parent.id)
            library.flush()
            let reopened = NotesLibrary(directory: directory)
            reopened.selectScope(.trash)
            XCTAssertTrue(reopened.visibleNotes.contains { $0.id == note.id })
            reopened.restoreNote(note.id)
            reopened.flush()
            let recovered = NotesLibrary(directory: directory)
            recovered.selectScope(.all)
            let result = try XCTUnwrap(recovered.visibleNotes.first { $0.id == note.id })
            XCTAssertTrue(recovered.folders.contains { $0.id == result.folderID && !$0.isSmart })
            XCTAssertEqual(recovered.content(for: note.id).string, "Experiment\nResults")
        }
    }

    @MainActor
    func testHiddenLockedNoteHasNoEditorHistoryAndDisablesCopyOrExport() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let id = library.createNote().id
            let shell = NotesViewController(library: library)
            let panel = NotesPanel()
            panel.contentViewController = shell
            shell.installToolbar(on: panel)
            let editor = shell.editor
            editor.textView.insertText("Private draft", replacementRange: editor.textView.selectedRange())
            try library.protectNote(id, password: "test")
            try library.unlockNote(id, password: "test")
            let text = editor.textView
            text.insertText(" revised", replacementRange: text.selectedRange())
            let copy = NSMenuItem(title: "Duplicate", action: #selector(NotesViewController.duplicateNote(_:)), keyEquivalent: "")
            let export = NSMenuItem(title: "Export", action: #selector(NotesViewController.exportNote(_:)), keyEquivalent: "")
            XCTAssertTrue(shell.validateMenuItem(copy))
            XCTAssertTrue(shell.validateMenuItem(export))
            shell.prepareToHide()
            XCTAssertTrue(library.selectedNote?.isLocked == true)
            XCTAssertTrue(text.string.isEmpty)
            XCTAssertTrue(editor.view.isHidden)
            XCTAssertFalse(text.isEditable)
            XCTAssertFalse(editor.history.canUndo)
            XCTAssertFalse(shell.validateMenuItem(copy))
            XCTAssertFalse(shell.validateMenuItem(export))
            let menu = shell.noteMenu()
            let share = try XCTUnwrap(menu.items.first { $0.action == #selector(NotesViewController.shareNote(_:)) })
            XCTAssertFalse(shell.validateMenuItem(share))
            shell.duplicateNote(nil)
            XCTAssertEqual(library.notes.count, 1)
            XCTAssertFalse(panel.isVisible)
            try library.unlockNote(id, password: "test")
            XCTAssertEqual(text.string, "Private draft revised")
        }
    }

    @MainActor
    func testGallerySearchAcrossFoldersAndReturnToEditor() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let first = library.createNote().id
            library.updateContent(NSAttributedString(string: "Library\nCafé"), for: first)
            let folder = try XCTUnwrap(library.createFolder(named: "Reading"))
            let second = library.createNote(in: folder.id).id
            library.updateContent(NSAttributedString(string: "Book list"), for: second)
            let shell = NotesViewController(library: library)
            let panel = NotesPanel()
            panel.contentViewController = shell
            shell.installToolbar(on: panel)
            shell.showGallery(nil)
            XCTAssertTrue(shell.gallery)
            XCTAssertEqual(shell.grid.numberOfItems(inSection: 0), 1)
            shell.search.searchField.stringValue = "cafe"
            shell.searchFieldDidStartSearching(shell.search.searchField)
            XCTAssertEqual(library.scope, .all)
            XCTAssertEqual(library.selectedNoteID, first)
            XCTAssertEqual(shell.grid.numberOfItems(inSection: 0), 1)
            library.searchText = "no match"
            XCTAssertFalse(shell.listMessage.isHidden)
            XCTAssertNil(library.selectedNoteID)
            XCTAssertEqual(shell.grid.numberOfItems(inSection: 0), 0)
            library.searchText = ""
            XCTAssertEqual(shell.grid.numberOfItems(inSection: 0), 2)
            library.selectNote(second)
            shell.openSelection(nil)
            XCTAssertFalse(shell.gallery)
            XCTAssertEqual(shell.editor.textView.string, "Book list")
            XCTAssertFalse(shell.editor.view.isHidden)
            XCTAssertFalse(panel.isVisible)
            library.flush()
            XCTAssertNil(library.lastError)
        }
    }

    @MainActor
    func testStaleWriterPreservesBothCommittedAndUnsavedVersions() async throws {
        try inTemporaryLibrary { directory in
            let first = NotesLibrary(directory: directory)
            let id = first.createNote().id
            first.updateContent(NSAttributedString(string: "Original"), for: id)
            first.flush()
            let second = NotesLibrary(directory: directory)
            first.updateContent(NSAttributedString(string: "Saved elsewhere"), for: id)
            first.flush()
            second.updateContent(NSAttributedString(string: "Local unsaved text"), for: id)
            second.flush()
            XCTAssertNotNil(second.lastError)
            XCTAssertTrue(second.hasUnsavedChanges)
            XCTAssertEqual(second.content(for: id).string, "Local unsaved text")
            XCTAssertEqual(NotesLibrary(directory: directory).content(for: id).string, "Saved elsewhere")
        }
    }

    @MainActor
    func testChangingLastMatchWhileTypingKeepsTheSameNote() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let first = library.createNote().id
            library.updateContent(NSAttributedString(string: "First #todo"), for: first)
            let second = library.createNote().id
            library.updateContent(NSAttributedString(string: "Second #todo"), for: second)
            library.selectScope(.tag("todo"))
            library.searchText = "todo"
            library.selectNote(second)
            library.updateContent(NSAttributedString(string: "Finished"), for: second)
            XCTAssertEqual(library.selectedNoteID, second)
            XCTAssertTrue(library.visibleNotes.contains { $0.id == second })
            library.selectNote(first)
            XCTAssertEqual(library.visibleNotes.map(\.id), [first])
            library.deleteNote(first)
            XCTAssertTrue(library.canUndoDelete)
            library.moveNote(first, to: NoteFolder.defaultID)
            XCTAssertFalse(library.canUndoDelete)
            library.flush()
            XCTAssertNil(library.lastError)
        }
    }

    @MainActor
    func testProtectPreviouslySavedNoteThenHideWithPendingEdit() async throws {
        try inTemporaryLibrary { directory in
            let library = NotesLibrary(directory: directory)
            let note = library.createNote()
            let secret = "uniqueplainmarkerqctrial"
            let password = "temporary passphrase 🔒"
            let text = "Public title\n\(secret) #unlisted"
            library.updateContent(NSAttributedString(string: text), for: note.id)
            library.flush()
            try library.protectNote(note.id, password: password)
            if library.notes.first(where: { $0.id == note.id })?.isLocked == true {
                try library.unlockNote(note.id, password: password)
            }
            let revised = text + "\nFinal edit"
            library.updateContent(NSAttributedString(string: revised), for: note.id)
            library.lockAll()
            library.flush()
            XCTAssertNil(library.lastError)
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            XCTAssertFalse(files.isEmpty)
            for file in files where !file.hasDirectoryPath {
                let bytes = try Data(contentsOf: file)
                for marker in [password, secret] {
                    for encoding in [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian] {
                        XCTAssertNil(bytes.range(of: try XCTUnwrap(marker.data(using: encoding))), file.lastPathComponent)
                    }
                }
            }
            let reopened = NotesLibrary(directory: directory)
            let locked = try XCTUnwrap(reopened.notes.first { $0.id == note.id })
            XCTAssertTrue(locked.isLocked)
            XCTAssertFalse(locked.preview.contains(secret))
            XCTAssertFalse(locked.plainText.contains(secret))
            XCTAssertTrue(locked.tags.isEmpty)
            XCTAssertThrowsError(try reopened.unlockNote(note.id, password: "wrong"))
            XCTAssertFalse(reopened.content(for: note.id).string.contains(secret))
            try reopened.unlockNote(note.id, password: password)
            XCTAssertEqual(reopened.content(for: note.id).string, revised)
        }
    }
}
