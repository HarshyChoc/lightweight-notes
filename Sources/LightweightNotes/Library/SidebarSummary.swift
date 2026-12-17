import Foundation

/// Compute sidebar counts together so rendering each folder or tag doesn't
/// perform another pass over the whole library.
struct SidebarSummary {
    private var counts: [NoteScope: Int] = [:]
    private let queries: [(NoteScope, [String])]
    let tags: [String]

    init(notes: [Note], folders: [NoteFolder]) {
        queries = folders.compactMap { folder in
            folder.smartQuery.map { (.folder(folder.id), $0.noteSearchTerms) }
        }
        var spellings = [String: String]()
        for note in notes {
            if note.isDeleted {
                counts[.trash, default: 0] += 1
                continue
            }
            counts[.all, default: 0] += 1
            counts[.folder(note.folderID), default: 0] += 1
            for tag in note.tags {
                let normalized = tag.lowercased()
                if spellings[normalized] == nil { spellings[normalized] = tag }
                counts[.tag(normalized), default: 0] += 1
            }
            for (scope, terms) in queries where note.matches(terms) {
                counts[scope, default: 0] += 1
            }
        }
        tags = spellings.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func count(in scope: NoteScope) -> Int {
        if case .tag(let tag) = scope { return counts[.tag(tag.lowercased())] ?? 0 }
        return counts[scope] ?? 0
    }

    mutating func updateSmartFolders(from old: Note, to new: Note) {
        for (scope, terms) in queries {
            let matching = new.matches(terms)
            if matching != old.matches(terms) {
                counts[scope, default: 0] += matching ? 1 : -1
            }
        }
    }
}
