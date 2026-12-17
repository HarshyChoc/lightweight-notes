import AppKit

extension NotesViewController: NSTableViewDelegate, NSTableViewDataSource {
    private func sidebarRows() -> [FolderRow] {
        let children = Dictionary(grouping: library.folders, by: \.parentID)
        var rows: [FolderRow] = []
        func append(_ scope: NoteScope, _ symbol: String, depth: Int = 0,
                    hasChildren: Bool = false, collapsed: Bool = false) {
            rows.append(.folder(scope, scopeTitle(scope), symbol, library.count(in: scope),
                                depth, hasChildren, collapsed))
        }
        if library.folders.contains(where: \.isQuick) {
            append(.folder(NoteFolder.quickID), "note")
        }
        rows.append(.header("On My Mac"))
        append(.all, "folder")
        func visit(_ parent: UUID?, _ depth: Int) {
            for folder in children[parent] ?? [] where !folder.isQuick {
                let expanded = !collapsedFolders.contains(folder.id)
                append(.folder(folder.id), folder.isSmart ? "folder.badge.gearshape" : "folder",
                       depth: depth, hasChildren: children[folder.id] != nil, collapsed: !expanded)
                if expanded { visit(folder.id, depth + 1) }
            }
        }
        visit(nil, 0)
        if library.scope == .trash || library.count(in: .trash) > 0 { append(.trash, "trash") }
        let tags = library.tags
        if !tags.isEmpty {
            rows.append(.header("Tags"))
            for tag in tags { append(.tag(tag), "number") }
        }
        return rows
    }

    private func section(for note: Note, now: Date) -> String {
        if note.isPinned && !note.isDeleted { return "Pinned" }
        if !showDates || library.sortOrder == .title { return "Notes" }
        let calendar = Calendar.current
        let date = listDate(note)
        let day = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        switch calendar.dateComponents([.day], from: day, to: today).day ?? 0 {
        case ...0: return "Today"
        case 1: return "Yesterday"
        case 2...7: return "Previous 7 Days"
        case 8...30: return "Previous 30 Days"
        default:
            return calendar.isDate(date, equalTo: now, toGranularity: .year)
                ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.year())
        }
    }

    private func listDate(_ note: Note) -> Date {
        if library.sortOrder == .created { return note.createdAt }
        if let deleted = note.deletedAt { return deleted }
        return note.modifiedAt
    }

    private func rows(for notes: [Note]) -> [ListRow] {
        var rows = [ListRow]()
        let now = Date()
        var lastSection = ""
        let folderNames = Dictionary(uniqueKeysWithValues: library.folders.map { ($0.id, $0.name) })
        let displayFolder = library.scope == .all || !library.searchText.isEmpty ||
            library.tags.contains { library.scope == .tag($0) } ||
            library.folders.contains { library.scope == .folder($0.id) && $0.isSmart }
        for note in notes {
            let group = section(for: note, now: now)
            if group != lastSection {
                lastSection = group
                if group != "Notes" || rows.count > 0 {
                    rows.append(.section(group, collapsedGroups.contains(group)))
                }
            }
            if !collapsedGroups.contains(group) {
                rows.append(.note(note, displayFolder ? folderNames[note.folderID] : nil, showPreviews))
            }
        }
        return rows
    }

    func updateTables(_ notes: [Note]) {
        let side = sidebarRows()
        if side != folderRows {
            folderRows = side
            folders.reloadData()
        }
        let newRows = rows(for: notes)
        if newRows != listRows {
            let old = listRows
            listRows = newRows
            if old.count == newRows.count {
                let changed = IndexSet(old.indices.filter { old[$0] != newRows[$0] })
                list.noteHeightOfRows(withIndexesChanged: changed)
                list.reloadData(forRowIndexes: changed, columnIndexes: [0])
            } else { list.reloadData() }
        }
        let folderIndex = folderRows.firstIndex { $0.scope == library.scope }
        let listIndex = library.selectedNoteID.flatMap { id in listRows.firstIndex { $0.note?.id == id } }
        for (table, row) in [(folders, folderIndex), (list, listIndex)] {
            if let row, table.selectedRow != row {
                table.selectRowIndexes([row], byExtendingSelection: false)
                table.scrollRowToVisible(row)
            } else if row == nil && table.selectedRow >= 0 {
                table.deselectAll(nil)
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === folders ? folderRows.count : listRows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if tableView === folders { return 32 }
        guard listRows.indices.contains(row) else { return 50 }
        if case .note(_, let folder, _) = listRows[row] { return folder == nil ? 51 : 68 }
        return 50
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if tableView === folders { return folderRows.indices.contains(row) && folderRows[row].scope != nil }
        return listRows.indices.contains(row) && listRows[row].note != nil
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("LibraryRow")
        let view = tableView.makeView(withIdentifier: id, owner: nil) as? LibraryRowView ?? LibraryRowView()
        view.identifier = id
        view.isSidebar = tableView === folders
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("LibraryCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? LibraryCell ?? LibraryCell()
        cell.identifier = identifier
        if tableView === folders {
            guard folderRows.indices.contains(row) else { return nil }
            let entry = folderRows[row]
            cell.configure(folder: entry)
            if case .folder(let id)? = entry.scope {
                cell.onDisclosure = { [weak self] in
                    guard let self else { return }
                    if collapsedFolders.remove(id) == nil { collapsedFolders.insert(id) }
                    refresh()
                }
            }
        } else {
            guard listRows.indices.contains(row) else { return nil }
            let item = listRows[row]
            var date = ""
            if let note = item.note {
                let shown = listDate(note)
                date = Calendar.current.isDateInToday(shown) ? shown.formatted(date: .omitted, time: .shortened) :
                    shown.formatted(date: .numeric, time: .omitted)
            }
            let image = item.note.flatMap { thumbnail(for: $0, maximumSize: 96) }
            cell.configure(item: item, formattedDate: date, attachment: image)
            if case .section(let name, _) = item {
                cell.onDisclosure = { [weak self] in
                    guard let self else { return }
                    if collapsedGroups.remove(name) == nil { collapsedGroups.insert(name) }
                    refresh()
                }
            }
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !updating, let table = notification.object as? NSTableView else { return }
        let row = table.selectedRow
        if table === folders, folderRows.indices.contains(row), let scope = folderRows[row].scope {
            select(scope)
        } else if table === list, listRows.indices.contains(row), let note = listRows[row].note {
            library.selectNote(note.id)
        }
    }

    func tableView(_ tableView: NSTableView, rowActionsForRow row: Int,
                   edge: NSTableView.RowActionEdge) -> [NSTableViewRowAction] {
        guard tableView === list, listRows.indices.contains(row), let note = listRows[row].note else { return [] }
        if edge == .trailing {
            let action = NSTableViewRowAction(style: .destructive, title: "Delete") { [weak self] _, _ in
                self?.library.selectNote(note.id)
                self?.deleteNote(nil)
            }
            action.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")
            return [action]
        }
        let name = note.isDeleted ? "Recover" : note.isPinned ? "Unpin" : "Pin"
        let action = NSTableViewRowAction(style: .regular, title: name) { [weak self] _, _ in
            if note.isDeleted { self?.library.restoreNote(note.id) }
            else {
                self?.collapsedGroups.remove("Pinned")
                self?.library.togglePin(note.id)
            }
        }
        action.backgroundColor = .systemOrange
        let symbol = note.isDeleted ? "arrow.uturn.backward" : note.isPinned ? "pin.slash" : "pin"
        action.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
        return [action]
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        if tableView === list, let note = listRows[row].note, !note.isDeleted {
            item.setString(note.id.uuidString, forType: .noteID)
        } else if tableView === folders, case .folder(let id)? = folderRows[row].scope, id != NoteFolder.defaultID, id != NoteFolder.quickID {
            item.setString(id.uuidString, forType: .folderID)
        } else { return nil }
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        guard tableView === folders, folderRows.indices.contains(row), let scope = folderRows[row].scope else { return [] }
        let movingNote = info.draggingSource as? NSTableView === list || info.draggingSource as? NSCollectionView === grid
        let movingFolder = info.draggingSource as? NSTableView === folders
        guard movingNote || movingFolder else { return [] }
        switch scope {
        case .all where movingFolder, .trash where movingNote: break
        case .folder(let id):
            guard let folder = library.folders.first(where: { $0.id == id }), !folder.isSmart else { return [] }
            if movingFolder && folder.isQuick { return [] }
            if movingFolder, info.draggingPasteboard.string(forType: .folderID) == id.uuidString { return [] }
        default: return []
        }
        folders.setDropRow(row, dropOperation: .on)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard folderRows.indices.contains(row), let scope = folderRows[row].scope else { return false }
        let pb = info.draggingPasteboard
        if let raw = pb.string(forType: .noteID), let id = UUID(uuidString: raw) {
            if case .folder(let destination) = scope { library.moveNote(id, to: destination) }
            else if scope == .trash { library.deleteNote(id) }
            else { return false }
            return true
        }
        if let raw = pb.string(forType: .folderID), let id = UUID(uuidString: raw) {
            if case .folder(let destination) = scope {
                collapsedFolders.remove(destination)
                library.moveFolder(id, to: destination)
            } else if scope == .all { library.moveFolder(id, to: nil) }
            else { return false }
            return true
        }
        return false
    }
}
