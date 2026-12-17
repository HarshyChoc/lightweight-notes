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

extension EditorTests {
    @MainActor
    func testMathPrecedenceSelectionAndInvalidInput() async throws {
        let editor = makeEditor()
        for (source, value) in [("1 + 2 * 3", "7"), ("(1 + 2) × 3", "9"),
                                ("-1.5 + 3", "1.5"), ("50 × 20%", "10"), ("100 + 10%", "110"),
                                ("(100 - 5%) ÷ 2", "47.5"), ("0.1 + .2 =", "0.3")] {
            editor.display(NSAttributedString(string: source), modified: Date())
            XCTAssertEqual(editor.calculation()?.answer, value, source)
        }
        for source in ["1/0", "hello", "2+alert(1)", "2**4", "100 / (2-2)", "1+2 ==", "4.5.6*9",
                       String(repeating: "(", count: 45) + "1+2" + String(repeating: ")", count: 45)] {
            editor.display(NSAttributedString(string: source), modified: Date())
            XCTAssertNil(editor.calculation(), source)
        }
        editor.display(NSAttributedString(string: "Price 12 * 3 today"), modified: Date())
        editor.textView.setSelectedRange(NSRange(location: 6, length: 6))
        editor.calculateResult()
        XCTAssertEqual(editor.textView.string, "Price 12 * 3 = 36 today")
    }

    @MainActor
    func testMathSuggestionAcceptDismissAndAutomaticMode() async throws {
        let editor = makeEditor("2 + 3")
        let prior = UserDefaults.standard.object(forKey: "MathResults")
        defer { UserDefaults.standard.set(prior, forKey: "MathResults") }
        editor.suggestMathResults()
        type("=", into: editor)
        XCTAssertEqual(editor.textView.string, "2 + 3=")
        XCTAssertNotNil(editor.mathPosition)
        editor.textView.insertTab(nil)
        XCTAssertEqual(editor.textView.string, "2 + 3= 5")
        XCTAssertNil(editor.mathPosition)
        editor.display(NSAttributedString(string: "3 * 4"), modified: Date())
        type("=", into: editor)
        editor.textView.cancelOperation(nil)
        XCTAssertNil(editor.mathPosition)
        XCTAssertEqual(editor.textView.string, "3 * 4=")
        editor.insertMathResults()
        editor.display(NSAttributedString(string: "7 - 1"), modified: Date())
        type("=", into: editor)
        XCTAssertEqual(editor.textView.string, "7 - 1= 6")
        editor.disableMathResults()
        editor.display(NSAttributedString(string: "8 × 2"), modified: Date())
        type("=", into: editor)
        XCTAssertNil(editor.mathPosition)
        XCTAssertEqual(editor.textView.string, "8 × 2=")
    }

    @MainActor
    func testRepeatedRelaunchAfterBoldEmojiAndImmediateLastEdit() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let expected = "Sunday route\nCross at the café near 5th and Main. 🌷\nFull screen entry 7pm"
        var id: UUID?
        var edited: Date?
        for launch in 0..<10 {
            let library = NotesLibrary(directory: directory)
            if launch == 0 { id = library.createNote().id }
            let shell = NotesViewController(library: library)
            let panel = NotesPanel()
            panel.contentViewController = shell
            shell.installToolbar(on: panel)
            shell.focusEditor()
            let text = shell.editor.textView
            if launch == 0 {
                type("Sunday route", into: shell.editor)
                text.insertNewline(nil)
                shell.editor.toggleBold()
                type("Cross at the café near 5th and Main. 🌷", into: shell.editor)
                text.insertNewline(nil)
                type("Full screen entry 7", into: shell.editor)
                library.flush()
                type("p", into: shell.editor)
                type("m", into: shell.editor)
                edited = library.selectedNote?.modifiedAt
            }
            XCTAssertEqual(library.selectedNoteID, id)
            XCTAssertEqual(text.string, expected, "Launch \(launch)")
            XCTAssertEqual(library.selectedNote?.plainText, expected)
            XCTAssertEqual(library.selectedNote?.modifiedAt, edited)
            shell.prepareToHide()
            XCTAssertFalse(library.hasUnsavedChanges)
            XCTAssertNil(library.lastError)
        }
    }

    @MainActor
    func testBodyAfterEmojiUsesNormalBodyFontAndSpacing() async throws {
        let editor = makeEditor()
        let text = editor.textView
        type("Directions", into: editor)
        text.insertNewline(nil)
        type("Once there 🌷", into: editor)
        let line = (text.string as NSString).range(of: "Once there 🌷")
        text.setSelectedRange(line)
        editor.toggleBold()
        text.setSelectedRange(NSRange(location: NSMaxRange(line), length: 0))
        text.typingAttributes[.font] = try XCTUnwrap(NSFont(name: "AppleColorEmoji", size: 13))
        text.insertNewline(nil)
        type("Entry at 7pm", into: editor)
        let end = (text.string as NSString).range(of: "Entry at 7pm")
        for index in end.location..<NSMaxRange(end) {
            let font = text.attributedString().attribute(.font, at: index, effectiveRange: nil) as? NSFont
            XCTAssertEqual(font, EditorStyle.body.font, "Offset \(index - end.location)")
        }
    }

    @MainActor
    func testTypedBulletsAndBackspaceRemoveTheEntireMarker() async throws {
        let editor = makeEditor()
        type("*", into: editor)
        type(" ", into: editor)
        XCTAssertEqual(editor.textView.string, "• ")
        type("Widgets", into: editor)
        editor.textView.insertNewline(nil)
        XCTAssertEqual(editor.textView.string, "• Widgets\n• ")
        editor.textView.deleteBackward(nil)
        XCTAssertEqual(editor.textView.string, "• Widgets\n")
    }
}

extension EditorTests {
    @MainActor
    func testLargeImageScalesInsideTextColumnWithoutChangingOriginalFile() async throws {
        let image = NSImage(size: NSSize(width: 1400, height: 700), flipped: false) { frame in
            NSColor.red.setFill()
            frame.fill()
            return true
        }
        let bytes = try XCTUnwrap(image.tiffRepresentation)
        let wrapper = FileWrapper(regularFileWithContents: bytes)
        wrapper.preferredFilename = "wide.tiff"
        let file = NSTextAttachment(fileWrapper: wrapper)
        let editor = makeEditor()
        editor.display(NSAttributedString(attachment: file), modified: Date())
        let storage = try XCTUnwrap(editor.textView.textStorage)
        let attachment = try XCTUnwrap(storage.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
        let container = try XCTUnwrap(editor.textView.textContainer)
        let cell = try XCTUnwrap(attachment.attachmentCell)
        for width in [210, 360, 750] {
            let line = NSRect(x: 0, y: 0, width: width, height: 24)
            let bounds = cell.cellFrame(for: container, proposedLineFragment: line, glyphPosition: .zero, characterIndex: 0)
            XCTAssertLessThanOrEqual(bounds.width, line.width)
            XCTAssertGreaterThan(bounds.width, 120)
            XCTAssertEqual(bounds.width, bounds.height * 2, accuracy: 2)
        }
        XCTAssertEqual(attachment.fileWrapper?.regularFileContents, bytes)
    }
}
