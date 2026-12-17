import AppKit

/// Markers are ordinary Unicode so RTFD, plain text, undo and copy/paste retain
/// a useful representation even outside the application.
enum ListMarker: Equatable {
    case checklist(Bool), bullet, dash, numbered(Int)

    var prefix: String {
        switch self {
        case .checklist(let checked): return checked ? "✓ " : "◯ "
        case .bullet: return "• "
        case .dash: return "– "
        case .numbered(let n): return "\(n). "
        }
    }

    var next: ListMarker {
        switch self {
        case .checklist: return .checklist(false)
        case .numbered(let n): return .numbered(n + 1)
        default: return self
        }
    }

    var width: CGFloat {
        switch self {
        case .checklist: return 22
        case .numbered(let n): return CGFloat(String(n).count * 8 + 14)
        default: return 22
        }
    }

    var isChecklist: Bool {
        if case .checklist = self { return true }
        return false
    }

    func matches(_ other: ListMarker) -> Bool {
        switch (self, other) {
        case (.checklist, .checklist), (.bullet, .bullet), (.dash, .dash), (.numbered, .numbered): return true
        default: return false
        }
    }

    static func parse(_ line: String) -> (kind: ListMarker, length: Int)? {
        guard !line.isEmpty else { return nil }
        if line.hasPrefix("◯ ") { return (.checklist(false), 2) }
        if line.hasPrefix("✓ ") { return (.checklist(true), 2) }
        if line.hasPrefix("• ") || line.hasPrefix("* ") { return (.bullet, 2) }
        if line.hasPrefix("– ") || line.hasPrefix("- ") { return (.dash, 2) }
        let digits = line.prefix(9).prefix(while: { $0.isASCII && $0.isNumber })
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". "), let n = Int(digits) {
            return (.numbered(n), digits.count + 2)
        }
        return nil
    }

    func formattedPrefix(paragraph: NSParagraphStyle) -> NSAttributedString {
        var attributes = EditorStyle.body.attributes
        attributes[.paragraphStyle] = paragraph
        if isChecklist {
            attributes[.foregroundColor] = self == .checklist(true) ? NSColor.systemYellow : NSColor.secondaryLabelColor
            attributes[.font] = NSFont.systemFont(ofSize: 15, weight: .medium)
        }
        let result = NSMutableAttributedString(string: prefix, attributes: attributes)
        if isChecklist {
            // Keep labels in the same column when the thinner tick replaces a circle.
            let padding = max(0, width - (prefix as NSString).size(withAttributes: attributes).width)
            result.addAttribute(.kern, value: padding, range: NSRange(location: 0, length: 1))
        }
        return result
    }
}

extension NoteEditorController {
    @objc func toggleChecklist(_ sender: Any? = nil) { toggleList(.checklist(false)) }
    @objc func bulletList(_ sender: Any? = nil) { toggleList(.bullet) }
    @objc func dashList(_ sender: Any? = nil) { toggleList(.dash) }
    @objc func numberedList(_ sender: Any? = nil) { toggleList(.numbered(1)) }
    override func indent(_ sender: Any? = nil) { shiftIndent(by: 22) }
    @objc func outdent(_ sender: Any? = nil) { shiftIndent(by: -22) }

    var paragraphRange: NSRange {
        (editor.string as NSString).paragraphRange(for: editor.selectedRange())
    }

    func paragraph(at index: Int) -> NSMutableParagraphStyle {
        if let storage = editor.textStorage, index < storage.length,
           let source = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle {
            return source.mutableCopy() as! NSMutableParagraphStyle
        }
        return (editor.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
    }

    private func shiftIndent(by offset: CGFloat) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        focus()
        let selection = editor.selectedRange()
        let range = paragraphRange
        func shift(_ style: NSMutableParagraphStyle) {
            let newIndent = min(220, max(0, style.firstLineHeadIndent + offset))
            style.headIndent = max(0, style.headIndent + newIndent - style.firstLineHeadIndent)
            style.firstLineHeadIndent = newIndent
        }
        if range.length == 0 {
            let style = paragraph(at: range.location)
            shift(style)
            editor.typingAttributes[.paragraphStyle] = style
            return
        }
        let updated = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        storage.enumerateAttribute(.paragraphStyle, in: range) { _, part, _ in
            let style = self.paragraph(at: part.location)
            shift(style)
            updated.addAttribute(.paragraphStyle, value: style, range: NSRange(location: part.location - range.location, length: part.length))
        }
        replace(range, with: updated, selection: selection, name: offset > 0 ? "Indent" : "Outdent")
    }

    private func toggleList(_ kind: ListMarker) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        focus()
        let selection = editor.selectedRange()
        let range = paragraphRange
        let string = storage.string as NSString
        let remove = ListMarker.parse(string.substring(with: range))?.kind.matches(kind) == true
        let updated = NSMutableAttributedString()
        var next = kind
        var current = range.location
        var firstPrefix = 0
        repeat {
            let part = string.paragraphRange(for: NSRange(location: current, length: 0))
            let source = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: part))
            let old = ListMarker.parse(source.string)
            if let old { source.deleteCharacters(in: NSRange(location: 0, length: old.length)) }
            let style = paragraph(at: current)
            if let old, !old.kind.isChecklist { style.firstLineHeadIndent = max(0, style.firstLineHeadIndent - 10) }
            let indent = style.firstLineHeadIndent
            style.firstLineHeadIndent = indent + (!remove && !next.isChecklist ? 10 : 0)
            style.headIndent = indent + (remove ? 0 : next.width)
            style.minimumLineHeight = next.isChecklist && !remove ? 21 : 17
            style.paragraphSpacing = 0
            if !remove {
                if current == range.location { firstPrefix = (next.prefix as NSString).length }
                source.insert(next.formattedPrefix(paragraph: style), at: 0)
                next = next.next
            }
            let full = NSRange(location: 0, length: source.length)
            source.addAttribute(.paragraphStyle, value: style, range: full)
            // A checklist created while the insertion point is on an empty
            // title line should start in body type, never in heading type.
            if source.length > 0, let font = source.attribute(.font, at: source.length - 1, effectiveRange: nil) as? NSFont, font.pointSize >= 16 {
                source.addAttribute(.font, value: EditorStyle.body.font, range: full)
            }
            updated.append(source)
            current = NSMaxRange(part)
        } while current < NSMaxRange(range)
        let after: NSRange
        if selection.length > 0 {
            after = NSRange(location: range.location, length: updated.length)
        } else {
            after = NSRange(location: max(range.location + firstPrefix, selection.location + updated.length - range.length), length: 0)
        }
        replace(range, with: updated, selection: after, name: "Format List")
        var body = EditorStyle.body.attributes
        if updated.length > 0 { body[.paragraphStyle] = paragraph(at: range.location) }
        editor.typingAttributes = body
    }

    @objc func toggleChecked(_ sender: Any? = nil) {
        flipCheckmark(at: paragraphRange.location)
    }

    func removeListPrefix() -> Bool {
        guard editor.isEditable, !editor.hasMarkedText(), editor.selectedRange().length == 0 else { return false }
        let line = paragraphRange
        guard let marker = ListMarker.parse((editor.string as NSString).substring(with: line)),
              editor.selectedRange().location == line.location + marker.length else { return false }
        let indent = paragraph(at: line.location).firstLineHeadIndent
        if indent > (marker.kind.isChecklist ? 0 : 10) { shiftIndent(by: -22) }
        else { toggleList(marker.kind) }
        return true
    }

    func typeListPrefix() -> Bool {
        guard editor.isEditable, editor.selectedRange().length == 0 else { return false }
        let line = paragraphRange
        let count = editor.selectedRange().location - line.location
        guard (1...3).contains(count) else { return false }
        let typed = NSRange(location: line.location, length: count)
        let kind: ListMarker
        switch (editor.string as NSString).substring(with: typed) {
        case "*": kind = .bullet
        case "-": kind = .dash
        case "1.": kind = .numbered(1)
        case "[]", "[ ]": kind = .checklist(false)
        default: return false
        }
        let style = paragraph(at: line.location)
        guard style.textBlocks.isEmpty else { return false }
        style.headIndent = style.firstLineHeadIndent + kind.width
        if !kind.isChecklist { style.firstLineHeadIndent += 10 }
        style.paragraphSpacing = 0
        style.minimumLineHeight = kind.isChecklist ? 21 : 17
        replace(typed, with: kind.formattedPrefix(paragraph: style), name: "Format List")
        var attributes = EditorStyle.body.attributes
        attributes[.paragraphStyle] = style
        editor.typingAttributes = attributes
        return true
    }

    func flipCheckmark(at location: Int) {
        guard editor.isEditable, let storage = editor.textStorage, location < storage.length else { return }
        let markerRange = NSRange(location: location, length: min(2, storage.length - location))
        guard case let .checklist(checked) = ListMarker.parse((storage.string as NSString).substring(with: markerRange))?.kind else { return }
        let text = ListMarker.checklist(!checked).formattedPrefix(paragraph: paragraph(at: location))
        let typing = editor.typingAttributes
        replace(markerRange, with: text, selection: editor.selectedRange(), name: checked ? "Uncheck" : "Check")
        editor.typingAttributes = typing
    }

    func handleReturn() -> Bool {
        guard editor.isEditable, !editor.hasMarkedText(), let storage = editor.textStorage else { return false }
        let selection = editor.selectedRange()
        let range = paragraphRange
        let string = storage.string as NSString
        let style = paragraph(at: range.location)
        guard style.textBlocks.isEmpty else { return navigateTable(backwards: false, vertical: true) }
        let text = string.substring(with: range)
        let item = ListMarker.parse(text)
        if let item, selection.length == 0, selection.location >= range.location + item.length {
            let rest = (text as NSString).substring(from: item.length)
            if rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                toggleList(item.kind)
                return true
            }
            var attrs = EditorStyle.body.attributes
            attrs[.paragraphStyle] = style
            let next = NSMutableAttributedString(string: "\n", attributes: attrs)
            next.append(item.kind.next.formattedPrefix(paragraph: style))
            replace(selection, with: next, name: "New List Item")
            editor.typingAttributes = attrs
            return true
        }
        let font = editor.typingAttributes[.font] as? NSFont ?? EditorStyle.body.font
        // Normal Return in body copy uses the native command, preserving inline
        // styles, Input Method Editor composition and automatic replacements.
        // AppKit can leave an emoji fallback font in typingAttributes when the
        // previous line ends with an emoji. Its digits and spaces are full width.
        let fallback = font.fontName.localizedCaseInsensitiveContains("emoji") ||
            font.fontName.localizedCaseInsensitiveContains("fallback")
        guard fallback || font.pointSize >= 16 || NSFontManager.shared.traits(of: font).contains(.boldFontMask) else {
            return false
        }
        let attributes = editor.typingAttributes
        let newline = NSAttributedString(string: "\n", attributes: attributes)
        replace(selection, with: newline, name: "New Paragraph")
        editor.typingAttributes = EditorStyle.body.attributes
        return true
    }

    func handleTab(backwards: Bool) -> Bool {
        guard editor.isEditable else { return false }
        if navigateTable(backwards: backwards) { return true }
        let range = paragraphRange
        let text = (editor.string as NSString).substring(with: range)
        if ListMarker.parse(text) != nil {
            shiftIndent(by: backwards ? -22 : 22)
            return true
        }
        return false
    }
}

extension NoteEditorController {
    @objc func checkAll(_ sender: Any? = nil) { changeChecklist(.set(true)) }
    @objc func uncheckAll(_ sender: Any? = nil) { changeChecklist(.set(false)) }
    @objc func deleteChecked(_ sender: Any? = nil) { changeChecklist(.delete) }
    @objc func moveCheckedToBottom(_ sender: Any? = nil) { changeChecklist(.sort) }

    private enum ChecklistAction { case set(Bool), delete, sort }

    /// Work only on the contiguous checklist containing the insertion point.
    /// A second checklist elsewhere in the note must remain untouched.
    private func changeChecklist(_ action: ChecklistAction) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        let string = storage.string as NSString
        let anchor = string.paragraphRange(for: NSRange(location: editor.selectedRange().location, length: 0))
        func checked(_ range: NSRange) -> Bool? {
            if case .checklist(let done) = ListMarker.parse(string.substring(with: range))?.kind { return done }
            return nil
        }
        guard checked(anchor) != nil else { return }
        var start = anchor.location
        while start > 0 {
            let previous = string.paragraphRange(for: NSRange(location: start - 1, length: 0))
            if checked(previous) == nil { break }
            start = previous.location
        }
        var lines = [(done: Bool, line: NSMutableAttributedString)]()
        var end = start
        while end < storage.length {
            let part = string.paragraphRange(for: NSRange(location: end, length: 0))
            guard let done = checked(part) else { break }
            let line = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: part))
            if line.string.hasSuffix("\n") { line.deleteCharacters(in: NSRange(location: line.length - 1, length: 1)) }
            if case .set(let value) = action {
                line.replaceCharacters(in: NSRange(location: 0, length: 2), with: ListMarker.checklist(value).formattedPrefix(paragraph: paragraph(at: end)))
            }
            lines.append((done, line))
            end = NSMaxRange(part)
        }
        if case .delete = action { lines = lines.filter { !$0.done } }
        if case .sort = action { lines = lines.filter { !$0.done } + lines.filter { $0.done } }
        let output = NSMutableAttributedString()
        let trailingBreak = end > 0 && string.character(at: end - 1) == 10
        for (index, item) in lines.enumerated() {
            output.append(item.line)
            if index < lines.count - 1 || trailingBreak {
                output.append(NSAttributedString(string: "\n", attributes: item.line.attributes(at: item.line.length - 1, effectiveRange: nil)))
            }
        }
        let caret = NSRange(location: min(editor.selectedRange().location, start + output.length), length: 0)
        replace(NSRange(location: start, length: end - start), with: output, selection: caret, name: "Edit Checklist")
    }
}

extension NoteEditorController {
    @objc func moveItemUp(_ sender: Any? = nil) { moveItem(down: false) }
    @objc func moveItemDown(_ sender: Any? = nil) { moveItem(down: true) }

    private func moveItem(down: Bool) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        let source = storage.string as NSString
        let caret = editor.selectedRange().location
        let line = source.paragraphRange(for: NSRange(location: caret, length: 0))
        let otherIndex = down ? NSMaxRange(line) : line.location - 1
        guard otherIndex >= 0, otherIndex < storage.length else { return }
        let other = source.paragraphRange(for: NSRange(location: otherIndex, length: 0))
        guard let active = ListMarker.parse(source.substring(with: line)),
              let adjacent = ListMarker.parse(source.substring(with: other)),
              active.kind.matches(adjacent.kind) else { return }
        let range = NSUnionRange(line, other)
        let output = NSMutableAttributedString()
        var position = 0
        let order = down ? [(other, adjacent, active), (line, active, adjacent)] :
                           [(line, active, adjacent), (other, adjacent, active)]
        for (i, (part, marker, destination)) in order.enumerated() {
            let text = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: part))
            if text.string.hasSuffix("\n") { text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1)) }
            let numbered: Bool
            if case .numbered = marker.kind {
                numbered = true
                let prefix = destination.kind.formattedPrefix(paragraph: paragraph(at: part.location))
                text.replaceCharacters(in: NSRange(location: 0, length: marker.length), with: prefix)
            } else {
                numbered = false
            }
            if part == line {
                let offset = caret - part.location + (numbered ? destination.length - marker.length : 0)
                position = range.location + output.length + min(max(offset, 0), text.length)
            }
            output.append(text)
            if i == 0 || source.character(at: NSMaxRange(range) - 1) == 10 {
                output.append(NSAttributedString(string: "\n", attributes: text.attributes(at: text.length - 1, effectiveRange: nil)))
            }
        }
        replace(range, with: output, selection: NSRange(location: position, length: 0), name: "Move Item")
    }
}
