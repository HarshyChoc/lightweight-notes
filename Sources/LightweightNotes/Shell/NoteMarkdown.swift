import AppKit

/// Convert supported Markdown blocks to the same fonts and editable markers
/// as the editor. Inline parsing is local and never dereferences image URLs.
@MainActor
enum NoteMarkdown {
    static func decode(_ markdown: String) throws -> NSAttributedString {
        let text = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let result = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        for (index, original) in lines.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n", attributes: EditorStyle.body.attributes)) }
            let whitespace = original.prefix { $0 == " " || $0 == "\t" }
            var line = String(original.dropFirst(whitespace.count))
            var style = EditorStyle.body
            var marker: ListMarker?
            var quote = false
            if line.hasPrefix("### ") { style = .subheading; line.removeFirst(4) }
            else if line.hasPrefix("## ") { style = .heading; line.removeFirst(3) }
            else if line.hasPrefix("# ") { style = .title; line.removeFirst(2) }
            else if line.hasPrefix("> ") { quote = true; line.removeFirst(2) }
            else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                marker = .bullet
                line.removeFirst(2)
                if line.hasPrefix("[ ] ") { marker = .checklist(false); line.removeFirst(4) }
                else if line.hasPrefix("[x] ") || line.hasPrefix("[X] ") { marker = .checklist(true); line.removeFirst(4) }
                else if line == "[ ]" || line.lowercased() == "[x]" { marker = .checklist(line != "[ ]"); line = "" }
            } else if let parsed = ListMarker.parse(line) {
                marker = parsed.kind
                line.removeFirst(parsed.length)
            } else { line = original }

            var base = style.attributes
            if let marker {
                let paragraph = NSMutableParagraphStyle()
                let depth = whitespace.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
                paragraph.firstLineHeadIndent = CGFloat(depth) * 22 + (marker.isChecklist ? 0 : 10)
                paragraph.headIndent = CGFloat(depth) * 22 + marker.width
                paragraph.minimumLineHeight = marker.isChecklist ? 21 : 17
                base[.paragraphStyle] = paragraph
                result.append(marker.formattedPrefix(paragraph: paragraph))
            } else if quote {
                result.append(NSAttributedString(string: "│  ", attributes: base))
            }
            if line.isEmpty { continue }
            let inline = try AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
            for run in inline.runs {
                var attributes = base
                let intent = run.inlinePresentationIntent ?? []
                var font = intent.contains(.code) ? EditorStyle.mono.font : style.font
                if intent.contains(.stronglyEmphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
                if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                attributes[.font] = font
                if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let url = run.link, linkAllowed(url) { attributes[.link] = url }
                result.append(NSAttributedString(string: String(inline[run.range].characters), attributes: attributes))
            }
        }
        return result
    }

    static func encode(_ content: NSAttributedString) -> String {
        var result = ""
        let raw = content.string as NSString
        var offset = 0
        while offset < raw.length {
            var end = 0, lineEnd = 0
            raw.getParagraphStart(nil, end: &end, contentsEnd: &lineEnd, for: NSRange(location: offset, length: 0))
            var line = NSRange(location: offset, length: lineEnd - offset)
            let body = raw.substring(with: line)
            var heading = false
            if let marker = ListMarker.parse(body) {
                if let style = content.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle {
                    result += String(repeating: "  ", count: min(20, max(0, Int(style.firstLineHeadIndent / 22))))
                }
                switch marker.kind {
                case .checklist(let done): result += done ? "- [x] " : "- [ ] "
                case .bullet, .dash: result += "- "
                case .numbered(let n): result += "\(n). "
                }
                line.location += marker.length
                line.length -= marker.length
            } else if body.hasPrefix("│  ") {
                result += "> "
                line.location += 3
                line.length -= 3
            } else if line.length > 0, let font = content.attribute(.font, at: offset, effectiveRange: nil) as? NSFont,
                      NSFontManager.shared.traits(of: font).contains(.boldFontMask) {
                let marker: String
                if font.pointSize >= 19 { marker = "# " }
                else if font.pointSize >= 16 { marker = "## " }
                else if font.fontName == EditorStyle.subheading.font.fontName { marker = "### " }
                else { marker = "" }
                result += marker
                heading = !marker.isEmpty
            }
            content.enumerateAttributes(in: line) { attributes, range, _ in
                var value = raw.substring(with: range)
                if let attachment = attributes[.attachment] as? NSTextAttachment {
                    value = "[" + (attachment.fileWrapper?.preferredFilename ?? "Attachment") + "]"
                }
                let font = attributes[.font] as? NSFont ?? EditorStyle.body.font
                let traits = NSFontManager.shared.traits(of: font)
                let plain = value.trimmingCharacters(in: .whitespaces)
                if plain.isEmpty { result += value; return }
                let padding = value.prefix { $0 == " " || $0 == "\t" }
                let trailing = value.reversed().prefix { $0 == " " || $0 == "\t" }.reversed()
                if font.isFixedPitch {
                    let fence = String(repeating: "`", count: plain.prefix(while: { $0 == "`" }).count + (plain.contains("`") ? 2 : 1))
                    value = fence + plain + fence
                } else {
                    value = escape(plain)
                    if !heading && traits.contains(.boldFontMask) { value = "**" + value + "**" }
                    if traits.contains(.italicFontMask) { value = "*" + value + "*" }
                    if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { value = "~~" + value + "~~" }
                }
                let link = attributes[.link] as? URL ?? (attributes[.link] as? String).flatMap(URL.init(string:))
                if let link, linkAllowed(link) { value = "[" + value + "](<" + link.absoluteString + ">)" }
                result += padding + value + String(trailing)
            }
            if lineEnd != end { result += "\n" }
            offset = end
        }
        return result
    }

    private static func escape(_ value: String) -> String {
        var result = ""
        for character in value {
            if "\\[]*_`~<>&".contains(character) { result.append("\\") }
            result.append(character)
        }
        if result.hasPrefix("# ") || result.hasPrefix("## ") || result.hasPrefix("### ") { result = "\\" + result }
        return result
    }

    private static func linkAllowed(_ url: URL) -> Bool {
        NoteEditorController.linkedID(in: url) != nil ||
            (url.scheme != nil && NoteEditorController.linkURL(url.absoluteString) != nil)
    }
}
