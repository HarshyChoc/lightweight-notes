import AppKit

extension NotesViewController: NSMenuItemValidation {
    @discardableResult
    private func action(_ title: String, _ selector: Selector, in menu: NSMenu,
                        symbol: String? = nil, value: Any? = nil, checked: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.representedObject = value
        item.state = checked ? .on : .off
        menu.addItem(item)
        return item
    }

    func folderMenu(hasSelection: Bool) -> NSMenu {
        let menu = NSMenu()
        action("New Folder…", #selector(newFolder(_:)), in: menu, symbol: "folder.badge.plus")
        action("New Smart Folder…", #selector(newSmartFolder(_:)), in: menu, symbol: "folder.badge.gearshape")
        if hasSelection, let folder = selectedFolder {
            if !folder.isSmart && !folder.isQuick {
                action("New Subfolder…", #selector(newFolder(_:)), in: menu, value: folder.id)
            }
            if !folder.isBuiltIn {
                menu.addItem(.separator())
                action("Rename Folder…", #selector(renameFolder(_:)), in: menu)
                action("Delete Folder…", #selector(deleteFolder(_:)), in: menu, symbol: "trash")
            }
        }
        if hasSelection, library.scope == .trash {
            menu.addItem(.separator())
            action("Delete All…", #selector(emptyTrash(_:)), in: menu, symbol: "trash")
        }
        return menu
    }

    func listMenu() -> NSMenu {
        let menu = NSMenu()
        action("as List", #selector(showList(_:)), in: menu, symbol: "list.bullet", checked: !gallery)
        action("as Gallery", #selector(showGallery(_:)), in: menu, symbol: "square.grid.2x2", checked: gallery)
        menu.addItem(.separator())
        let sort = NSMenu()
        for order in NoteSortOrder.allCases {
            action(order.rawValue, #selector(toggleSort(_:)), in: sort, value: order.rawValue, checked: library.sortOrder == order)
        }
        sort.addItem(.separator())
        action(library.ascending ? "Sort Descending" : "Sort Ascending", #selector(toggleSort(_:)), in: sort)
        let sortItem = NSMenuItem()
        sortItem.title = "Sort By"
        sortItem.submenu = sort
        menu.addItem(sortItem)
        action("Group by Date", #selector(toggleGroups(_:)), in: menu, checked: showDates)
        action("Show Note Preview", #selector(togglePreviews(_:)), in: menu, checked: showPreviews)
        if selectedFolder?.isBuiltIn == false {
            menu.addItem(.separator())
            action("Rename Folder…", #selector(renameFolder(_:)), in: menu)
            action("Delete Folder…", #selector(deleteFolder(_:)), in: menu, symbol: "trash")
        }
        if library.scope == .trash {
            menu.addItem(.separator())
            action("Delete All…", #selector(emptyTrash(_:)), in: menu, symbol: "trash")
        }
        return menu
    }

    func moveMenu() -> NSMenu {
        let menu = NSMenu()
        func visit(_ parentID: UUID?, level: Int) {
            for folder in library.folders where folder.parentID == parentID && !folder.isSmart {
                let item = action(folder.name, #selector(moveNote(_:)), in: menu, symbol: "folder",
                                  value: folder.id, checked: library.selectedNote?.folderID == folder.id)
                item.indentationLevel = min(level, 15)
                visit(folder.id, level: level + 1)
            }
        }
        visit(nil, level: 0)
        return menu
    }

    func noteMenu() -> NSMenu {
        let menu = NSMenu()
        guard let note = library.selectedNote else { return menu }
        if note.isDeleted {
            action("Recover", #selector(restoreNote(_:)), in: menu, symbol: "arrow.uturn.backward")
        } else {
            action(note.isPinned ? "Unpin Note" : "Pin Note", #selector(pinNote(_:)), in: menu, symbol: note.isPinned ? "pin.slash" : "pin")
            action(note.isLocked ? "View Note…" : note.isProtected ? "Close Locked Note" : "Lock Note…",
                   #selector(toggleLock(_:)), in: menu, symbol: note.isLocked ? "lock.open" : "lock")
            if note.isProtected && !note.isLocked {
                action("Remove Lock", #selector(removeLock(_:)), in: menu, symbol: "lock.slash")
            }
            menu.addItem(.separator())
            let destination = NSMenuItem()
            destination.title = "Move to"
            destination.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            destination.submenu = moveMenu()
            menu.addItem(destination)
            action("Duplicate Note", #selector(duplicateNote(_:)), in: menu, symbol: "plus.square.on.square")
            action("Share Note…", #selector(shareNote(_:)), in: menu, symbol: "square.and.arrow.up")
            action("Export as PDF…", #selector(exportPDF(_:)), in: menu)
            action("Print…", #selector(printNote(_:)), in: menu, symbol: "printer")
        }
        menu.addItem(.separator())
        action(note.isDeleted ? "Delete Permanently…" : "Delete Note", #selector(deleteNote(_:)), in: menu, symbol: "trash")
        return menu
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let note = library.selectedNote
        switch item.action {
        case #selector(deleteNote(_:)):
            item.title = note?.isDeleted == true ? "Delete Permanently…" : "Delete Note"
            return note != nil
        case #selector(toggleLock(_:)):
            item.title = note?.isLocked == true ? "View Note…" : note?.isProtected == true ? "Close Locked Note" : "Lock Note…"
            return note?.isLocked == true || editable
        case #selector(removeLock(_:)): return note?.isProtected == true && editable
        case #selector(duplicateNote(_:)): return editable
        case #selector(moveNote(_:)): return note != nil
        case #selector(pinNote(_:)):
            item.title = note?.isPinned == true ? "Unpin Note" : "Pin Note"
            return note?.isDeleted == false
        case #selector(restoreNote(_:)): return note?.isDeleted == true
        case #selector(undoDelete(_:)): return library.canUndoDelete
        case #selector(emptyTrash(_:)): return library.count(in: .trash) > 0
        case #selector(renameFolder(_:)), #selector(deleteFolder(_:)): return selectedFolder?.isBuiltIn == false
        case #selector(shareNote(_:)), #selector(printNote(_:)), #selector(exportNote(_:)), #selector(exportPDF(_:)):
            return note?.isLocked == false
        case #selector(toggleNoteList(_:)):
            item.title = splitViewItems[1].isCollapsed ? "Show Notes List" : "Hide Notes List"
        case #selector(toggleSidebar(_:)):
            item.title = splitViewItems[0].isCollapsed ? "Show Folders" : "Hide Folders"
        case #selector(showList(_:)): item.state = gallery ? .off : .on
        case #selector(showGallery(_:)): item.state = gallery ? .on : .off
        default: break
        }
        return true
    }
}
