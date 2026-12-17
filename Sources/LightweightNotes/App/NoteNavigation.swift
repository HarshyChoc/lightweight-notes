import AppKit

/// Keep note identifiers, never titles or bodies. Looking up titles only when
/// the menu opens also reflects edits, deletion and locking immediately.
struct NoteHistory {
    private var visits: [UUID] = []
    private var position = -1
    private(set) var recent: [UUID] = []
    var current: UUID? { visits.indices.contains(position) ? visits[position] : nil }

    mutating func visit(_ id: UUID?) {
        guard let id, id != current else { return }
        visits.removeSubrange((position + 1)..<visits.endIndex)
        visits.append(id)
        if visits.count > 100 { visits.removeFirst() }
        position = visits.count - 1
        remember(id)
    }

    private mutating func remember(_ id: UUID) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        if recent.count > 12 { recent.removeLast() }
    }

    func destination(by step: Int, available: Set<UUID>) -> Int? {
        guard abs(step) == 1 else { return nil }
        var next = position + step
        while visits.indices.contains(next) {
            if available.contains(visits[next]), visits[next] != current { return next }
            next += step
        }
        return nil
    }

    mutating func go(by step: Int, available: Set<UUID>) -> UUID? {
        guard let destination = destination(by: step, available: available) else { return nil }
        position = destination
        remember(visits[position])
        return current
    }
}

extension AppDelegate {
    func connectNavigation() {
        let library = notes.library
        notes.editor.linkableNotes = { [weak library] in
            guard let library else { return [] }
            return library.notes.filter { !$0.isDeleted && !$0.isLocked && $0.id != library.selectedNoteID }
                .sorted { $0.modifiedAt > $1.modifiedAt }
        }
        notes.editor.openLinkedNote = { [weak self] id in self?.openNote(id) }
        notes.onSelectionChanged = { [weak self] id in
            guard let self, !navigating, notes.library.selectedNote?.isDeleted == false else { return }
            history.visit(id)
        }
        if library.selectedNote?.isDeleted == false { history.visit(library.selectedNoteID) }
    }

    func openNote(_ id: UUID) {
        if !isShowing { showPanel(nil) }
        guard panel.attachedSheet == nil else { return }
        let library = notes.library
        guard let note = library.notes.first(where: { $0.id == id && !$0.isDeleted }) else {
            notes.presentProblem("This note has been deleted or isn’t in this library.")
            return
        }
        navigating = true
        defer { navigating = false }
        notes.search.endSearchInteraction()
        if !library.searchText.isEmpty { library.searchText = "" }
        if !library.visibleNotes.contains(where: { $0.id == id }) {
            notes.select(.folder(note.folderID))
        }
        notes.showList(nil)
        notes.collapsedGroups.removeAll()
        library.selectNote(id)
        notes.refresh()
        history.visit(id)
        notes.focusEditor()
    }

    var availableNoteIDs: Set<UUID> { Set(notes.library.notes.lazy.filter { !$0.isDeleted }.map(\.id)) }

    @objc func back(_ sender: Any?) { navigate(-1) }
    @objc func forward(_ sender: Any?) { navigate(1) }

    private func navigate(_ step: Int) {
        guard panel.attachedSheet == nil else { return }
        let ids = availableNoteIDs
        if let id = history.go(by: step, available: ids) { openNote(id) }
    }

    func populateRecent(_ menu: NSMenu) {
        menu.removeAllItems()
        for id in history.recent {
            guard let note = notes.library.notes.first(where: { $0.id == id && !$0.isDeleted }) else { continue }
            let item = menu.command(String(note.title.prefix(64)), #selector(revisit(_:)), self)
            item.representedObject = id
            item.state = notes.library.selectedNoteID == id ? .on : .off
            if note.isLocked { item.image = NSImage(systemSymbolName: "lock", accessibilityDescription: nil) }
        }
        if menu.items.isEmpty { menu.addItem(withTitle: "No Recent Notes", action: nil, keyEquivalent: "") }
    }

    @objc private func revisit(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { openNote(id) }
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(back(_:)): return history.destination(by: -1, available: availableNoteIDs) != nil
        case #selector(forward(_:)): return history.destination(by: 1, available: availableNoteIDs) != nil
        default: return true
        }
    }
}
