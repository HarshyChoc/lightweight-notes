import AppKit

/// Owns selection and the three panes. Keep the editor instance alive between
/// keystrokes so edits don't disturb the insertion point or the undo manager.
@MainActor
final class NotesViewController: NSSplitViewController {
    let library: NotesLibrary
    let editor = NoteEditorController()
    let folders = LibraryTable(isSidebar: true)
    let list = LibraryTable(isSidebar: false)
    let grid = NotesGallery()
    let detail = NSViewController()
    let listPane = NSViewController()
    let sidebar = NSViewController()
    let search = NSSearchToolbarItem(itemIdentifier: .notesSearch)
    let folderTitle = FolderTitle()
    let toolbar = NSToolbar(identifier: "NotesToolbar2")
    let listMessage = NSTextField(labelWithString: "")
    private let message = NSTextField(labelWithString: "")
    private let messageAction = NSButton(title: "", target: nil, action: nil)
    private let placeholder = NSStackView()
    var folderRows: [FolderRow] = []
    var listRows: [ListRow] = []
    var collapsedFolders = Set<UUID>()
    var collapsedGroups = Set<String>()
    var showDates = true
    var showPreviews = true
    var gallery = false
    var listWidth: CGFloat = 279
    var updating = false
    var onSelectionChanged: ((UUID?) -> Void)?
    private var previousSelectionID: UUID?
    private var initialWidths: [NSLayoutConstraint] = []
    private var renderedID: UUID?
    private var renderedEditable = false
    private var renderedSearch = ""
    private var pendingError: String?
    private var visibleError: NSAlert?

    init(library: NotesLibrary) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        sidebar.view = folders.scroller()
        let left = NSSplitViewItem(sidebarWithViewController: sidebar)
        left.minimumThickness = 174
        left.maximumThickness = 380
        left.preferredThicknessFraction = 0.228
        left.holdingPriority = .init(255)
        left.collapseBehavior = .preferResizingSiblingsWithFixedSplitView

        let background = ListBackground()
        listPane.view = background
        background.fill(with: list.scroller())
        background.fill(with: grid.scroller(owner: self))
        listMessage.textColor = .secondaryLabelColor
        listMessage.font = .systemFont(ofSize: 15, weight: .semibold)
        background.centerSubview(listMessage)

        let middle = NSSplitViewItem(contentListWithViewController: listPane)
        middle.minimumThickness = 215
        middle.maximumThickness = 510
        middle.preferredThicknessFraction = 0.28
        middle.holdingPriority = .init(253)
        middle.canCollapse = true
        middle.canCollapseFromWindowResize = false
        middle.collapseBehavior = .preferResizingSiblingsWithFixedSplitView

        detail.view = EditorBackground()
        detail.addChild(editor)
        detail.view.fill(with: editor.view, respectTop: true)
        placeholder.orientation = .vertical
        placeholder.spacing = 12
        message.font = .systemFont(ofSize: 21, weight: .semibold)
        message.textColor = .tertiaryLabelColor
        messageAction.bezelStyle = .push
        messageAction.target = self
        placeholder.addArrangedSubview(message)
        placeholder.addArrangedSubview(messageAction)
        detail.view.centerSubview(placeholder)
        let right = NSSplitViewItem(viewController: detail)
        right.minimumThickness = 292
        right.collapseBehavior = .preferResizingSiblingsWithFixedSplitView

        [left, middle, right].forEach {
            $0.titlebarSeparatorStyle = .none
            addSplitViewItem($0)
        }
        // AppKit starts panes at their minimum thickness when the panel gets
        // sized after its content view is installed. Set the initial widths
        // just above each pane's holding priority and release them on show.
        let prefs = UserDefaults.standard
        let sidebarWidth = prefs.object(forKey: "NotesSidebarWidth") as? CGFloat ?? 220
        listWidth = prefs.object(forKey: "NotesListWidth") as? CGFloat ?? 279
        initialWidths = [sidebar.view.widthAnchor.constraint(equalToConstant: sidebarWidth),
                         listPane.view.widthAnchor.constraint(equalToConstant: listWidth)]
        initialWidths.forEach { $0.priority = .init(256) }
        NSLayoutConstraint.activate(initialWidths)
        [folders, list].forEach {
            $0.delegate = self
            $0.dataSource = self
            $0.owner = self
        }
        list.target = self
        list.doubleAction = #selector(openSelection(_:))
        folders.registerForDraggedTypes([.noteID, .folderID])
        list.setDraggingSourceOperationMask(.move, forLocal: true)
        folders.setDraggingSourceOperationMask(.move, forLocal: true)
        library.onChange = { [weak self] in self?.refresh() }
        library.onError = { [weak self] message in self?.presentProblem(message) }
        pendingError = library.lastError
        editor.onChange = { [weak self] content in
            guard let self, let id = renderedID, renderedEditable else { return }
            library.updateContent(content, for: id)
        }
        refresh()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if !initialWidths.isEmpty {
            view.layoutSubtreeIfNeeded()
            let positions = splitView.arrangedSubviews.prefix(2).map { $0.frame.maxX }
            NSLayoutConstraint.deactivate(initialWidths)
            initialWidths.removeAll()
            for (divider, position) in positions.enumerated() {
                splitView.setPosition(position, ofDividerAt: divider)
            }
        }
        if let error = pendingError { presentProblem(error) }
    }

    func focusEditor() {
        if let error = pendingError { presentProblem(error) }
        guard view.window?.attachedSheet == nil else { return }
        if gallery {
            view.window?.makeFirstResponder(grid)
        } else if renderedID != nil {
            editor.focus()
        } else if library.selectedNote?.isLocked == true {
            view.window?.makeFirstResponder(messageAction)
        } else {
            view.window?.makeFirstResponder(list)
        }
    }

    func invalidateRenderedNote() { renderedID = nil }

    func prepareToHide() {
        editor.formattingPopover.close()
        let prefs = UserDefaults.standard
        if !splitViewItems[0].isCollapsed { prefs.set(sidebar.view.bounds.width, forKey: "NotesSidebarWidth") }
        if !gallery && !splitViewItems[1].isCollapsed {
            prefs.set(listPane.view.bounds.width, forKey: "NotesListWidth")
        }
        library.lockAll()
        library.flush()
    }

    func presentProblem(_ text: String) {
        guard let window = view.window, window.isVisible, window.attachedSheet == nil else {
            if visibleError?.informativeText != text { pendingError = text }
            return
        }
        pendingError = nil
        let alert = NSAlert()
        alert.messageText = "Lightweight Notes"
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        visibleError = alert
        alert.beginSheetModal(for: window) { [weak self] _ in
            self?.visibleError = nil
            if let pending = self?.pendingError { self?.presentProblem(pending) }
        }
    }

    func refresh() {
        guard !updating else { return }
        updating = true
        defer { updating = false }
        let notes = library.visibleNotes
        let header = scopeTitle(library.scope)
        let searching = !library.searchText.isEmpty
        folderTitle.update(title: searching ? "Search Results" : header, count: notes.count)
        if search.searchField.stringValue != library.searchText {
            search.searchField.stringValue = library.searchText
        }
        updateTables(notes)
        if gallery { grid.display(notes, selected: library.selectedNoteID, folders: library.folders) }
        listMessage.stringValue = searching ? "No Results" : "No Notes"
        listMessage.isHidden = !notes.isEmpty
        let selected = library.selectedNote
        let locked = selected?.isLocked == true
        let unreadable = selected.map { !$0.isLocked && !library.isReadable($0.id) } ?? false
        let hidden = selected == nil || locked || unreadable
        placeholder.isHidden = !hidden
        editor.view.isHidden = hidden
        if hidden {
            message.stringValue = unreadable ? "Note Unavailable" : locked ? "This Note Is Locked" : (searching && notes.isEmpty ? "No Results" : "No Note Selected")
            messageAction.isHidden = !locked
            messageAction.title = "View Note"
            messageAction.action = #selector(toggleLock(_:))
            if renderedID != nil {
                renderedID = nil
                renderedEditable = false
                editor.display(NSAttributedString(string: ""), modified: Date(), editable: false)
            }
        } else if let note = selected {
            let changed = renderedID != note.id || renderedEditable == note.isDeleted
            if changed {
                renderedID = nil
                renderedEditable = !note.isDeleted
                editor.display(library.content(for: note.id), modified: note.modifiedAt,
                               editable: renderedEditable, created: note.createdAt)
                renderedID = note.id
            } else {
                editor.updateDate(note.modifiedAt)
            }
            if changed || renderedSearch != library.searchText {
                renderedSearch = library.searchText
                editor.highlight(renderedSearch)
            }
        }
        updateToolbar()
        if previousSelectionID != library.selectedNoteID {
            previousSelectionID = library.selectedNoteID
            onSelectionChanged?(previousSelectionID)
        }
    }

    func select(_ scope: NoteScope) {
        if !library.searchText.isEmpty { library.searchText = "" }
        if splitViewItems[1].isCollapsed { splitViewItems[1].isCollapsed = false }
        library.selectScope(scope)
    }

    var editable: Bool { renderedID != nil && renderedEditable }

    func scopeTitle(_ scope: NoteScope) -> String {
        switch scope {
        case .all: return "All On My Mac"
        case .folder(let id): return library.folders.first { $0.id == id }?.name ?? "Notes"
        case .tag(let tag): return tag.hasPrefix("#") ? tag : "#" + tag
        case .trash: return "Recently Deleted"
        }
    }

    @objc func openSelection(_ sender: Any?) {
        guard let note = library.selectedNote else { return }
        if gallery { showList(nil) }
        if note.isLocked { toggleLock(nil) } else { focusEditor() }
    }
}

/// The sidebar takes its tint from the desktop. Use a stable surface for
/// snippets and dates so they stay legible above bright full-screen content.
private final class ListBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor(srgbRed: dark ? 0.155 : 0.98, green: dark ? 0.155 : 0.98,
                blue: dark ? 0.16 : 0.985, alpha: 1).setFill()
        dirtyRect.fill()
    }
}

private final class EditorBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

extension NSView {
    func fill(with child: NSView, respectTop: Bool = false) {
        child.translatesAutoresizingMaskIntoConstraints = false
        addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor),
            child.trailingAnchor.constraint(equalTo: trailingAnchor),
            child.topAnchor.constraint(equalTo: respectTop ? safeAreaLayoutGuide.topAnchor : topAnchor),
            child.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    func centerSubview(_ child: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        addSubview(child)
        NSLayoutConstraint.activate([
            child.centerXAnchor.constraint(equalTo: centerXAnchor),
            child.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
}
