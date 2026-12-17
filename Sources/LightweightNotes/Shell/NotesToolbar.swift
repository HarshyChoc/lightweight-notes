import AppKit

extension NSToolbarItem.Identifier {
    static let addFolder = Self("AddFolder")
    static let folderHeading = Self("FolderHeading")
    static let listOptions = Self("ListOptions")
    static let editorDivider = Self("EditorDivider")
    static let compose = Self("Compose")
    static let format = Self("Format")
    static let checklist = Self("Checklist")
    static let table = Self("Table")
    static let attachment = Self("Attachment")
    static let writing = Self("Writing")
    static let shareNote = Self("ShareNote")
    static let moreNote = Self("MoreNote")
    static let notesSearch = Self("SearchNotes")
    static let trashNote = Self("TrashNote")
    static let lockNote = Self("LockNote")
    static let pinNote = Self("PinNote")
}

final class FolderTitle: NSView {
    private let title = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 126, height: 33))
        title.font = .systemFont(ofSize: 13, weight: .bold)
        title.lineBreakMode = .byTruncatingTail
        count.font = .systemFont(ofSize: 11)
        count.textColor = .secondaryLabelColor
        count.lineBreakMode = .byTruncatingTail
        addSubview(title)
        addSubview(count)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: 126, height: 33) }
    override func layout() {
        super.layout()
        title.frame = NSRect(x: 12, y: 15, width: bounds.width - 12, height: 17)
        count.frame = NSRect(x: 12, y: 1, width: bounds.width - 12, height: 15)
    }
    func update(title name: String, count number: Int) {
        title.stringValue = name
        count.stringValue = number == 1 ? "1 note" : "\(number) notes"
        toolTip = name
    }
}

extension NotesViewController: NSToolbarDelegate, NSSearchFieldDelegate, NSMenuDelegate {
    func installToolbar(on window: NSWindow) {
        search.searchField.delegate = self
        search.searchField.placeholderString = "Search"
        search.searchField.sendsSearchStringImmediately = true
        search.preferredWidthForSearchField = 230
        search.label = "Search"
        search.paletteLabel = "Search"
        search.toolTip = "Search Notes (⌥⌘F)"
        search.visibilityPriority = .high
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window.toolbar = toolbar
        updateToolbar()
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .addFolder, .toggleSidebar, .sidebarTrackingSeparator,
         .folderHeading, .flexibleSpace, .listOptions, .editorDivider,
         .compose, .space, .format, .checklist, .table, .attachment, .writing, .flexibleSpace,
         .shareNote, .moreNote, .space, .notesSearch]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.trashNote, .pinNote, .lockNote]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if id == .editorDivider {
            return NSTrackingSeparatorToolbarItem(identifier: id, splitView: splitView, dividerIndex: 1)
        }
        if id == .notesSearch { return search }
        let item: NSToolbarItem
        if id == .listOptions || id == .moreNote {
            let options = NSMenuToolbarItem(itemIdentifier: id)
            options.menu = NSMenu(title: id.rawValue)
            options.menu.delegate = self
            options.showsIndicator = false
            item = options
        } else {
            item = NSToolbarItem(itemIdentifier: id)
        }
        func configure(_ label: String, _ symbol: String, _ action: Selector? = nil, owner: AnyObject? = nil) {
            item.label = label
            item.paletteLabel = label
            item.toolTip = label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            if let action {
                item.target = owner ?? self
                item.action = action
            }
            item.autovalidates = false
        }
        switch id {
        case .addFolder:
            configure("New Folder", "folder.badge.plus", #selector(newFolder(_:)))
        case .folderHeading:
            item.label = "Folder"
            item.paletteLabel = "Folder"
            item.view = flag ? folderTitle : FolderTitle()
            item.isBordered = false
        case .listOptions:
            configure("Folder Actions", "ellipsis")
        case .compose:
            configure("New Note", "square.and.pencil", #selector(newNote(_:)))
            item.visibilityPriority = .high
            item.toolTip = "New Note (⌘N)"
        case .format:
            configure("Format", "textformat", #selector(NoteEditorController.showFormatting(_:)), owner: editor)
        case .checklist:
            configure("Checklist", "checklist", #selector(NoteEditorController.toggleChecklist(_:)), owner: editor)
        case .table:
            configure("Table", "tablecells", #selector(NoteEditorController.insertTable(_:)), owner: editor)
        case .attachment:
            configure("Attach File", "paperclip", #selector(NoteEditorController.addAttachment(_:)), owner: editor)
        case .writing:
            configure("Writing Tools", "apple.writing.tools", #selector(NoteEditorController.writingTools(_:)), owner: editor)
            if item.image == nil { item.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: item.label) }
            item.visibilityPriority = .low
        case .shareNote:
            configure("Share", "square.and.arrow.up", #selector(shareNote(_:)))
        case .moreNote:
            configure("Note Actions", "ellipsis")
        case .trashNote:
            configure("Delete Note", "trash", #selector(deleteNote(_:)))
        case .lockNote:
            configure("Lock Note", "lock", #selector(toggleLock(_:)))
        case .pinNote:
            configure("Pin Note", "pin", #selector(pinNote(_:)))
        default: return nil
        }
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let source = menu.title == NSToolbarItem.Identifier.listOptions.rawValue ? listMenu() : noteMenu()
        menu.removeAllItems()
        for item in source.items {
            source.removeItem(item)
            menu.addItem(item)
        }
    }

    func updateToolbar() {
        let selected = library.selectedNote
        for item in toolbar.items {
            switch item.itemIdentifier {
            case .format, .checklist, .table, .attachment, .writing: item.isEnabled = editable && !gallery
            case .shareNote: item.isEnabled = selected?.isLocked == false
            case .moreNote, .trashNote: item.isEnabled = selected != nil
            case .pinNote, .lockNote: item.isEnabled = selected?.isDeleted == false
            default: break
            }
        }
    }

    @objc func focusSearch(_ sender: Any?) {
        if library.scope != .all { library.selectScope(.all, preservingSelection: true) }
        if splitViewItems[1].isCollapsed { toggleNoteList(nil) }
        if !toolbar.itemIdentifiers.contains(.notesSearch) {
            toolbar.insertItem(withItemIdentifier: .notesSearch, at: toolbar.items.count)
        }
        if !toolbar.isVisible { toolbar.isVisible = true }
        search.beginSearchInteraction()
        search.searchField.selectText(nil)
    }

    func controlTextDidChange(_ obj: Notification) {
        library.searchText = search.searchField.stringValue
    }

    func searchFieldDidStartSearching(_ sender: NSSearchField) {
        let query = sender.stringValue
        if library.scope != .all { library.selectScope(.all, preservingSelection: true) }
        library.searchText = query
    }

    func searchFieldDidEndSearching(_ sender: NSSearchField) {
        if sender.stringValue.isEmpty && !library.searchText.isEmpty { library.searchText = "" }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.moveDown(_:)) {
            focusList(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)), library.selectedNoteID != nil {
            openSelection(nil)
            return true
        }
        return false
    }
}
