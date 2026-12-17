import AppKit

extension NoteEditorController {
    func linkTarget() -> (NSRange, String) {
        let range = editor.selectedRange()
        guard let storage = editor.textStorage, storage.length > 0 else { return (range, "") }
        let position = min(range.location, storage.length - 1)
        var effective = NSRange()
        guard let value = storage.attribute(.link, at: position, effectiveRange: &effective) else { return (range, "") }
        let url = (value as? URL)?.absoluteString ?? value as? String ?? ""
        return (range.length == 0 ? effective : range, url)
    }

    static func noteURL(for id: UUID) -> URL {
        // The only variable part is a UUID from the local library.
        URL(string: "lightweightnotes://note/" + id.uuidString)!
    }

    static func linkedID(in url: URL) -> UUID? {
        guard url.scheme == "lightweightnotes", url.host == "note",
              let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString.lowercased() == noteURL(for: id).absoluteString.lowercased() else { return nil }
        return id
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let address = (link as? URL)?.absoluteString ?? link as? String ?? ""
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased() else { return true }
        if let id = Self.linkedID(in: url) {
            openLinkedNote?(id)
            return true
        }
        // AppKit opens an unhandled URL with Launch Services. Do not delegate
        // imported file:, application-specific or other untrusted schemes.
        guard ["http", "https", "mailto"].contains(scheme), Self.linkURL(address) != nil else { return true }
        return false
    }

    @objc func linkToNote(_ sender: Any? = nil) {
        guard editor.isEditable, let window = editor.window, let storage = editor.textStorage else { return }
        let token = generation
        let (target, address) = linkTarget()
        let selected = (storage.string as NSString).substring(with: target)
        let candidates = (linkableNotes?() ?? []).filter { !$0.isLocked && !$0.isDeleted }
        let panel = NSAlert()
        panel.messageText = "Link to Note"
        guard !candidates.isEmpty else {
            panel.informativeText = "Create or unlock another note to link to it."
            panel.beginSheetModal(for: window)
            return
        }
        let picker = NoteLinkPicker(notes: candidates)
        panel.accessoryView = picker
        picker.ok = panel.addButton(withTitle: "Add Link")
        panel.addButton(withTitle: "Cancel")
        if let url = URL(string: address), let id = Self.linkedID(in: url) { picker.select(id) }
        panel.window.initialFirstResponder = picker.search
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, self.generation == token, self.editor.isEditable,
                  response == .alertFirstButtonReturn, let note = picker.selected else { return }
            self.insertLink(Self.noteURL(for: note.id), label: selected.isEmpty ? note.title : selected, replacing: target)
            self.focus()
        }
    }
}

private final class NoteLinkPicker: NSView, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    struct Candidate {
        let id: UUID
        let title: String
    }
    let search = NSSearchField()
    private let table = NSTableView()
    private let source: [Candidate]
    private var matches: [Candidate]
    private let emptyLabel = NSTextField(labelWithString: "No matching notes")
    weak var ok: NSButton?
    var selected: Candidate? {
        matches.indices.contains(table.selectedRow) ? matches[table.selectedRow] : nil
    }

    init(notes: [Note]) {
        source = notes.map { Candidate(id: $0.id, title: $0.title) }
        matches = source
        super.init(frame: NSRect(x: 0, y: 0, width: 342, height: 224))
        search.frame = NSRect(x: 0, y: 195, width: 342, height: 26)
        search.delegate = self
        search.placeholderString = "Search notes"
        search.sendsSearchStringImmediately = true
        addSubview(search)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 342, height: 184))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("title"))
        column.width = 332
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 25
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(choose)
        table.setAccessibilityLabel("Notes")
        scroll.documentView = table
        addSubview(scroll)
        emptyLabel.frame = NSRect(x: 8, y: 80, width: 326, height: 22)
        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func select(_ id: UUID) {
        guard let index = matches.firstIndex(where: { $0.id == id }) else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    private func reload() {
        matches = source.filter { search.stringValue.isEmpty || $0.title.localizedStandardContains(search.stringValue) }
        table.reloadData()
        if let first = matches.first { select(first.id) }
        emptyLabel.isHidden = !matches.isEmpty
        ok?.isEnabled = selected != nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) { ok?.isEnabled = selected != nil }
    func controlTextDidChange(_ obj: Notification) { reload() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            choose()
            return true
        }
        guard !matches.isEmpty else { return false }
        let next: Int
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)): next = min(matches.count - 1, table.selectedRow + 1)
        case #selector(NSResponder.moveUp(_:)): next = max(0, table.selectedRow - 1)
        default: return false
        }
        select(matches[next].id)
        return true
    }

    @objc private func choose() { if selected != nil { ok?.performClick(nil) } }
    func numberOfRows(in tableView: NSTableView) -> Int { matches.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let field = NSTextField(labelWithString: matches[row].title)
        field.lineBreakMode = .byTruncatingTail
        return field
    }
}
