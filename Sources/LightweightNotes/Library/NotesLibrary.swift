import AppKit

@MainActor
final class NotesLibrary {
    var onChange: (() -> Void)?
    var onError: ((String) -> Void)?
    private(set) var lastError: String?
    private(set) var notes: [Note] = [] {
        didSet { listCache = nil; sidebarCache = nil }
    }
    private(set) var folders = [NoteFolder(id: NoteFolder.defaultID, name: "Notes")] {
        didSet { listCache = nil; sidebarCache = nil }
    }
    private(set) var selectedNoteID: UUID?
    private(set) var scope: NoteScope = .all {
        didSet { listCache = nil }
    }
    var selectedNote: Note? { selectedNoteID.flatMap { positions[$0] }.map { notes[$0] } }

    var searchText: String {
        get { query }
        set {
            guard query != newValue else { return }
            query = newValue
            editingID = nil
            reconcileSelection()
            changed()
        }
    }
    var sortOrder: NoteSortOrder = .modified {
        didSet { if oldValue != sortOrder { listCache = nil; changed() } }
    }
    var ascending = false {
        didSet { if oldValue != ascending { listCache = nil; changed() } }
    }
    var visibleNotes: [Note] {
        if let listCache { return listCache }
        let terms = query.noteSearchTerms
        let result = filtered(in: scope, editing: editingID).filter { note in
            note.id == editingID || note.matches(terms)
        }.sorted(by: precedes)
        listCache = result
        return result
    }
    var tags: [String] { sidebar.tags }
    var canUndoDelete: Bool { !deletions.isEmpty }
    var hasUnsavedChanges: Bool { dirty }

    private struct Index: Codable {
        let version: Int
        // Version 1 stored every summary inline. Convert it atomically at the
        // next successful save so existing libraries remain readable.
        let notes: [Note]?
        let noteIDs: [UUID]?
        let folders: [NoteFolder]
        let sortOrder: NoteSortOrder
        let ascending: Bool
        let scope: NoteScope
        let selectedNoteID: UUID?
    }
    private struct Deletion {
        let notes: [UUID: UUID]
        let folders: [NoteFolder]
    }

    private var store: LibraryStore?
    private var committedSummaries: [UUID: Note] = [:]
    private var positions: [UUID: Int] = [:]
    private var listCache: [Note]?
    private var sidebarCache: SidebarSummary?
    private var query = "" {
        didSet { listCache = nil }
    }
    // Keep a note in place if its last search term or tag disappears while typing.
    private var editingID: UUID? {
        didSet { listCache = nil }
    }
    private var deletions: [Deletion] = []
    private var keys: [UUID: NotePassword] = [:]
    private var pending: [UUID: NSAttributedString] = [:]
    // A failed disk write must not leave edited notes unlocked when hidden.
    private var sealedPending: [UUID: Data] = [:]
    private var removed: Set<UUID> = []
    private var unreadable: Set<UUID> = []
    private var dirty = false
    private var saveTask: Task<Void, Never>?
    private let cache = NSCache<NSUUID, NSAttributedString>()

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Lightweight Notes", isDirectory: true)
    }

    init(directory: URL? = nil) {
        cache.countLimit = 12
        do {
            let database = try LibraryStore(directory: directory ?? Self.defaultDirectory)
            if let saved = try database.readIndex() {
                let index = try PropertyListDecoder().decode(Index.self, from: saved)
                let records: [Note]
                if index.version == 1, let inline = index.notes {
                    records = inline
                } else if index.version == 2, let ids = index.noteIDs {
                    let savedNotes = try database.readSummaries()
                    records = ids.compactMap { savedNotes[$0] }
                    guard records.count == ids.count, records.count == savedNotes.count else {
                        throw LibraryError("The library index and note summaries don’t match.")
                    }
                    committedSummaries = savedNotes
                } else {
                    throw LibraryError("This library uses an unsupported format.")
                }
                guard index.folders.contains(where: \.isDefault),
                      Set(records.map(\.id)).count == records.count,
                      Set(index.folders.map(\.id)).count == index.folders.count else {
                    throw LibraryError("Unknown or damaged library format.")
                }
                folders = index.folders
                notes = records
                for i in notes.indices where notes[i].isProtected { notes[i].redact() }
                rebuildPositions()
                sortOrder = index.sortOrder
                ascending = index.ascending
                scope = index.scope
                selectedNoteID = index.selectedNoteID
                normalizeScope()
                reconcileSelection()
            }
            store = database
            purgeExpiredTrash()
        } catch {
            // Never replace an unreadable index with an empty one.
            report("Couldn’t open your notes. Changes can’t be saved. \(error.localizedDescription)")
        }
    }

    private func filtered(in scope: NoteScope, editing: UUID? = nil) -> [Note] {
        switch scope {
        case .all: return notes.filter { !$0.isDeleted }
        case .trash: return notes.filter(\.isDeleted)
        case .folder(let id):
            if let query = folder(id)?.smartQuery {
                let terms = query.noteSearchTerms
                return notes.filter { !$0.isDeleted && ($0.id == editing || $0.matches(terms)) }
            }
            return notes.filter { !$0.isDeleted && $0.folderID == id }
        case .tag(let tag):
            return notes.filter { !$0.isDeleted && ($0.id == editing || $0.tags.contains {
                $0.caseInsensitiveCompare(tag) == .orderedSame
            }) }
        }
    }

    private func precedes(_ a: Note, _ b: Note) -> Bool {
        if scope != .trash && a.isPinned != b.isPinned { return a.isPinned }
        let comparison: ComparisonResult
        switch sortOrder {
        case .title: comparison = a.title.localizedStandardCompare(b.title)
        case .created: comparison = a.createdAt.compare(b.createdAt)
        case .modified: comparison = (a.deletedAt ?? a.modifiedAt).compare(b.deletedAt ?? b.modifiedAt)
        }
        if comparison == .orderedSame { return a.id.uuidString < b.id.uuidString }
        return comparison == (ascending ? .orderedAscending : .orderedDescending)
    }

    private var sidebar: SidebarSummary {
        if let sidebarCache { return sidebarCache }
        let summary = SidebarSummary(notes: notes, folders: folders)
        sidebarCache = summary
        return summary
    }

    func count(in scope: NoteScope) -> Int { sidebar.count(in: scope) }

    func selectNote(_ id: UUID?) {
        guard selectedNoteID != id else { return }
        if let id {
            guard let note = notes.first(where: { $0.id == id }) else { return }
            if !visibleNotes.contains(where: { $0.id == id }) {
                scope = note.isDeleted ? .trash : .folder(note.folderID)
                query = ""
            }
        }
        editingID = nil
        selectedNoteID = id
        changed()
    }

    func selectScope(_ scope: NoteScope, preservingSelection: Bool = false) {
        self.scope = scope
        editingID = nil
        query = ""
        normalizeScope()
        if preservingSelection { reconcileSelection() }
        else { selectedNoteID = visibleNotes.first?.id }
        changed()
    }

    private func normalizeScope() {
        switch scope {
        case .folder(let id) where folder(id) == nil: scope = .all
        case .tag(let tag) where !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }): scope = .all
        default: break
        }
    }

    private func reconcileSelection() {
        let visible = visibleNotes
        if !visible.contains(where: { $0.id == selectedNoteID }) {
            selectedNoteID = visible.first?.id
            editingID = nil
        }
    }

    @discardableResult
    func createQuickNote() -> Note {
        if folder(NoteFolder.quickID) == nil {
            folders.append(NoteFolder(id: NoteFolder.quickID, name: NoteFolder.quickName))
        }
        return createNote(in: NoteFolder.quickID)
    }

    @discardableResult
    func createNote(in folderID: UUID? = nil) -> Note {
        var destination = NoteFolder.defaultID
        var initialText = ""
        if let folderID, folder(folderID)?.isSmart == false {
            destination = folderID
            scope = .folder(folderID)
        } else {
            switch scope {
            case .folder(let id) where folder(id)?.isSmart == false: destination = id
            case .tag(let tag): initialText = "#\(tag)"
            case .all: break
            default: scope = .folder(destination)
            }
        }
        return insert(NSAttributedString(string: initialText), into: destination)
    }

    private func insert(_ content: NSAttributedString, into folderID: UUID, key: NotePassword? = nil) -> Note {
        let now = Date()
        var note = Note(id: UUID(), folderID: folderID, createdAt: now, modifiedAt: now)
        note.summarize(content)
        note.salt = key?.salt
        keys[note.id] = key
        positions[note.id] = notes.count
        notes.append(note)
        pending[note.id] = NSAttributedString(attributedString: content)
        query = ""
        editingID = nil
        selectedNoteID = note.id
        changed()
        return note
    }

    func content(for id: UUID) -> NSAttributedString {
        let empty = NSAttributedString(string: "")
        guard let i = index(id), !notes[i].isLocked else { return empty }
        do {
            return try load(id)
        } catch {
            if unreadable.insert(id).inserted {
                report("Couldn’t read this note. The original was preserved. \(error.localizedDescription)")
            }
            return empty
        }
    }

    func isReadable(_ id: UUID) -> Bool {
        guard let i = index(id), !notes[i].isLocked, !unreadable.contains(id) else { return false }
        _ = content(for: id)
        return !unreadable.contains(id)
    }

    private func load(_ id: UUID, key: NotePassword? = nil) throws -> NSAttributedString {
        if key == nil, let body = pending[id] ?? cache.object(forKey: id as NSUUID) { return body }
        guard var bytes = try sealedPending[id] ?? store?.read(id.uuidString) else { throw LibraryError("Missing note data.") }
        if let password = key ?? keys[id] { bytes = try password.decrypt(bytes, id: id) }
        let body = try NSAttributedString.note(from: bytes)
        cache.setObject(body, forKey: id as NSUUID)
        unreadable.remove(id)
        return body
    }

    func updateContent(_ content: NSAttributedString, for id: UUID) {
        guard let index = index(id), !notes[index].isDeleted, !notes[index].isLocked,
              !unreadable.contains(id) else { return }
        let snapshot = NSAttributedString(attributedString: content)
        pending[id] = snapshot
        let original = notes[index]
        var updated = original
        updated.summarize(snapshot)
        updated.modifiedAt = Date()
        var previousList = listCache
        var previousSidebar = sidebarCache
        notes[index] = updated
        if original.tags == updated.tags {
            previousSidebar?.updateSmartFolders(from: original, to: updated)
            sidebarCache = previousSidebar
        }
        if selectedNoteID == id {
            editingID = id
            // The selected note stays visible while editing. Move just that row
            // instead of re-filtering and re-sorting the entire library per key.
            if let row = previousList?.firstIndex(where: { $0.id == id }), var list = previousList {
                previousList = nil
                if (row == 0 || precedes(list[row - 1], updated)) &&
                    (row + 1 == list.count || precedes(updated, list[row + 1])) {
                    list[row] = updated
                } else {
                    list.remove(at: row)
                    var low = 0, high = list.count
                    while low < high {
                        let mid = (low + high) / 2
                        if precedes(list[mid], updated) { low = mid + 1 }
                        else { high = mid }
                    }
                    list.insert(updated, at: low)
                }
                listCache = list
            }
        }
        changed()
    }

    private func changed() {
        dirty = true
        // Throttle rather than debounce to bound unsaved work during long edits.
        if saveTask == nil {
            saveTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
                self?.flush()
            }
        }
        onChange?()
    }

    func flush() {
        do { try save() } catch { report("Couldn’t save changes. \(error.localizedDescription)") }
    }

    private func save() throws {
        saveTask?.cancel()
        saveTask = nil
        guard dirty else { return }
        guard let store else { throw LibraryError("No writable library is available.") }
        var encoded = sealedPending
        for (id, content) in pending {
            let data = try content.noteData()
            if let key = keys[id] {
                encoded[id] = try key.encrypt(data, id: id)
            } else {
                guard let i = index(id), !notes[i].isProtected else {
                    throw LibraryError("An encrypted note could not be saved.")
                }
                encoded[id] = data
            }
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var updatedSummaries = [UUID: Note]()
        var summaries = [UUID: Data]()
        for var note in notes {
            if note.isProtected { note.redact() }
            if note != committedSummaries[note.id] {
                updatedSummaries[note.id] = note
                summaries[note.id] = try encoder.encode(note)
            }
        }
        let safeScope: NoteScope
        if case .tag = scope { safeScope = .all } else { safeScope = scope }
        let index = Index(version: 2, notes: nil, noteIDs: notes.map(\.id), folders: folders, sortOrder: sortOrder,
                          ascending: ascending, scope: safeScope, selectedNoteID: selectedNoteID)
        try store.commit(index: encoder.encode(index), summaries: summaries, bodies: encoded, removed: removed)
        committedSummaries.merge(updatedSummaries) { _, updated in updated }
        for id in removed { committedSummaries.removeValue(forKey: id) }
        for (id, body) in pending { cache.setObject(body, forKey: id as NSUUID) }
        pending.removeAll()
        sealedPending.removeAll()
        removed.removeAll()
        dirty = false
        lastError = nil
    }

    private func report(_ message: String) {
        guard message != lastError else { return }
        lastError = message
        onError?(message)
    }

    private func rebuildPositions() {
        positions = Dictionary(uniqueKeysWithValues: notes.enumerated().map { ($0.element.id, $0.offset) })
    }
    private func index(_ id: UUID) -> Int? { positions[id] }
    private func folder(_ id: UUID) -> NoteFolder? { folders.first { $0.id == id } }
}

extension NotesLibrary {
    func togglePin(_ id: UUID) {
        guard let i = index(id), !notes[i].isDeleted else { return }
        notes[i].isPinned.toggle()
        changed()
    }

    func moveNote(_ id: UUID, to folderID: UUID) {
        guard let i = index(id), folder(folderID)?.isSmart == false else { return }
        if notes[i].isDeleted { discardUndo(for: [id]) }
        notes[i].folderID = folderID
        notes[i].deletedAt = nil
        editingID = nil
        reconcileSelection()
        changed()
    }

    @discardableResult
    func duplicateNote(_ id: UUID) -> Note? {
        guard let i = index(id), !notes[i].isDeleted, !notes[i].isLocked else { return nil }
        let copy = content(for: id)
        guard !unreadable.contains(id) else { return nil }
        if !filtered(in: scope).contains(where: { $0.id == id }) { scope = .folder(notes[i].folderID) }
        return insert(copy, into: notes[i].folderID, key: keys[id])
    }

    func deleteNote(_ id: UUID) {
        guard let i = index(id), !notes[i].isDeleted else { return }
        let position = visibleNotes.firstIndex { $0.id == id } ?? 0
        deletions.append(Deletion(notes: [id: notes[i].folderID], folders: []))
        notes[i].deletedAt = Date()
        editingID = nil
        normalizeScope()
        if selectedNoteID == id {
            let next = visibleNotes
            selectedNoteID = next.isEmpty ? nil : next[min(position, next.count - 1)].id
        }
        changed()
    }

    func restoreNote(_ id: UUID) {
        guard let i = index(id), notes[i].isDeleted else { return }
        notes[i].deletedAt = nil
        if folder(notes[i].folderID) == nil { notes[i].folderID = NoteFolder.defaultID }
        discardUndo(for: [id])
        reconcileSelection()
        changed()
    }

    func permanentlyDeleteNote(_ id: UUID) {
        guard let i = index(id), notes[i].isDeleted else { return }
        purge([id])
    }

    func emptyTrash() {
        purge(Set(notes.filter(\.isDeleted).map(\.id)))
    }

    private func purgeExpiredTrash() {
        guard let deadline = Calendar.current.date(byAdding: .day, value: -30, to: Date()) else { return }
        purge(Set(notes.compactMap { note in
            guard let deleted = note.deletedAt, deleted < deadline else { return nil }
            return note.id
        }))
    }

    private func purge(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            pending.removeValue(forKey: id)
            sealedPending.removeValue(forKey: id)
            keys.removeValue(forKey: id)
            cache.removeObject(forKey: id as NSUUID)
            unreadable.remove(id)
        }
        removed.formUnion(ids)
        notes.removeAll { ids.contains($0.id) }
        rebuildPositions()
        discardUndo(for: ids)
        reconcileSelection()
        changed()
    }

    private func discardUndo(for ids: Set<UUID>) {
        deletions = deletions.compactMap { deletion in
            let remaining = deletion.notes.filter { !ids.contains($0.key) }
            if remaining.isEmpty && deletion.folders.isEmpty { return nil }
            return Deletion(notes: remaining, folders: deletion.folders)
        }
    }

    func undoDelete() {
        guard let deletion = deletions.popLast() else { return }
        for var original in deletion.folders {
            original.name = availableName(original.name, parentID: original.parentID)
            folders.append(original)
        }
        var restored: UUID?
        for (id, destination) in deletion.notes {
            guard let i = index(id), notes[i].isDeleted else { continue }
            notes[i].folderID = folder(destination) == nil ? NoteFolder.defaultID : destination
            notes[i].deletedAt = nil
            restored = id
        }
        editingID = nil
        query = ""
        if let restored, let i = index(restored) {
            scope = .folder(notes[i].folderID)
            selectedNoteID = restored
        } else if let first = deletion.folders.first {
            scope = .folder(first.id)
            selectedNoteID = nil
        }
        changed()
    }
}

extension NotesLibrary {
    @discardableResult
    func createFolder(named name: String, parentID: UUID? = nil, smartQuery: String? = nil) -> NoteFolder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let filter = smartQuery?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, filter?.isEmpty != true,
              parentID.map({ $0 != NoteFolder.quickID && folder($0)?.isSmart == false }) ?? true else { return nil }
        let result = NoteFolder(id: UUID(), name: availableName(trimmed, parentID: parentID),
                                parentID: parentID, smartQuery: filter)
        folders.append(result)
        selectScope(.folder(result.id))
        return result
    }

    private func availableName(_ requested: String, parentID: UUID?, excluding: UUID? = nil) -> String {
        let siblings = folders.filter { $0.parentID == parentID && $0.id != excluding }
        var result = requested
        var number = 2
        while (parentID == nil && result.localizedCaseInsensitiveCompare(NoteFolder.quickName) == .orderedSame) ||
                siblings.contains(where: { $0.name.localizedCaseInsensitiveCompare(result) == .orderedSame }) {
            result = "\(requested) \(number)"
            number += 1
        }
        return result
    }

    func renameFolder(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = folders.firstIndex(where: { $0.id == id }), !folders[i].isBuiltIn, !trimmed.isEmpty else { return }
        folders[i].name = availableName(trimmed, parentID: folders[i].parentID, excluding: id)
        changed()
    }

    func moveFolder(_ id: UUID, to parentID: UUID?) {
        guard let i = folders.firstIndex(where: { $0.id == id }), !folders[i].isBuiltIn else { return }
        if let parentID {
            guard parentID != NoteFolder.quickID, folder(parentID)?.isSmart == false, !subtree(id).contains(parentID) else { return }
        }
        folders[i].name = availableName(folders[i].name, parentID: parentID, excluding: id)
        folders[i].parentID = parentID
        changed()
    }

    private func subtree(_ id: UUID) -> Set<UUID> {
        var result = Set([id])
        var children = [id]
        while let parent = children.popLast() {
            for child in folders where child.parentID == parent && result.insert(child.id).inserted {
                children.append(child.id)
            }
        }
        return result
    }

    func deleteFolder(_ id: UUID) {
        guard let folder = folder(id), !folder.isBuiltIn else { return }
        let ids = subtree(id)
        var moved = [UUID: UUID]()
        let now = Date()
        for i in notes.indices where ids.contains(notes[i].folderID) {
            if !notes[i].isDeleted {
                moved[notes[i].id] = notes[i].folderID
                notes[i].deletedAt = now
            }
            notes[i].folderID = NoteFolder.defaultID
        }
        deletions.append(Deletion(notes: moved, folders: folders.filter { ids.contains($0.id) }))
        folders.removeAll { ids.contains($0.id) }
        editingID = nil
        normalizeScope()
        reconcileSelection()
        changed()
    }
}

extension NotesLibrary {
    func protectNote(_ id: UUID, password: String) throws {
        guard let i = index(id), !notes[i].isProtected, !notes[i].isDeleted else {
            throw LibraryError("This note can’t be locked.")
        }
        let key = try NotePassword(password)
        try rewriteProtection(at: i, with: key)
        redact(at: i)
        refreshAfterLock()
    }

    func unlockNote(_ id: UUID, password: String) throws {
        guard let i = index(id), notes[i].isLocked, let salt = notes[i].salt else { return }
        let key = try NotePassword(password, salt: salt)
        let body = try load(id, key: key)
        keys[id] = key
        notes[i].isLocked = false
        notes[i].summarize(body)
        onChange?()
    }

    func removeProtection(_ id: UUID) throws {
        guard let i = index(id), keys[id] != nil else {
            throw LibraryError("Unlock this note before removing its password.")
        }
        try rewriteProtection(at: i, with: nil)
        onChange?()
    }

    private func rewriteProtection(at i: Int, with key: NotePassword?) throws {
        let id = notes[i].id
        let previous = keys[id]
        pending[id] = try load(id)
        keys[id] = key
        notes[i].salt = key?.salt
        dirty = true
        do {
            try save()
        } catch {
            keys[id] = previous
            notes[i].salt = previous?.salt
            throw error
        }
    }

    func lockNote(_ id: UUID) {
        guard let i = index(id), keys[id] != nil else { return }
        redact(at: i)
        flush()
        refreshAfterLock()
    }

    func lockAll() {
        guard !keys.isEmpty else { return }
        for i in notes.indices where keys[notes[i].id] != nil {
            redact(at: i)
        }
        flush()
        refreshAfterLock()
    }

    private func redact(at i: Int) {
        let id = notes[i].id
        if let body = pending[id], let key = keys[id] {
            do {
                sealedPending[id] = try key.encrypt(body.noteData(), id: id)
                pending.removeValue(forKey: id)
            } catch {
                report("Couldn’t lock this note. \(error.localizedDescription)")
                return
            }
        }
        keys.removeValue(forKey: id)
        cache.removeObject(forKey: id as NSUUID)
        notes[i].redact()
    }

    private func refreshAfterLock() {
        query = ""
        editingID = nil
        normalizeScope()
        reconcileSelection()
        onChange?()
    }
}
