import AppKit
import XCTest
@testable import LightweightNotes

final class EditorTests: XCTestCase {
    @MainActor
    private func makeEditor(_ string: String = "") -> NoteEditorController {
        _ = NSApplication.shared
        let editor = NoteEditorController()
        editor.display(NSAttributedString(string: string, attributes: EditorStyle.body.attributes), modified: Date())
        return editor
    }

    @MainActor
    private func type(_ string: String, into editor: NoteEditorController) {
        editor.textView.insertText(string, replacementRange: editor.textView.selectedRange())
    }

    @MainActor
    func testTitleAndBodyAndSwitchingNotesResetsUndoAndCaret() async throws {
        let editor = makeEditor()
        let text = editor.textView
        var snapshots = [NSAttributedString]()
        editor.onChange = { snapshots.append($0) }
        type("Idea 🗽", into: editor)
        text.insertNewline(nil)
        type("Buy tickets", into: editor)
        let document = try XCTUnwrap(snapshots.last)
        XCTAssertEqual(document.string, "Idea 🗽\nBuy tickets")
        let title = try XCTUnwrap(document.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        let body = try XCTUnwrap(document.attribute(.font, at: document.length - 1, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(title.pointSize, 20)
        XCTAssertTrue(NSFontManager.shared.traits(of: title).contains(.boldFontMask))
        XCTAssertEqual(body.pointSize, 13)
        XCTAssertTrue(editor.history.canUndo)
        let before = snapshots.count
        text.setSelectedRange(NSRange(location: 0, length: 4))
        editor.display(NSAttributedString(string: "别的 🐈"), modified: Date())
        XCTAssertEqual(text.selectedRange(), NSRange(location: (text.string as NSString).length, length: 0))
        XCTAssertEqual(before, snapshots.count)
        XCTAssertFalse(editor.history.canUndo)
        XCTAssertFalse(editor.history.canRedo)
        editor.history.undo()
        XCTAssertEqual(text.string, "别的 🐈")
    }

    @MainActor
    func testChecklistReturnCompletionMoveAndExit() async throws {
        let editor = makeEditor()
        let text = editor.textView
        editor.toggleChecklist()
        type("Bread 🍞", into: editor)
        text.insertNewline(nil)
        type("Milk", into: editor)
        editor.toggleChecked()
        XCTAssertEqual(text.string, "◯ Bread 🍞\n✓ Milk")
        editor.moveItemUp()
        XCTAssertEqual(text.string, "✓ Milk\n◯ Bread 🍞")
        editor.moveCheckedToBottom()
        XCTAssertEqual(text.string, "◯ Bread 🍞\n✓ Milk")
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        text.insertNewline(nil)
        XCTAssertTrue(text.string.hasSuffix("✓ Milk\n◯ "))
        text.insertNewline(nil)
        type("Done", into: editor)
        XCTAssertEqual(text.string, "◯ Bread 🍞\n✓ Milk\nDone")
    }

    @MainActor
    func testMultiParagraphSelectionAndIndependentChecklists() async throws {
        let editor = makeEditor("A\nB\n\n◯ C\n")
        let text = editor.textView
        text.setSelectedRange(NSRange(location: 0, length: 3))
        editor.toggleChecklist()
        XCTAssertEqual(text.string, "◯ A\n◯ B\n\n◯ C\n")
        editor.checkAll()
        XCTAssertEqual(text.string, "✓ A\n✓ B\n\n◯ C\n")
        editor.uncheckAll()
        editor.toggleChecked()
        editor.deleteChecked()
        XCTAssertEqual(text.string, "◯ B\n\n◯ C\n")
    }

    @MainActor
    func testFormattingAndLinksPreserveSelectionAndFindHighlightIsTemporary() async throws {
        let editor = makeEditor("Tea ☕️ and cake")
        let text = editor.textView
        let selection = NSRange(location: 0, length: 3)
        text.setSelectedRange(selection)
        editor.toggleBold()
        editor.toggleUnderline()
        XCTAssertEqual(text.selectedRange(), selection)
        let attrs = text.attributedString().attributes(at: 0, effectiveRange: nil)
        let font = try XCTUnwrap(attrs[.font] as? NSFont)
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
        XCTAssertEqual(attrs[.underlineStyle] as? Int, 1)
        let url = try XCTUnwrap(NoteEditorController.linkURL("example.com"))
        XCTAssertEqual(url.absoluteString, "https://example.com")
        XCTAssertNil(NoteEditorController.linkURL("javascript:alert(1)"))
        editor.insertLink(url, label: "Tea", replacing: selection)
        editor.highlight("tea")
        XCTAssertNotNil(text.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 0, effectiveRange: nil))
        XCTAssertNil(text.attributedString().attribute(.backgroundColor, at: 0, effectiveRange: nil))
        XCTAssertNotNil(text.attributedString().attribute(.link, at: 0, effectiveRange: nil))
        editor.highlight("")
        XCTAssertNil(text.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: 0, effectiveRange: nil))
    }

    @MainActor
    func testTableLaysOutSideBySideSupportsTabRowsAndTextConversion() async throws {
        let editor = makeEditor("Title\n")
        let text = editor.textView
        editor.insertTable()
        type("First", into: editor)
        text.insertTab(nil)
        type("Second", into: editor)
        let manager = try XCTUnwrap(text.layoutManager)
        let container = try XCTUnwrap(text.textContainer)
        manager.ensureLayout(for: container)
        func cell(_ string: String) -> NSRect {
            let range = (text.string as NSString).range(of: string)
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            return manager.boundingRect(forGlyphRange: glyphs, in: container)
        }
        XCTAssertGreaterThan(cell("Second").minX, cell("First").maxX)
        XCTAssertEqual(cell("First").minY, cell("Second").minY, accuracy: 1)
        editor.addRow()
        editor.addColumn()
        editor.convertTableToText()
        XCTAssertEqual(text.string, "Title\nFirst\tSecond\t\n\t\t\n\t\t\n\n")
    }

    @MainActor
    func testReadOnlyAndAttachmentContent() async throws {
        let editor = makeEditor()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        let data = Data("Markdown export sample".utf8)
        try data.write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        try editor.attach([path])
        let content = editor.textView.attributedString()
        let attachment = try XCTUnwrap(content.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, data)
        editor.display(NSAttributedString(string: "Archived"), modified: Date(), editable: false)
        editor.toggleChecklist()
        editor.insertTable()
        editor.titleStyle()
        try editor.attach([path])
        XCTAssertEqual(editor.textView.string, "Archived")
        XCTAssertFalse(editor.history.canUndo)
    }
}

extension EditorTests {
    @MainActor
    func testInternalLinkKeepsLabelAndDispatchesOnlyCanonicalIDs() async throws {
        let editor = makeEditor("See project notes 📚")
        let text = editor.textView
        let target = NSRange(location: 4, length: 13)
        let id = UUID()
        let url = NoteEditorController.noteURL(for: id)
        text.setSelectedRange(target)
        editor.insertLink(url, label: "project notes", replacing: target)
        XCTAssertEqual(text.string, "See project notes 📚")
        text.setSelectedRange(NSRange(location: 9, length: 0))
        XCTAssertEqual(editor.linkTarget().0, target)
        XCTAssertEqual(editor.linkTarget().1, url.absoluteString)
        var opened = [UUID]()
        editor.openLinkedNote = { opened.append($0) }
        // Dispatch through AppKit to verify it recognizes the delegate selector.
        text.clicked(onLink: url, at: 5)
        XCTAssertEqual(opened, [id])
        for malformed in ["file:///tmp/unsafe", "localapp://open", url.absoluteString + "?launch=anything",
                          "lightweightnotes://note/foo/" + id.uuidString, "lightweightnotes://note/not-a-uuid"] {
            XCTAssertTrue(editor.textView(text, clickedOnLink: malformed, at: 5))
        }
        XCTAssertEqual(opened, [id])
        XCTAssertFalse(editor.textView(text, clickedOnLink: "https://example.com", at: 5))
    }
}
