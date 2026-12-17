import AppKit

/// The RTFD exporter substitutes Helvetica for the system font. Keep the original
/// font runs alongside the rich text so a relaunch doesn't change note typography.
private struct RichNote: Codable {
    struct Run: Codable {
        let range: NSRange
        let font: Int
    }
    let rtfd: Data
    let length: Int
    let fonts: [Data]
    let runs: [Run]
}

extension NSAttributedString {
    func noteData() throws -> Data {
        let full = NSRange(location: 0, length: length)
        let rtfd = try data(from: full, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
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
        return try encoder.encode(RichNote(rtfd: rtfd, length: length, fonts: archived, runs: runs))
    }

    static func note(from bytes: Data) throws -> NSAttributedString {
        let note = try PropertyListDecoder().decode(RichNote.self, from: bytes)
        let result = try NSMutableAttributedString(data: note.rtfd, options: [.documentType: NSAttributedString.DocumentType.rtfd],
                                                  documentAttributes: nil)
        if result.length == note.length {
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
