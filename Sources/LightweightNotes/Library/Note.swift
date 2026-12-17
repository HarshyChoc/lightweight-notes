import AppKit

enum NoteScope: Equatable, Hashable, Codable {
    case all
    case folder(UUID)
    case tag(String)
    case trash
}

enum NoteSortOrder: String, CaseIterable, Codable {
    case modified = "Date Edited"
    case created = "Date Created"
    case title = "Title"
}

struct NoteFolder: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var parentID: UUID?
    var smartQuery: String?
    var isSmart: Bool { smartQuery != nil }
    var isDefault: Bool { id == Self.defaultID }
    static let defaultID = UUID(uuidString: "61A74B6F-910F-4674-BC84-954985870F81")!
}

struct Note: Identifiable, Hashable, Codable {
    let id: UUID
    var folderID: UUID
    var createdAt: Date
    var modifiedAt: Date
    var deletedAt: Date?
    var isPinned = false
    var isLocked = false
    var salt: Data?
    var isProtected: Bool { salt != nil }
    var hasAttachments = false
    var title = "New Note"
    var preview = ""
    var plainText = ""
    var tags: [String] = []
    var isDeleted: Bool { deletedAt != nil }
}

extension Note {
    private static let tagPattern = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}\p{M}_/#])#([\p{L}\p{N}_][\p{L}\p{N}\p{M}_-]*)"#)

    mutating func summarize(_ content: NSAttributedString) {
        let text = content.string
        hasAttachments = text.contains("\u{fffc}")
        plainText = text.replacingOccurrences(of: "\u{fffc}", with: " ")
        let lines = plainText.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        title = lines.first.map { String($0.prefix(256)) } ?? "New Note"
        preview = String(lines.dropFirst().prefix(4).joined(separator: " ").prefix(300))
        let body = plainText as NSString
        var found = Set<String>()
        tags = Self.tagPattern.matches(in: plainText, range: NSRange(location: 0, length: body.length))
            .compactMap { match in
                let tag = body.substring(with: match.range(at: 1))
                return found.insert(tag.lowercased()).inserted ? tag : nil
            }
    }

    mutating func redact() {
        isLocked = true
        title = "Locked Note"
        preview = ""
        plainText = ""
        hasAttachments = false
        tags = []
    }

    func matches(_ terms: [String]) -> Bool {
        terms.allSatisfy { term in
            if term.hasPrefix("#") && term.count > 1 {
                return tags.contains { $0.caseInsensitiveCompare(String(term.dropFirst())) == .orderedSame }
            }
            return plainText.localizedStandardContains(term) || title.localizedStandardContains(term)
        }
    }
}

extension String {
    var noteSearchTerms: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }
}
