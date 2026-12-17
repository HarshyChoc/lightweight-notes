import AppKit

extension NotesViewController {
    var selectedFolder: NoteFolder? {
        guard case .folder(let id) = library.scope else { return nil }
        return library.folders.first { $0.id == id }
    }

    @objc func newNote(_ sender: Any?) {
        if gallery { showList(nil) }
        search.endSearchInteraction()
        // Repeated ⌘N should keep the current empty draft. A pinned note,
        // password-protected note or attachment-only note is intentional.
        if let note = library.selectedNote, editable, !note.isPinned, !note.isProtected,
           !note.hasAttachments, note.plainText.isEmpty, library.searchText.isEmpty,
           library.scope == .folder(note.folderID) || (library.scope == .all && note.folderID == NoteFolder.defaultID) {
            focusEditor()
            return
        }
        library.createNote()
        focusEditor()
    }

    @objc func duplicateNote(_ sender: Any?) {
        guard editable, let id = library.selectedNoteID else { return }
        library.duplicateNote(id)
        openSelection(nil)
    }

    @objc func deleteNote(_ sender: Any?) {
        guard let note = library.selectedNote else { return }
        if note.isDeleted {
            confirm("Permanently delete “\(note.title)”?", detail: "This action cannot be undone.") { [weak self] in
                self?.library.permanentlyDeleteNote(note.id)
            }
        } else {
            library.deleteNote(note.id)
        }
    }

    @objc func undoDelete(_ sender: Any?) { library.undoDelete() }
    @objc func restoreNote(_ sender: Any?) {
        if let note = library.selectedNote, note.isDeleted { library.restoreNote(note.id) }
    }

    @objc func emptyTrash(_ sender: Any?) {
        guard library.count(in: .trash) > 0 else { return }
        confirm("Delete all recently deleted notes?", detail: "This action cannot be undone.", button: "Delete All") { [weak self] in
            self?.library.emptyTrash()
        }
    }

    @objc func pinNote(_ sender: Any?) {
        if let id = library.selectedNoteID {
            collapsedGroups.remove("Pinned")
            library.togglePin(id)
        }
    }

    @objc func moveNote(_ sender: Any?) {
        guard let id = library.selectedNoteID else { return }
        if let destination = (sender as? NSMenuItem)?.representedObject as? UUID {
            library.moveNote(id, to: destination)
        } else {
            let menu = moveMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 32, y: listPane.view.bounds.maxY / 2), in: listPane.view)
        }
    }

    @objc func toggleLock(_ sender: Any?) {
        guard let note = library.selectedNote else { return }
        if note.isLocked {
            ask("View Note", detail: "Enter the password for this note.", fields: ["Password"], secure: true, button: "View Note") { [weak self] fields in
                guard let self else { return }
                do {
                    try library.unlockNote(note.id, password: fields[0])
                    focusEditor()
                } catch { presentProblem(error.localizedDescription) }
            }
        } else if note.isProtected {
            library.lockNote(note.id)
        } else if editable {
            ask("Lock Note", detail: "This password is specific to this note. If you forget it, the contents can’t be recovered.",
                fields: ["Password", "Verify Password"], secure: true, button: "Lock Note") { [weak self] fields in
                guard let self else { return }
                guard fields[0] == fields[1] else { return presentProblem("The passwords don’t match.") }
                do { try library.protectNote(note.id, password: fields[0]) }
                catch { presentProblem(error.localizedDescription) }
            }
        }
    }

    @objc func removeLock(_ sender: Any?) {
        guard let id = library.selectedNoteID else { return }
        do { try library.removeProtection(id) }
        catch { presentProblem(error.localizedDescription) }
    }

    @objc func newFolder(_ sender: Any?) {
        let parentID = (sender as? NSMenuItem)?.representedObject as? UUID
        ask(parentID == nil ? "New Folder" : "New Subfolder", fields: ["Folder Name"], button: "OK") { [weak self] fields in
            guard let self else { return }
            if let parentID { collapsedFolders.remove(parentID) }
            if splitViewItems[0].isCollapsed { splitViewItems[0].isCollapsed = false }
            library.createFolder(named: fields[0], parentID: parentID)
        }
    }

    @objc func newSmartFolder(_ sender: Any?) {
        ask("New Smart Folder", detail: "Show notes matching all search terms. Include #tags to filter by tag.",
            fields: ["Folder Name", "Search Terms"], button: "OK") { [weak self] fields in
            self?.library.createFolder(named: fields[0], smartQuery: fields[1])
        }
    }

    @objc func renameFolder(_ sender: Any?) {
        guard let folder = selectedFolder, !folder.isBuiltIn else { return }
        ask("Rename Folder", fields: ["Folder Name"], initial: folder.name, button: "OK") { [weak self] fields in
            self?.library.renameFolder(folder.id, to: fields[0])
        }
    }

    @objc func deleteFolder(_ sender: Any?) {
        guard let folder = selectedFolder, !folder.isBuiltIn else { return }
        let detail = folder.isSmart ? "The notes will remain in their original folders." :
            "Notes in this folder and its subfolders will be moved to Recently Deleted for 30 days."
        confirm("Delete “\(folder.name)”?", detail: detail) { [weak self] in self?.library.deleteFolder(folder.id) }
    }

    @objc func nextNote(_ sender: Any?) { navigate(1) }
    @objc func previousNote(_ sender: Any?) { navigate(-1) }
    private func navigate(_ direction: Int) {
        let notes = listRows.compactMap(\.note)
        guard let index = notes.firstIndex(where: { $0.id == library.selectedNoteID }),
              notes.indices.contains(index + direction) else { return }
        library.selectNote(notes[index + direction].id)
    }

    @objc func focusList(_ sender: Any?) {
        if splitViewItems[1].isCollapsed { toggleNoteList(nil) }
        view.window?.makeFirstResponder(gallery ? grid : list)
    }

    @objc func toggleNoteList(_ sender: Any?) {
        if gallery { showList(nil) }
        let item = splitViewItems[1]
        item.isCollapsed.toggle()
        for tool in toolbar.items where tool.itemIdentifier == .folderHeading || tool.itemIdentifier == .listOptions {
            tool.isHidden = item.isCollapsed
        }
        if item.isCollapsed { focusEditor() }
    }

    @objc func showList(_ sender: Any?) {
        if gallery {
            gallery = false
            grid.enclosingScrollView?.isHidden = true
            grid.display([], selected: nil, folders: [])
            list.enclosingScrollView?.isHidden = false
            splitViewItems[2].isCollapsed = false
            splitViewItems[1].maximumThickness = 510
            view.layoutSubtreeIfNeeded()
            let listStart = listPane.view.convert(listPane.view.bounds, to: splitView).minX
            splitView.setPosition(listStart + listWidth, ofDividerAt: 1)
            refresh()
            focusList(nil)
        }
        if splitViewItems[1].isCollapsed { toggleNoteList(nil) }
    }

    @objc func showGallery(_ sender: Any?) {
        if gallery { return }
        if splitViewItems[1].isCollapsed { toggleNoteList(nil) }
        listWidth = listPane.view.bounds.width
        gallery = true
        list.enclosingScrollView?.isHidden = true
        grid.enclosingScrollView?.isHidden = false
        splitViewItems[1].maximumThickness = NSSplitViewItem.unspecifiedDimension
        splitViewItems[2].isCollapsed = true
        view.layoutSubtreeIfNeeded()
        refresh()
        focusList(nil)
    }

    @objc func toggleSort(_ sender: Any?) {
        if let raw = (sender as? NSMenuItem)?.representedObject as? String, let order = NoteSortOrder(rawValue: raw) {
            library.sortOrder = order
            library.ascending = order == .title
        } else { library.ascending.toggle() }
    }

    @objc func toggleGroups(_ sender: Any?) { showDates.toggle(); refresh() }
    @objc func togglePreviews(_ sender: Any?) { showPreviews.toggle(); refresh() }

    private func ask(_ title: String, detail: String = "", fields: [String], initial: String = "",
                     secure: Bool = false, button: String, completion: @escaping ([String]) -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let height = CGFloat(fields.count) * 32
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 286, height: height))
        var inputs: [NSTextField] = []
        for (index, placeholder) in fields.enumerated() {
            let frame = NSRect(x: 0, y: height - 28 - 32 * CGFloat(index), width: 286, height: 24)
            let field = secure ? NSSecureTextField(frame: frame) : NSTextField(frame: frame)
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
            if index == 0 { field.stringValue = initial }
            inputs.last?.nextKeyView = field
            accessory.addSubview(field)
            inputs.append(field)
        }
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = inputs.first
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let values = inputs.map(\.stringValue)
            if values.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                self?.presentProblem("Please fill in all fields.")
            } else { completion(values) }
        }
        inputs.first?.selectText(nil)
    }

    private func confirm(_ title: String, detail: String, button: String = "Delete", completion: @escaping () -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let destructive = alert.addButton(withTitle: button)
        destructive.hasDestructiveAction = true
        destructive.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { completion() }
        }
    }
}
