import AppKit

enum EditorStyle {
    case title, heading, subheading, body, mono

    var font: NSFont {
        switch self {
        case .title: return .systemFont(ofSize: 20, weight: .bold)
        case .heading: return .systemFont(ofSize: 16, weight: .bold)
        case .subheading: return .systemFont(ofSize: 13, weight: .semibold)
        case .body: return .systemFont(ofSize: 13)
        case .mono: return .monospacedSystemFont(ofSize: 13, weight: .regular)
        }
    }

    var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 17
        paragraph.paragraphSpacing = self == .title ? 4 : 0
        return [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.textColor]
    }
}

extension NoteEditorController {
    @objc func titleStyle(_ sender: Any? = nil) { apply(.title) }
    @objc func headingStyle(_ sender: Any? = nil) { apply(.heading) }
    @objc func subheadingStyle(_ sender: Any? = nil) { apply(.subheading) }
    @objc func bodyStyle(_ sender: Any? = nil) { apply(.body) }
    @objc func monospacedStyle(_ sender: Any? = nil) { apply(.mono) }

    private func apply(_ style: EditorStyle) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        focus()
        let selection = editor.selectedRange()
        let paragraphs = (editor.string as NSString).paragraphRange(for: selection)
        if paragraphs.length > 0 {
            let updated = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: paragraphs))
            updated.addAttribute(.font, value: style.font, range: NSRange(location: 0, length: updated.length))
            replace(paragraphs, with: updated, selection: selection, name: "Change Style")
        }
        editor.typingAttributes[.font] = style.font
    }

    @objc func toggleBold(_ sender: Any? = nil) { toggleFont(.boldFontMask) }
    @objc func toggleItalic(_ sender: Any? = nil) { toggleFont(.italicFontMask) }
    @objc func toggleUnderline(_ sender: Any? = nil) { toggleLine(.underlineStyle) }
    @objc func toggleStrikethrough(_ sender: Any? = nil) { toggleLine(.strikethroughStyle) }

    private func toggleFont(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared
        let current = attributesAtSelection[.font] as? NSFont ?? EditorStyle.body.font
        let adding = !manager.traits(of: current).contains(trait)
        changeInline(.font) { value in
            let font = value as? NSFont ?? current
            return adding ? manager.convert(font, toHaveTrait: trait) : manager.convert(font, toNotHaveTrait: trait)
        }
    }

    private func toggleLine(_ key: NSAttributedString.Key) {
        let adding = (attributesAtSelection[key] as? Int ?? 0) == 0
        changeInline(key) { _ in adding ? NSUnderlineStyle.single.rawValue : nil }
    }

    var attributesAtSelection: [NSAttributedString.Key: Any] {
        let selection = editor.selectedRange()
        if selection.length > 0, let storage = editor.textStorage {
            return storage.attributes(at: selection.location, effectiveRange: nil)
        }
        return editor.typingAttributes
    }

    func changeInline(_ key: NSAttributedString.Key, _ transform: (Any?) -> Any?) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        focus()
        let selection = editor.selectedRange()
        if selection.length == 0 {
            editor.typingAttributes[key] = transform(editor.typingAttributes[key])
            return
        }
        let source = storage.attributedSubstring(from: selection)
        let updated = NSMutableAttributedString(attributedString: source)
        source.enumerateAttribute(key, in: NSRange(location: 0, length: source.length)) { value, range, _ in
            if let replacement = transform(value) {
                updated.addAttribute(key, value: replacement, range: range)
            } else {
                updated.removeAttribute(key, range: range)
            }
        }
        replace(selection, with: updated, selection: selection, name: "Change Format")
    }
}

extension NoteEditorController {
    @objc func writingTools(_ sender: Any? = nil) {
        guard editor.isEditable else { return }
        focus()
        editor.showWritingTools(sender)
    }

    @objc func toggleHighlight(_ sender: Any? = nil) {
        let adding = attributesAtSelection[.backgroundColor] == nil
        changeInline(.backgroundColor) { _ in adding ? NSColor.systemYellow.withAlphaComponent(0.42) : nil }
    }

    @objc func blockQuote(_ sender: Any? = nil) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        focus()
        let selection = editor.selectedRange()
        let range = paragraphRange
        let source = storage.attributedSubstring(from: range)
        let quoted = source.string.hasPrefix("│  ")
        let output = NSMutableAttributedString()
        let text = source.string as NSString
        var start = 0
        repeat {
            let part = text.paragraphRange(for: NSRange(location: start, length: 0))
            let line = NSMutableAttributedString(attributedString: source.attributedSubstring(from: part))
            if quoted, line.string.hasPrefix("│  ") {
                line.deleteCharacters(in: NSRange(location: 0, length: 3))
            } else if !quoted {
                line.insert(NSAttributedString(string: "│  ", attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: NSColor.tertiaryLabelColor
                ]), at: 0)
            }
            let style = paragraph(at: range.location + start)
            style.headIndent = style.firstLineHeadIndent + (quoted ? 0 : 14)
            line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
            output.append(line)
            start = NSMaxRange(part)
        } while start < source.length
        let position = max(range.location, selection.location + output.length - source.length)
        let after = selection.length == 0 ? NSRange(location: position, length: 0) : NSRange(location: range.location, length: output.length)
        replace(range, with: output, selection: after, name: "Block Quote")
        editor.typingAttributes[.foregroundColor] = NSColor.textColor
    }

    func popup(_ menu: NSMenu, sender: Any?) {
        if let control = sender as? NSView ?? (sender as? NSToolbarItem)?.view {
            menu.popUp(positioning: nil, at: NSPoint(x: control.bounds.minX, y: control.isFlipped ? control.bounds.maxY + 4 : -4), in: control)
        } else if let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 24, y: editor.visibleRect.minY + 32), in: editor)
        }
    }

    @discardableResult
    func option(_ title: String, _ action: Selector, _ symbol: String?, in menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    @objc func showFormatting(_ sender: Any? = nil) {
        guard editor.isEditable else { return }
        let menu = NSMenu(title: "Format")
        for (title, style, action) in [
            ("Title", EditorStyle.title, #selector(titleStyle(_:))),
            ("Heading", .heading, #selector(headingStyle(_:))),
            ("Subheading", .subheading, #selector(subheadingStyle(_:))),
            ("Body", .body, #selector(bodyStyle(_:))),
            ("Monostyled", .mono, #selector(monospacedStyle(_:)))
        ] {
            let item = option(title, action, nil, in: menu)
            item.attributedTitle = NSAttributedString(string: title, attributes: [.font: style.font])
        }
        menu.addItem(.separator())
        option("Bulleted List", #selector(bulletList(_:)), "list.bullet", in: menu)
        option("Dashed List", #selector(dashList(_:)), "list.dash", in: menu)
        option("Numbered List", #selector(numberedList(_:)), "list.number", in: menu)
        option("Block Quote", #selector(blockQuote(_:)), "text.quote", in: menu)
        option("Checklist", #selector(toggleChecklist(_:)), "checklist", in: menu)
        let checklist = NSMenu()
        option("Mark as Checked or Unchecked", #selector(toggleChecked(_:)), "checkmark.circle", in: checklist)
        option("Check All", #selector(checkAll(_:)), nil, in: checklist)
        option("Uncheck All", #selector(uncheckAll(_:)), nil, in: checklist)
        option("Move Checked to Bottom", #selector(moveCheckedToBottom(_:)), nil, in: checklist)
        option("Delete Checked", #selector(deleteChecked(_:)), nil, in: checklist)
        menu.addItem(withTitle: "More", action: nil, keyEquivalent: "").submenu = checklist
        menu.addItem(.separator())
        option("Bold", #selector(toggleBold(_:)), "bold", in: menu)
        option("Italic", #selector(toggleItalic(_:)), "italic", in: menu)
        option("Underline", #selector(toggleUnderline(_:)), "underline", in: menu)
        option("Strikethrough", #selector(toggleStrikethrough(_:)), "strikethrough", in: menu)
        option("Highlight", #selector(toggleHighlight(_:)), "highlighter", in: menu)
        menu.addItem(.separator())
        option("Increase Indent", #selector(indent(_:)), "increase.indent", in: menu)
        option("Decrease Indent", #selector(outdent(_:)), "decrease.indent", in: menu)
        popup(menu, sender: sender)
    }
}
