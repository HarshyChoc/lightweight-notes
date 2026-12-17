import AppKit
import ImageIO
import UniformTypeIdentifiers

/// A collection view reuses cards as they scroll off screen. Only visible
/// attachments are decoded, and protected notes never contribute thumbnails.
final class NotesGallery: NSCollectionView {
    fileprivate var displayedNotes: [Note] = []
    fileprivate var displayedFolders: [UUID: String] = [:]
    fileprivate static let cardID = NSUserInterfaceItemIdentifier("NoteCard")
    weak var owner: NotesViewController?

    func scroller(owner: NotesViewController) -> NSScrollView {
        self.owner = owner
        let layout = NSCollectionViewFlowLayout()
        layout.sectionInset = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        layout.minimumLineSpacing = 20
        layout.minimumInteritemSpacing = 14
        collectionViewLayout = layout
        backgroundColors = [.clear]
        register(GalleryCard.self, forItemWithIdentifier: Self.cardID)
        dataSource = owner
        delegate = owner
        isSelectable = true
        allowsMultipleSelection = false
        setAccessibilityLabel("Notes Gallery")
        setDraggingSourceOperationMask(.move, forLocal: true)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = self
        scroll.isHidden = true
        return scroll
    }

    func display(_ visible: [Note], selected: UUID?, folders allFolders: [NoteFolder]) {
        let names = Dictionary(uniqueKeysWithValues: allFolders.map { ($0.id, $0.name) })
        if displayedNotes != visible || names != displayedFolders {
            displayedNotes = visible
            displayedFolders = names
            reloadData()
        }
        if let index = displayedNotes.firstIndex(where: { $0.id == selected }) {
            let path = IndexPath(item: index, section: 0)
            if selectionIndexPaths != [path] {
                selectItems(at: [path], scrollPosition: .nearestHorizontalEdge)
            }
        } else { deselectAll(nil) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = indexPathForItem(at: convert(event.locationInWindow, from: nil))?.item,
              displayedNotes.indices.contains(index) else { return owner?.listMenu() }
        owner?.library.selectNote(displayedNotes[index].id)
        return owner?.noteMenu()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)),
           displayedNotes.indices.contains(path.item) {
            owner?.library.selectNote(displayedNotes[path.item].id)
            owner?.openSelection(nil)
        } else { super.mouseDown(with: event) }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: owner?.openSelection(nil)
        case 51, 117: owner?.deleteNote(nil)
        default: super.keyDown(with: event)
        }
    }
}

extension NotesViewController: NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { grid.displayedNotes.count }

    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> NSSize {
        let available = max(145, grid.bounds.width - 36)
        let columns = max(1, floor((available + 14) / 214))
        return NSSize(width: floor((available + 14) / columns) - 14, height: 188)
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = grid.makeItem(withIdentifier: NotesGallery.cardID, for: indexPath) as! GalleryCard
        let note = grid.displayedNotes[indexPath.item]
        item.configure(note, folder: grid.displayedFolders[note.folderID], image: thumbnail(for: note))
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard !updating, let index = indexPaths.first?.item, grid.displayedNotes.indices.contains(index) else { return }
        library.selectNote(grid.displayedNotes[index].id)
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
        let note = grid.displayedNotes[indexPath.item]
        guard !note.isDeleted else { return nil }
        let paste = NSPasteboardItem()
        paste.setString(note.id.uuidString, forType: .noteID)
        return paste
    }

}

private final class GalleryCard: NSCollectionViewItem {
    private let card = GallerySurface()
    private let heading = NSTextField(labelWithString: "")
    private let preview = NSTextField(wrappingLabelWithString: "")
    private let footer = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")
    private let image = NSImageView()
    private let badge = NSImageView()
    override var isSelected: Bool { didSet { card.selected = isSelected } }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 210, height: 188))
        heading.font = .systemFont(ofSize: 15, weight: .bold)
        heading.lineBreakMode = .byTruncatingTail
        preview.font = .systemFont(ofSize: 12)
        preview.textColor = .secondaryLabelColor
        preview.maximumNumberOfLines = 5
        preview.lineBreakMode = .byTruncatingTail
        footer.font = .systemFont(ofSize: 13, weight: .semibold)
        date.font = .systemFont(ofSize: 11)
        date.textColor = .secondaryLabelColor
        for label in [footer, date] {
            label.lineBreakMode = .byTruncatingTail
            label.alignment = .center
        }
        badge.contentTintColor = .systemYellow
        image.imageScaling = .scaleProportionallyUpOrDown
        for subview in [card, heading, preview, image, badge, footer, date] { view.addSubview(subview) }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let width = view.bounds.width
        card.frame = NSRect(x: 0, y: 44, width: width, height: 144)
        heading.frame = NSRect(x: 14, y: 154, width: width - (badge.image == nil ? 28 : 48), height: 21)
        badge.frame = NSRect(x: width - 30, y: 156, width: 16, height: 16)
        preview.frame = NSRect(x: 14, y: 59, width: width - 28, height: 90)
        image.frame = preview.frame
        footer.frame = NSRect(x: 2, y: 19, width: width - 4, height: 18)
        date.frame = NSRect(x: 2, y: 2, width: width - 4, height: 15)
    }

    func configure(_ note: Note, folder: String?, image thumbnail: NSImage?) {
        _ = view
        heading.stringValue = note.isLocked ? "" : note.title
        footer.stringValue = note.title
        let time = note.modifiedAt.formatted(date: .abbreviated, time: .omitted)
        date.stringValue = [time, folder].compactMap { $0 }.joined(separator: "  ·  ")
        preview.stringValue = String(note.plainText.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().prefix(6).joined(separator: "\n").prefix(400))
        image.image = note.isLocked ? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked") : thumbnail
        image.contentTintColor = note.isLocked ? .tertiaryLabelColor : nil
        preview.isHidden = image.image != nil
        badge.image = note.isPinned ? NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned") : nil
        view.needsLayout = true
    }
}

private final class GallerySurface: NSView {
    var selected = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 11, yRadius: 11)
        NSColor.textBackgroundColor.setFill()
        path.fill()
        (selected ? NSColor.systemYellow : NSColor.separatorColor).setStroke()
        path.lineWidth = selected ? 3 : 0.75
        path.stroke()
    }
}

extension NotesViewController {
    func thumbnail(for note: Note, maximumSize: Int = 400) -> NSImage? {
        guard !note.isLocked, note.hasAttachments else { return nil }
        let text = library.content(for: note.id)
        var image: NSImage?
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            guard let file = value as? NSTextAttachment else { return }
            let previewOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumSize
            ]
            if let wrapper = file.fileWrapper, wrapper.isRegularFile, let data = wrapper.regularFileContents,
               let source = CGImageSourceCreateWithData(data as CFData, nil),
               let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, previewOptions as CFDictionary) {
                image = NSImage(cgImage: decoded, size: .zero)
            } else if let preview = file.image {
                image = preview
            } else if let name = file.fileWrapper?.preferredFilename {
                let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
                image = NSWorkspace.shared.icon(for: type)
            }
            if image != nil { stop.pointee = true }
        }
        return image
    }
}
