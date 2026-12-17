import AppKit

@MainActor
final class FormattingPopover: NSViewController {
    private weak var owner: NoteEditorController?
    private var actions: [Selector] = []
    private let colors: [(String, NSColor)] = [
        ("Purple", .systemPurple), ("Pink", .systemPink), ("Orange", .systemOrange),
        ("Mint", .systemMint), ("Blue", .systemBlue)
    ]

    init(editor: NoteEditorController) {
        owner = editor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 222, height: 322))
        view = root
        guard let owner else { return }
        let attributes = owner.attributesAtSelection
        let font = attributes[.font] as? NSFont ?? EditorStyle.body.font
        let traits = NSFontManager.shared.traits(of: font)
        let tools: [(String, String, Selector, Bool)] = [
            ("Bold", "bold", #selector(owner.toggleBold(_:)), traits.contains(.boldFontMask)),
            ("Italic", "italic", #selector(owner.toggleItalic(_:)), traits.contains(.italicFontMask)),
            ("Underline", "underline", #selector(owner.toggleUnderline(_:)), (attributes[.underlineStyle] as? Int ?? 0) != 0),
            ("Strikethrough", "strikethrough", #selector(owner.toggleStrikethrough(_:)), (attributes[.strikethroughStyle] as? Int ?? 0) != 0),
            ("Highlight", "highlighter", #selector(owner.toggleHighlight(_:)), attributes[.backgroundColor] != nil)
        ]
        for (i, tool) in tools.enumerated() {
            let button = command(tool.0, action: tool.2)
            button.frame = NSRect(x: 10 + i * 34, y: 283, width: 32, height: 29)
            button.image = NSImage(systemSymbolName: tool.1, accessibilityDescription: tool.0)
            button.imagePosition = .imageOnly
            button.isChosen = tool.3
            if i == 4 { button.contentTintColor = owner.highlightColor }
            root.addSubview(button)
        }
        let palette = FormatButton(frame: NSRect(x: 180, y: 283, width: 32, height: 29))
        palette.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Highlight Color")
        palette.imagePosition = .imageOnly
        palette.contentTintColor = owner.highlightColor
        palette.target = self
        palette.action = #selector(showColors(_:))
        palette.toolTip = "Highlight Color"
        palette.setAccessibilityLabel("Highlight Color")
        root.addSubview(palette)

        func separator(_ y: CGFloat) {
            let line = NSBox(frame: NSRect(x: 12, y: y, width: 198, height: 1))
            line.boxType = .separator
            root.addSubview(line)
        }
        separator(276)
        let styles: [(String, EditorStyle, Selector)] = [
            ("Title", .title, #selector(owner.titleStyle(_:))),
            ("Heading", .heading, #selector(owner.headingStyle(_:))),
            ("Subheading", .subheading, #selector(owner.subheadingStyle(_:))),
            ("Body", .body, #selector(owner.bodyStyle(_:))),
            ("Monostyled", .mono, #selector(owner.monospacedStyle(_:)))
        ]
        let active: EditorStyle = font.isFixedPitch ? .mono : font.pointSize >= 19 ? .title :
            font.pointSize >= 15 ? .heading : traits.contains(.boldFontMask) ? .subheading : .body
        for (index, row) in styles.enumerated() {
            let button = command(row.0, action: row.2)
            button.frame = NSRect(x: 8, y: 245 - index * 27, width: 206, height: 27)
            button.title = row.0
            button.font = row.1.font
            button.alignment = .left
            button.customLabelInset = 25
            if active == row.1 {
                let check = NSImageView(frame: NSRect(x: 4, y: 6, width: 15, height: 15))
                check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Current Style")
                check.contentTintColor = NSColor.secondaryLabelColor
                button.addSubview(check)
            }
            root.addSubview(button)
        }
        separator(131)
        let lists = [
            ("Bulleted List", "list.bullet", #selector(owner.bulletList(_:))),
            ("Dashed List", "list.dash", #selector(owner.dashList(_:))),
            ("Numbered List", "list.number", #selector(owner.numberedList(_:))),
            ("Block Quote", "text.quote", #selector(owner.blockQuote(_:)))
        ]
        for (index, row) in lists.enumerated() {
            let button = command(row.0, action: row.2)
            button.frame = NSRect(x: 8, y: 98 - index * 29, width: 206, height: 29)
            button.image = NSImage(systemSymbolName: row.1, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.title = row.0
            button.font = .systemFont(ofSize: 13)
            button.alignment = .left
            button.customLabelInset = 25
            root.addSubview(button)
        }
    }

    private func command(_ title: String, action: Selector) -> FormatButton {
        let button = FormatButton(frame: .zero)
        button.tag = actions.count
        button.target = self
        button.action = #selector(apply(_:))
        button.toolTip = title
        button.setAccessibilityLabel(title)
        actions.append(action)
        return button
    }

    @objc private func apply(_ sender: NSButton) {
        guard let owner else { return }
        let action = actions[sender.tag]
        owner.formattingPopover.close()
        NSApp.sendAction(action, to: owner, from: sender)
    }

    @objc private func showColors(_ sender: NSButton) {
        let menu = NSMenu()
        for (index, color) in colors.enumerated() {
            let item = menu.addItem(withTitle: color.0, action: #selector(chooseColor(_:)), keyEquivalent: "")
            item.tag = index
            item.target = self
            let swatch = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                color.1.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
            item.image = swatch
            if owner?.highlightColor == color.1 { item.state = .on }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
    }

    @objc private func chooseColor(_ sender: NSMenuItem) {
        guard let owner else { return }
        owner.highlightColor = colors[sender.tag].1
        owner.formattingPopover.close()
        owner.changeInline(.backgroundColor) { _ in owner.highlightColor.withAlphaComponent(0.42) }
    }
}

private final class FormatButton: NSButton {
    private var hovered = false { didSet { needsDisplay = true } }
    var isChosen = false { didSet { needsDisplay = true } }
    var customLabelInset: CGFloat?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovered || isChosen {
            let color = isChosen ? NSColor.systemYellow.withAlphaComponent(0.24) : NSColor.labelColor.withAlphaComponent(0.1)
            color.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        if let inset = customLabelInset, let font {
            let label = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            label.draw(at: NSPoint(x: inset, y: floor((bounds.height - label.size().height) / 2)))
            if let image {
                image.draw(in: NSRect(x: 4, y: (bounds.height - 16) / 2, width: 16, height: 16))
            }
        } else {
            super.draw(dirtyRect)
        }
    }
}
