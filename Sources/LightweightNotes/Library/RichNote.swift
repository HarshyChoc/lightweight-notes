import AppKit

/// The RTFD exporter substitutes Helvetica for the system font. Keep the original
/// font runs alongside the rich text so a relaunch doesn't change note typography.
private struct RichNote: Codable {
    struct Run: Codable {
        let range: NSRange
        let font: Int
    }
    struct Substitution: Codable {
        let offset: Int
        let original: UInt16
    }
    let rtfd: Data
    let length: Int
    let fonts: [Data]
    let runs: [Run]
    let substitutions: [Substitution]?
}

extension NSAttributedString {
    func noteData() throws -> Data {
        let full = NSRange(location: 0, length: length)
        // Embedded NULs truncate RTFD. It also normalizes paragraph breaks and
        // drops unbound object placeholders. Use same-width stand-ins and put
        // the exact original code units back on read to preserve style ranges.
        var substitutions = [RichNote.Substitution]()
        var escaped: NSMutableAttributedString?
        for (offset, unit) in string.utf16.enumerated() {
            let replacement: String
            switch unit {
            case 0: replacement = "\u{2400}"
            case 13, 0x2029: replacement = "\n"
            case 0xfffd...0xffff: replacement = "\u{25a1}"
            case 0xfffc where attribute(.attachment, at: offset, effectiveRange: nil) == nil:
                replacement = "\u{25a1}"
            default: continue
            }
            if escaped == nil { escaped = NSMutableAttributedString(attributedString: self) }
            escaped?.replaceCharacters(in: NSRange(location: offset, length: 1), with: replacement)
            substitutions.append(RichNote.Substitution(offset: offset, original: unit))
        }
        let rtfd = try (escaped ?? self).data(from: full, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
        var fonts = [NSFont]()
        var runs = [RichNote.Run]()
        enumerateAttribute(.font, in: full) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let index = fonts.firstIndex(of: font) ?? fonts.count
            if index == fonts.count { fonts.append(font) }
            runs.append(RichNote.Run(range: range, font: index))
        }
        let archived = try fonts.map { try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(RichNote(rtfd: rtfd, length: length, fonts: archived, runs: runs,
                                           substitutions: substitutions.isEmpty ? nil : substitutions))
    }

    static func note(from bytes: Data) throws -> NSAttributedString {
        let note = try PropertyListDecoder().decode(RichNote.self, from: bytes)
        let result = try NSMutableAttributedString(data: note.rtfd, options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                                  documentAttributes: nil)
        if result.length == note.length {
            for change in note.substitutions ?? [] {
                guard let unit = UnicodeScalar(change.original), change.offset >= 0, change.offset < result.length else { continue }
                result.replaceCharacters(in: NSRange(location: change.offset, length: 1), with: String(unit))
            }
            // Font metadata is optional if an older OS or a missing font cannot restore it.
            let fonts = note.fonts.map { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSFont.self, from: $0) }
            for run in note.runs where fonts.indices.contains(run.font) {
                guard let font = fonts[run.font], run.range.location >= 0, run.range.length >= 0,
                      run.range.location <= result.length, run.range.length <= result.length - run.range.location else { continue }
                result.addAttribute(.font, value: font, range: run.range)
            }
        }
        return NSAttributedString(attributedString: result)
    }
}
