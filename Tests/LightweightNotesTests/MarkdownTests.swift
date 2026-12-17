import AppKit
import XCTest
@testable import LightweightNotes

final class MarkdownTests: XCTestCase {
    @MainActor
    func testHeadingsListsLinksAndChecklistsRoundTrip() async throws {
        _ = NSApplication.shared
        let markdown = """
        # Research 🧭
        ## Reading
        ### Sources
        - [x] Read [one](https://example.com/item?q=a&b=1)
        - [ ] Follow up
          - Nested task
        1. Try **bold**, *italics*, ~~removed~~ and `code`.
        > A quote
        """
        let note = try NoteMarkdown.decode(markdown)
        XCTAssertTrue(note.string.contains("✓ Read one\n◯ Follow up\n• Nested task"))
        let exported = NoteMarkdown.encode(note)
        XCTAssertTrue(exported.hasPrefix("# Research 🧭\n## Reading\n### Sources\n"))
        XCTAssertTrue(exported.contains("- [x] Read [one](<https://example.com/item?q=a&b=1>)"))
        XCTAssertTrue(exported.contains("- [ ] Follow up\n  - Nested task\n1. Try **bold**, *italics*, ~~removed~~ and `code`."))
        let restored = try NoteMarkdown.decode(exported)
        XCTAssertEqual(restored.string, note.string)
        let index = (restored.string as NSString).range(of: "one").location
        let url = try XCTUnwrap(restored.attribute(.link, at: index, effectiveRange: nil) as? URL)
        XCTAssertEqual(url.absoluteString, "https://example.com/item?q=a&b=1")
    }

    @MainActor
    func testLocalLinkRoundTripAndDisallowedLinks() async throws {
        _ = NSApplication.shared
        let id = UUID()
        let url = NoteEditorController.noteURL(for: id)
        let note = try NoteMarkdown.decode("[Related](\(url.absoluteString))\n[File](file:///private/tmp/not-opened)")
        let restored = try NoteMarkdown.decode(NoteMarkdown.encode(note))
        XCTAssertEqual(restored.string, "Related\nFile")
        XCTAssertEqual(restored.attribute(.link, at: 0, effectiveRange: nil) as? URL, url)
        XCTAssertNil(restored.attribute(.link, at: restored.length - 1, effectiveRange: nil))
    }

    @MainActor
    func testHTMLImportKeepsLocalTextWithoutRenderingScriptsOrImages() async throws {
        _ = NSApplication.shared
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".html")
        defer { try? FileManager.default.removeItem(at: url) }
        let markup = "<html><head><title>Ignored</title></head><body><h1>Hello</h1><p>One &amp; two</p><script>ignored()</script><img src='https://example.invalid/no-load.png'></body></html>"
        try markup.write(to: url, atomically: true, encoding: .utf8)
        let note = try NoteImport.read(url)
        XCTAssertEqual(note.string, "Hello\nOne & two")
        XCTAssertFalse(note.containsAttachments)
    }

    @MainActor
    func testNewNoteReusesBlankDraftUnlessPinned() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = NotesLibrary(directory: folder)
        let first = library.createNote()
        let shell = NotesViewController(library: library)
        _ = shell.view
        for _ in 0..<5 { shell.newNote(nil) }
        XCTAssertEqual(library.notes.count, 1)
        XCTAssertEqual(library.selectedNoteID, first.id)
        library.togglePin(first.id)
        shell.newNote(nil)
        XCTAssertEqual(library.notes.count, 2)
        XCTAssertNotEqual(library.selectedNoteID, first.id)
        library.flush()
    }
}
