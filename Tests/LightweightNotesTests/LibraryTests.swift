import AppKit
import XCTest
@testable import LightweightNotes

final class LibraryTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    @MainActor
    func testQuickNotesCreatedOnDemandAndRetainedAsBuiltInRoot() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        XCTAssertFalse(library.folders.contains(where: \.isQuick))
        let first = library.createQuickNote()
        let folder = try XCTUnwrap(library.createFolder(named: "Custom"))
        let second = library.createQuickNote()
        XCTAssertEqual(library.scope, .folder(NoteFolder.quickID))
        XCTAssertEqual([first.folderID, second.folderID], [NoteFolder.quickID, NoteFolder.quickID])
        library.moveFolder(NoteFolder.quickID, to: folder.id)
        library.renameFolder(NoteFolder.quickID, to: "Renamed")
        library.deleteFolder(NoteFolder.quickID)
        library.flush()
        let reopened = NotesLibrary(directory: url)
        let quick = reopened.folders.filter(\.isQuick)
        XCTAssertEqual(quick.count, 1)
        XCTAssertNil(quick.first?.parentID)
        XCTAssertEqual(quick.first?.name, NoteFolder.quickName)
        XCTAssertEqual(reopened.count(in: .folder(NoteFolder.quickID)), 2)
        XCTAssertEqual(reopened.count(in: .all), 2)
    }

    @MainActor
    func testEmptyNoteAndRichDocumentRoundTrip() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        XCTAssertTrue(library.notes.isEmpty)
        let blank = library.createNote()
        let note = library.createNote()
        let font = NSFont.systemFont(ofSize: 21, weight: .bold)
        let document = NSMutableAttributedString(string: "Résumé 🧑🏽‍💻\n", attributes: [.font: font, .foregroundColor: NSColor.textColor])
        let table = NSTextTable()
        table.numberOfColumns = 2
        for i in 0..<4 {
            let block = NSTextTableBlock(table: table, startingRow: i / 2, rowSpan: 1, startingColumn: i % 2, columnSpan: 1)
            let style = NSMutableParagraphStyle()
            style.textBlocks = [block]
            document.append(NSAttributedString(string: "Cell \(i)\n", attributes: [.paragraphStyle: style]))
        }
        let file = FileWrapper(regularFileWithContents: Data("File payload".utf8))
        file.preferredFilename = "Example.txt"
        document.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: file)))
        document.append(NSAttributedString(string: "\nThe end.\n"))
        library.updateContent(document, for: note.id)
        library.flush()
        XCTAssertNil(library.lastError)
        XCTAssertFalse(library.hasUnsavedChanges)
        let reopened = NotesLibrary(directory: url)
        XCTAssertEqual(reopened.selectedNoteID, note.id)
        XCTAssertEqual(reopened.content(for: blank.id).length, 0)
        let result = reopened.content(for: note.id)
        XCTAssertNil(reopened.lastError)
        XCTAssertEqual(result.string, document.string)
        XCTAssertTrue(reopened.selectedNote?.hasAttachments == true)
        reopened.searchText = "example.txt"
        XCTAssertEqual(reopened.visibleNotes.map(\.id), [note.id])
        guard result.length == document.length else { return }
        XCTAssertEqual(result.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, font)
        let tableIndex = (result.string as NSString).range(of: "Cell 3").location
        let paragraph = result.attribute(.paragraphStyle, at: tableIndex, effectiveRange: nil) as? NSParagraphStyle
        let cell = try XCTUnwrap(paragraph?.textBlocks.first as? NSTextTableBlock)
        XCTAssertEqual(cell.startingColumn, 1)
        XCTAssertEqual(cell.startingRow, 1)
        let fileIndex = (result.string as NSString).range(of: "\u{fffc}").location
        let attachment = try XCTUnwrap(result.attribute(.attachment, at: fileIndex, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, file.regularFileContents)
    }

    @MainActor
    func testAttachmentOnlyTitleAndProtection() async throws {
        let library = NotesLibrary(directory: try temporaryDirectory())
        let note = library.createNote()
        let file = FileWrapper(regularFileWithContents: Data("Sample".utf8))
        file.preferredFilename = "Budget draft.txt"
        let body = NSAttributedString(attachment: NSTextAttachment(fileWrapper: file))
        library.updateContent(body, for: note.id)
        XCTAssertEqual(library.selectedNote?.title, "Budget draft.txt")
        try library.protectNote(note.id, password: "temporary")
        XCTAssertNil(library.selectedNote?.attachmentNames)
        library.searchText = "budget"
        XCTAssertTrue(library.visibleNotes.isEmpty)
        try library.unlockNote(note.id, password: "temporary")
        XCTAssertEqual(library.visibleNotes.first?.title, "Budget draft.txt")
        try library.removeProtection(note.id)
        library.lockAll()
        XCTAssertFalse(try XCTUnwrap(library.notes.first).isProtected)
    }

    @MainActor
    func testPastedControlCharactersCannotTruncateRichText() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        let note = library.createNote()
        let string = "🌕\0After NUL\r\nSecond line\u{2029}\u{fffc}\u{fffd}Last line"
        let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .medium)
        library.updateContent(NSAttributedString(string: string, attributes: [.font: font]), for: note.id)
        library.flush()
        XCTAssertNil(library.lastError)
        let result = NotesLibrary(directory: url).content(for: note.id)
        XCTAssertEqual(result.string, string)
        guard result.length > 0 else { return }
        let recovered = result.attribute(.font, at: result.length - 1, effectiveRange: nil) as? NSFont
        XCTAssertEqual(recovered?.fontName, font.fontName)
        XCTAssertEqual(recovered?.pointSize, font.pointSize)
    }

    @MainActor
    func testTaggedSmartFoldersSearchAndEditingStability() async throws {
        let library = NotesLibrary(directory: try temporaryDirectory())
        let a = library.createNote()
        library.updateContent(NSAttributedString(string: "Café\nRésumé #work #WORK #a-b #東京"), for: a.id)
        let b = library.createNote()
        library.updateContent(NSAttributedString(string: "Alpha\nNotes #workout"), for: b.id)
        XCTAssertEqual(Set(library.tags), ["work", "a-b", "東京", "workout"])
        XCTAssertEqual(library.count(in: .tag("work")), 1)
        library.searchText = "resume cafe"
        XCTAssertEqual(library.selectedNoteID, a.id)
        XCTAssertEqual(library.visibleNotes.map(\.id), [a.id])
        let smart = try XCTUnwrap(library.createFolder(named: "Work", smartQuery: "#work"))
        XCTAssertEqual(library.scope, .folder(smart.id))
        XCTAssertEqual(library.searchText, "")
        XCTAssertEqual(library.visibleNotes.map(\.id), [a.id])
        library.updateContent(NSAttributedString(string: "Still writing"), for: a.id)
        XCTAssertEqual(library.selectedNoteID, a.id)
        XCTAssertEqual(library.visibleNotes.map(\.id), [a.id])
        library.selectScope(.all)
        XCTAssertEqual(library.count(in: .folder(smart.id)), 0)
        library.deleteFolder(smart.id)
        XCTAssertEqual(library.notes.count, 2)
        XCTAssertEqual(library.count(in: .trash), 0)
    }

    @MainActor
    func testPinsSortSelectionAndUndoRestore() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        let subfolder = try XCTUnwrap(library.createFolder(named: "Folder"))
        let child = try XCTUnwrap(library.createFolder(named: "Child", parentID: subfolder.id))
        let a = library.createNote()
        library.updateContent(NSAttributedString(string: "Alpha"), for: a.id)
        let z = library.createNote()
        library.updateContent(NSAttributedString(string: "Zulu"), for: z.id)
        library.sortOrder = .title
        library.ascending = true
        XCTAssertEqual(library.visibleNotes.map(\.id), [a.id, z.id])
        library.togglePin(z.id)
        XCTAssertEqual(library.visibleNotes.map(\.id), [z.id, a.id])
        library.deleteFolder(subfolder.id)
        XCTAssertTrue(library.canUndoDelete)
        XCTAssertEqual(library.count(in: .trash), 2)
        library.undoDelete()
        XCTAssertEqual(library.count(in: .folder(child.id)), 2)
        library.deleteNote(z.id)
        library.moveNote(z.id, to: NoteFolder.defaultID)
        XCTAssertFalse(library.canUndoDelete)
        library.selectScope(.all)
        library.selectNote(a.id)
        library.flush()
        let reopened = NotesLibrary(directory: url)
        XCTAssertEqual(reopened.selectedNoteID, a.id)
        XCTAssertEqual(reopened.visibleNotes.map(\.id), [z.id, a.id])
        XCTAssertEqual(reopened.sortOrder, .title)
        XCTAssertTrue(reopened.ascending)
        reopened.permanentlyDeleteNote(a.id)
        XCTAssertEqual(reopened.notes.count, 2, "Permanent deletion requires a note in Recently Deleted")
        reopened.deleteNote(a.id)
        reopened.emptyTrash()
        reopened.flush()
        XCTAssertEqual(NotesLibrary(directory: url).notes.map(\.id), [z.id])
    }

    @MainActor
    func testFailedReadPreservesOriginalAndRejectsReplacement() async throws {
        let url = try temporaryDirectory()
        let path = url.appendingPathComponent("Notes.sqlite")
        let original = Data("This is not a valid database.".utf8)
        try original.write(to: path)
        let library = NotesLibrary(directory: url)
        XCTAssertNotNil(library.lastError)
        library.createNote()
        library.flush()
        XCTAssertTrue(library.hasUnsavedChanges)
        XCTAssertNotNil(library.lastError)
        XCTAssertEqual(try Data(contentsOf: path), original)
    }

    @MainActor
    func testSecondWriterCannotClobberSavedIndex() async throws {
        let url = try temporaryDirectory()
        let first = NotesLibrary(directory: url)
        let other = NotesLibrary(directory: url)
        let saved = first.createNote()
        first.flush()
        other.createNote()
        other.flush()
        XCTAssertNotNil(other.lastError)
        XCTAssertTrue(other.hasUnsavedChanges)
        XCTAssertEqual(NotesLibrary(directory: url).notes.map(\.id), [saved.id])
    }

    @MainActor
    func testPendingPasswordEditLocksEvenWhenSaveFails() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        let note = library.createNote()
        let password = "temporary test password"
        try library.protectNote(note.id, password: password)
        try library.unlockNote(note.id, password: password)
        let other = NotesLibrary(directory: url)
        other.createNote()
        other.flush()
        library.updateContent(NSAttributedString(string: "Pending edit"), for: note.id)
        library.lockAll()
        XCTAssertTrue(library.hasUnsavedChanges)
        XCTAssertEqual(library.selectedNote?.isLocked, true)
        XCTAssertTrue(library.content(for: note.id).string.isEmpty)
        XCTAssertThrowsError(try library.unlockNote(note.id, password: "incorrect"))
        try library.unlockNote(note.id, password: password)
        XCTAssertEqual(library.content(for: note.id).string, "Pending edit")
    }

    @MainActor
    func testAutosaveWithoutClosingWindow() async throws {
        let url = try temporaryDirectory()
        let library = NotesLibrary(directory: url)
        let note = library.createNote()
        library.updateContent(NSAttributedString(string: "Latest content"), for: note.id)
        for _ in 0..<30 where library.hasUnsavedChanges {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(library.hasUnsavedChanges)
        XCTAssertEqual(NotesLibrary(directory: url).content(for: note.id).string, "Latest content")
    }
}
