import AppKit

extension NSPasteboard.PasteboardType {
    static let noteID = Self("app.lightweightnotes.note-id")
    static let folderID = Self("app.lightweightnotes.folder-id")
}

enum FolderRow: Equatable {
    case header(String)
    case folder(NoteScope, String, String, Int, Int, Bool, Bool)

    var scope: NoteScope? {
        if case .folder(let scope, _, _, _, _, _, _) = self { return scope }
        return nil
    }
}

enum ListRow: Equatable {
    case section(String, Bool)
    case note(Note, String?, Bool)

    var note: Note? {
        if case .note(let note, _, _) = self { return note }
        return nil
    }
}

@MainActor
final class LibraryTable: NSTableView {
    let isSidebar: Bool
    weak var owner: NotesViewController?

    init(isSidebar: Bool) {
        self.isSidebar = isSidebar
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 550))
        let column = NSTableColumn(identifier: .init(isSidebar ? "Folders" : "Notes"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 50
        addTableColumn(column)
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        style = .plain
        headerView = nil
        backgroundColor = .clear
        intercellSpacing = .zero
        usesAutomaticRowHeights = false
        allowsEmptySelection = false
        allowsMultipleSelection = false
        focusRingType = .none
        setAccessibilityLabel(isSidebar ? "Folders" : "Notes")
    }

    required init?(coder: NSCoder) { fatalError() }

    func scroller() -> NSScrollView {
        let scroll = NSScrollView(frame: frame)
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = self
        return scroll
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard let owner else { return nil }
        let selectable = index >= 0 && owner.tableView(self, shouldSelectRow: index)
        if selectable { selectRowIndexes([index], byExtendingSelection: false) }
        if isSidebar { return owner.folderMenu(hasSelection: selectable) }
        return selectable ? owner.noteMenu() : owner.listMenu()
    }

    override func keyDown(with event: NSEvent) {
        guard let owner else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 36, 76:
            if isSidebar { owner.renameFolder(nil) } else { owner.openSelection(nil) }
        case 51, 117:
            if isSidebar { owner.deleteFolder(nil) } else { owner.deleteNote(nil) }
        case 124 where !isSidebar:
            owner.openSelection(nil)
        default:
            super.keyDown(with: event)
        }
    }
}

final class LibraryRowView: NSTableRowView {
    var isSidebar = false
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override var isSelected: Bool {
        didSet { updateColors() }
    }
    override var isEmphasized: Bool {
        didSet { updateColors() }
    }

    override func layout() {
        super.layout()
        updateColors()
    }

    private func updateColors() {
        guard isSidebar, numberOfColumns > 0, let cell = view(atColumn: 0) as? LibraryCell, cell.icon.image != nil else { return }
        let color: NSColor = isSelected ? .systemYellow : .labelColor
        if cell.title.textColor != color { cell.title.textColor = color }
        cell.icon.contentTintColor = isSelected ? .systemYellow : .secondaryLabelColor
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if !isSidebar && isEmphasized && window?.isKeyWindow == true {
            let color = dark ? NSColor(red: 0.667, green: 0.537, blue: 0.141, alpha: 1) :
                               NSColor(red: 1, green: 0.87, blue: 0.43, alpha: 1)
            color.setFill()
        } else {
            NSColor.labelColor.withAlphaComponent(isSidebar ? 0.08 : 0.13).setFill()
        }
        let box = bounds.insetBy(dx: 10, dy: isSidebar ? 1 : 0)
        NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
    }
}

/// Labels stay native text controls so truncated content and row names are
/// available to VoiceOver without custom accessibility hit testing.
final class LibraryCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let subtitle = NSTextField(labelWithString: "")
    let date = NSTextField(labelWithString: "")
    let caption = NSTextField(labelWithString: "")
    let icon = NSImageView()
    let auxiliary = NSImageView()
    let thumbnail = NSImageView()
    let disclosure = NSButton()
    let separator = NSBox()
    var arrange: ((LibraryCell, CGFloat, CGFloat) -> Void)?
    var onDisclosure: (() -> Void)?
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        textField = title
        imageView = icon
        for label in [title, subtitle, date, caption] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.allowsDefaultTighteningForTruncation = false
            addSubview(label)
        }
        addSubview(icon)
        addSubview(auxiliary)
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.wantsLayer = true
        thumbnail.layer?.cornerRadius = 5
        thumbnail.layer?.masksToBounds = true
        addSubview(thumbnail)
        separator.boxType = .separator
        addSubview(separator)
        disclosure.isBordered = false
        disclosure.title = ""
        disclosure.imagePosition = .imageOnly
        disclosure.contentTintColor = .secondaryLabelColor
        disclosure.target = self
        disclosure.action = #selector(toggleDisclosure)
        addSubview(disclosure)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        arrange?(self, bounds.width, bounds.height)
    }

    @objc private func toggleDisclosure() { onDisclosure?() }

    func reset() {
        for field in [title, subtitle, date, caption] {
            field.stringValue = ""
            field.font = .systemFont(ofSize: 12)
            field.textColor = .secondaryLabelColor
            field.alignment = .left
            field.frame = .zero
        }
        icon.image = nil
        icon.frame = .zero
        auxiliary.image = nil
        auxiliary.frame = .zero
        thumbnail.image = nil
        thumbnail.frame = .zero
        icon.contentTintColor = .secondaryLabelColor
        auxiliary.contentTintColor = .secondaryLabelColor
        separator.isHidden = true
        onDisclosure = nil
        disclosure.isHidden = true
        needsLayout = true
    }

    func showDisclosure(_ collapsed: Bool, label: String) {
        disclosure.isHidden = false
        let symbol = collapsed ? "chevron.right" : "chevron.down"
        disclosure.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .bold))
        disclosure.setAccessibilityLabel((collapsed ? "Expand " : "Collapse ") + label)
    }

    func configure(folder row: FolderRow) {
        reset()
        switch row {
        case .header(let label):
            title.stringValue = label
            title.font = .systemFont(ofSize: 11, weight: .semibold)
            title.textColor = .tertiaryLabelColor
            arrange = { cell, width, height in
                cell.title.frame = NSRect(x: 18, y: height - 20, width: width - 32, height: 15)
            }
        case let .folder(_, name, symbol, count, depth, children, collapsed):
            title.stringValue = name
            title.textColor = .labelColor
            title.font = .systemFont(ofSize: 13, weight: .medium)
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            icon.contentTintColor = .systemYellow
            caption.stringValue = "\(count)"
            caption.alignment = .right
            if children { showDisclosure(collapsed, label: name) }
            arrange = { cell, width, _ in
                let x = min(25 + CGFloat(depth) * 15, width - 110)
                let countWidth = cell.caption.intrinsicContentSize.width + 2
                cell.disclosure.frame = NSRect(x: x - 14, y: 7, width: 14, height: 18)
                cell.icon.frame = NSRect(x: x, y: 7, width: 19, height: 18)
                cell.title.frame = NSRect(x: x + 23, y: 8, width: max(0, width - x - countWidth - 47), height: 17)
                cell.caption.frame = NSRect(x: width - countWidth - 19, y: 9, width: countWidth, height: 16)
            }
        }
    }

    func configure(item: ListRow, formattedDate: String, attachment: NSImage?) {
        reset()
        switch item {
        case .section(let label, let collapsed):
            title.stringValue = label
            title.textColor = .labelColor
            title.font = .systemFont(ofSize: 15, weight: .bold)
            separator.isHidden = false
            if label == "Pinned" { showDisclosure(collapsed, label: label) }
            arrange = { cell, width, height in
                cell.title.frame = NSRect(x: 16, y: 10, width: width - 55, height: 20)
                cell.disclosure.frame = NSRect(x: width - 35, y: 9, width: 18, height: 20)
                cell.separator.frame = NSRect(x: 16, y: height - 8, width: width - 32, height: 1)
            }
        case let .note(note, folder, previews):
            title.stringValue = note.title
            title.font = .systemFont(ofSize: 13, weight: .semibold)
            title.textColor = .labelColor
            date.stringValue = formattedDate
            date.textColor = .labelColor
            if previews {
                subtitle.stringValue = note.isLocked ? "Locked" : note.preview.isEmpty ? "No additional text" : note.preview
            }
            if let folder {
                auxiliary.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Folder")
                caption.stringValue = folder
            }
            thumbnail.image = attachment
            let glyph = note.isLocked ? "lock.fill" : note.isPinned ? "pin.fill" : note.hasAttachments && attachment == nil ? "paperclip" : nil
            if let glyph {
                icon.image = NSImage(systemSymbolName: glyph, accessibilityDescription: note.isLocked ? "Locked" : note.isPinned ? "Pinned" : "Attachment")
                if note.isPinned { icon.contentTintColor = .systemYellow }
            }
            separator.isHidden = false
            arrange = { cell, width, height in
                let start: CGFloat = 35
                let top: CGFloat = 8
                var contentWidth = width - 20
                if cell.thumbnail.image != nil {
                    let size = min(height - 16, 48)
                    cell.thumbnail.frame = NSRect(x: contentWidth - size, y: (height - size) / 2, width: size, height: size)
                    contentWidth -= size + 6
                }
                cell.icon.frame = NSRect(x: 17, y: top + 2, width: 14, height: 14)
                cell.title.frame = NSRect(x: start, y: top, width: contentWidth - start, height: 17)
                let dateWidth = ceil((cell.date.stringValue as NSString).size(
                    withAttributes: [.font: cell.date.font ?? NSFont.systemFont(ofSize: 12)]
                ).width) + 5
                cell.date.frame = NSRect(x: start, y: top + 18, width: dateWidth, height: 16)
                let previewX = start + dateWidth + 5
                cell.subtitle.frame = NSRect(x: previewX, y: top + 18, width: max(0, contentWidth - previewX), height: 16)
                if folder != nil {
                    cell.auxiliary.frame = NSRect(x: start, y: top + 37, width: 14, height: 13)
                    cell.caption.frame = NSRect(x: start + 18, y: top + 35, width: contentWidth - start - 18, height: 16)
                }
                cell.separator.frame = NSRect(x: start, y: height - 1, width: width - start - 17, height: 1)
            }
        }
    }
}
