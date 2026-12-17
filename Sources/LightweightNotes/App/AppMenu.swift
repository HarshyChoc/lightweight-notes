import AppKit

@MainActor extension NSMenu {
    func section(_ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = menu
        addItem(parent)
        return menu
    }

    @discardableResult
    func command(_ title: String, _ action: Selector, _ target: AnyObject? = nil,
                 _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        item.keyEquivalentModifierMask = modifiers
        addItem(item)
        return item
    }
}

extension AppDelegate {
    func makeMainMenu() -> NSMenu {
        typealias Shell = NotesViewController
        typealias Edit = NoteEditorController
        let shifted: NSEvent.ModifierFlags = [.shift, .command]
        let option: NSEvent.ModifierFlags = [.option, .command]
        let editor = notes.editor
        let bar = NSMenu()
        let app = bar.section("Lightweight Notes")
        app.command("About Lightweight Notes", #selector(about(_:)), self)
        app.addItem(.separator())
        NSApp.servicesMenu = app.section("Services")
        app.addItem(.separator())
        app.command("Hide Lightweight Notes", #selector(hidePanel(_:)), self, "h")
        app.command("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), NSApp, "h", option)
        app.command("Show All", #selector(NSApplication.unhideAllApplications(_:)), NSApp)
        app.addItem(.separator())
        app.command("Quit Lightweight Notes", #selector(NSApplication.terminate(_:)), NSApp, "q")

        let file = bar.section("File")
        file.command("New Note", #selector(captureNote(_:)), self, "n")
        file.command("New Quick Note", #selector(quickNote(_:)), self, "n", option)
        file.command("New Folder…", #selector(Shell.newFolder(_:)), notes, "n", shifted)
        file.command("New Smart Folder…", #selector(Shell.newSmartFolder(_:)), notes)
        file.command("Duplicate Note", #selector(Shell.duplicateNote(_:)), notes, "d")
        file.command("Close", #selector(hidePanel(_:)), self, "w")
        file.addItem(.separator())
        file.command("Pin Note", #selector(Shell.pinNote(_:)), notes)
        file.command("Lock Note", #selector(Shell.toggleLock(_:)), notes)
        file.command("Remove Lock", #selector(Shell.removeLock(_:)), notes)
        file.command("Move Note…", #selector(Shell.moveNote(_:)), notes)
        file.command("Delete Note", #selector(Shell.deleteNote(_:)), notes)
        file.command("Recover Note", #selector(Shell.restoreNote(_:)), notes)
        file.command("Empty Recently Deleted…", #selector(Shell.emptyTrash(_:)), notes)
        file.addItem(.separator())
        file.command("Import to Notes…", #selector(Shell.importNotes(_:)), notes)
        file.command("Export as Markdown…", #selector(Shell.exportNote(_:)), notes)
        file.command("Export as PDF…", #selector(Shell.exportPDF(_:)), notes)
        file.command("Share Note…", #selector(Shell.shareNote(_:)), notes)
        file.addItem(.separator())
        file.command("Print…", #selector(Shell.printNote(_:)), notes, "p")

        let edit = bar.section("Edit")
        edit.command("Undo", Selector(("undo:")), nil, "z")
        edit.command("Redo", Selector(("redo:")), nil, "z", shifted)
        edit.command("Undo Delete", #selector(Shell.undoDelete(_:)), notes)
        edit.addItem(.separator())
        edit.command("Cut", #selector(NSText.cut(_:)), nil, "x")
        edit.command("Copy", #selector(NSText.copy(_:)), nil, "c")
        edit.command("Paste", #selector(NSText.paste(_:)), nil, "v")
        edit.command("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), nil, "v", [.shift, .option, .command])
        edit.command("Select All", #selector(NSText.selectAll(_:)), nil, "a")
        edit.addItem(.separator())
        edit.command("Add Link…", #selector(Edit.addLink(_:)), editor, "k")
        edit.command("Link to Note…", #selector(Edit.linkToNote(_:)), editor, "k", shifted)
        edit.command("Attach File…", #selector(Edit.addAttachment(_:)), editor, "a", shifted)
        edit.command("Writing Tools", #selector(Edit.writingTools(_:)), editor)
        edit.addItem(.separator())
        edit.command("Find in Note…", #selector(Edit.findInNote(_:)), editor, "f")
        edit.command("Search Notes", #selector(Shell.focusSearch(_:)), notes, "f", option)
        let spell = edit.section("Spelling and Grammar")
        spell.command("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:)))
        spell.command("Correct Spelling Automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)))

        let format = bar.section("Format")
        format.command("Title", #selector(Edit.titleStyle(_:)), editor, "t", shifted)
        format.command("Heading", #selector(Edit.headingStyle(_:)), editor, "h", shifted)
        format.command("Subheading", #selector(Edit.subheadingStyle(_:)), editor, "j", shifted)
        format.command("Body", #selector(Edit.bodyStyle(_:)), editor, "b", shifted)
        format.command("Monostyled", #selector(Edit.monospacedStyle(_:)), editor, "m", shifted)
        format.addItem(.separator())
        format.command("Bulleted List", #selector(Edit.bulletList(_:)), editor, "7", shifted)
        format.command("Dashed List", #selector(Edit.dashList(_:)), editor, "8", shifted)
        format.command("Numbered List", #selector(Edit.numberedList(_:)), editor, "9", shifted)
        format.command("Block Quote", #selector(Edit.blockQuote(_:)), editor, "'")
        format.addItem(.separator())
        format.command("Checklist", #selector(Edit.toggleChecklist(_:)), editor, "l", shifted)
        format.command("Mark as Checked or Unchecked", #selector(Edit.toggleChecked(_:)), editor, "u", shifted)
        let checklist = format.section("More Checklist Options")
        checklist.command("Check All", #selector(Edit.checkAll(_:)), editor)
        checklist.command("Uncheck All", #selector(Edit.uncheckAll(_:)), editor)
        checklist.command("Move Checked to Bottom", #selector(Edit.moveCheckedToBottom(_:)), editor)
        checklist.command("Delete Checked", #selector(Edit.deleteChecked(_:)), editor)
        format.command("Table", #selector(Edit.insertTable(_:)), editor, "t", option)
        format.command("Convert to Text", #selector(Edit.convertTableToText(_:)), editor)
        let math = format.section("Math Results")
        math.command("Insert Results", #selector(Edit.insertMathResults(_:)), editor)
        math.command("Suggest Results", #selector(Edit.suggestMathResults(_:)), editor)
        math.command("Off", #selector(Edit.disableMathResults(_:)), editor)
        math.addItem(.separator())
        math.command("Calculate Result", #selector(Edit.calculateResult(_:)), editor)
        format.addItem(.separator())
        let font = format.section("Font")
        font.command("Show Fonts", #selector(NSFontManager.orderFrontFontPanel(_:)), NSFontManager.shared, "t")
        font.command("Bold", #selector(Edit.toggleBold(_:)), editor, "b")
        font.command("Italic", #selector(Edit.toggleItalic(_:)), editor, "i")
        font.command("Underline", #selector(Edit.toggleUnderline(_:)), editor, "u")
        font.command("Strikethrough", #selector(Edit.toggleStrikethrough(_:)), editor)
        font.command("Highlight", #selector(Edit.toggleHighlight(_:)), editor)
        let alignment = format.section("Text")
        alignment.command("Align Left", #selector(NSText.alignLeft(_:)))
        alignment.command("Center", #selector(NSText.alignCenter(_:)))
        alignment.command("Align Right", #selector(NSText.alignRight(_:)))
        alignment.command("Justify", #selector(NSTextView.alignJustified(_:)))
        format.command("Increase Indentation", #selector(Edit.indent(_:)), editor, "]")
        format.command("Decrease Indentation", #selector(Edit.outdent(_:)), editor, "[")
        format.command("Move Item Up", #selector(Edit.moveItemUp(_:)), editor, "\u{F700}", [.command, .control])
        format.command("Move Item Down", #selector(Edit.moveItemDown(_:)), editor, "\u{F701}", [.command, .control])

        let view = bar.section("View")
        view.command("As List", #selector(Shell.showList(_:)), notes, "1")
        view.command("As Gallery", #selector(Shell.showGallery(_:)), notes, "2")
        view.command("Show Attachments", #selector(attachments(_:)), self, "3")
        view.addItem(.separator())
        view.command("Toggle Folders", #selector(Shell.toggleSidebar(_:)), notes, "s", [.control, .command])
        view.command("Toggle Notes List", #selector(Shell.toggleNoteList(_:)), notes)
        view.command("Select Notes List", #selector(Shell.focusList(_:)), notes, "\r")
        view.addItem(.separator())
        view.command("Back", #selector(back(_:)), self, "[", option)
        view.command("Forward", #selector(forward(_:)), self, "]", option)
        recentMenu = view.section("Recent Notes")
        recentMenu?.delegate = self
        view.command("Previous Note", #selector(Shell.previousNote(_:)), notes)
        view.command("Next Note", #selector(Shell.nextNote(_:)), notes)
        view.addItem(.separator())
        view.command("Zoom In", #selector(zoomIn(_:)), self, ".", shifted)
        view.command("Zoom Out", #selector(zoomOut(_:)), self, ",", shifted)
        view.command("Actual Size", #selector(actualSize(_:)), self, "0", shifted)
        view.addItem(.separator())
        view.command("Customize Toolbar…", #selector(NSWindow.runToolbarCustomizationPalette(_:)), panel)
        let window = bar.section("Window")
        window.command("Minimize", #selector(NSWindow.performMiniaturize(_:)), panel, "m")
        window.command("Zoom", #selector(NSWindow.performZoom(_:)), panel)
        window.command("Notes", #selector(showPanel(_:)), self, "0")
        NSApp.windowsMenu = window
        return bar
    }

    @objc private func about(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Lightweight Notes"
        alert.informativeText = """
            Press Option and Command together, then release to show or hide your notes. The panel stays above apps in full screen.

            Notes are saved locally on this Mac. You can turn on Open at Login from the notes icon in the menu bar.
            """
        showPanel(nil)
        alert.beginSheetModal(for: panel)
    }

    @objc private func zoomIn(_ sender: Any?) { setZoom(notes.editor.scrollView.magnification + 0.1) }
    @objc private func zoomOut(_ sender: Any?) { setZoom(notes.editor.scrollView.magnification - 0.1) }
    @objc private func actualSize(_ sender: Any?) { setZoom(1) }

    private func setZoom(_ value: CGFloat) {
        let scroll = notes.editor.scrollView
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.6
        scroll.maxMagnification = 3
        scroll.magnification = min(3, max(0.6, value))
    }
}
