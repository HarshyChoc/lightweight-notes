import Foundation
import SQLite3

struct LibraryError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

/// Keep individual summaries and rich data out of the index. A single transaction
/// commits the revised index and changed notes together, including on a password change.
final class LibraryStore {
    private var handle: OpaquePointer?
    private var dataVersion: Int32 = 0

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent("Notes.sqlite").path
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw failure
        }
        sqlite3_busy_timeout(handle, 750)
        try execute("""
            PRAGMA journal_mode = DELETE;
            PRAGMA synchronous = FULL;
            PRAGMA secure_delete = ON;
            CREATE TABLE IF NOT EXISTS documents (id TEXT PRIMARY KEY, bytes BLOB NOT NULL);
            """)
        dataVersion = try version()
    }

    deinit { sqlite3_close(handle) }

    private var failure: LibraryError {
        LibraryError(String(cString: sqlite3_errmsg(handle)))
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
    }

    private func prepare(_ sql: String, id: String? = nil) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure
        }
        if let id, sqlite3_bind_text(statement, 1, id, -1, transient) != SQLITE_OK {
            sqlite3_finalize(statement)
            throw failure
        }
        return statement
    }

    private var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func version() throws -> Int32 {
        let statement = try prepare("PRAGMA data_version")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw failure }
        return sqlite3_column_int(statement, 0)
    }

    func read(_ id: String) throws -> Data? {
        let statement = try prepare("SELECT bytes FROM documents WHERE id = ?", id: id)
        defer { sqlite3_finalize(statement) }
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW:
            guard let pointer = sqlite3_column_blob(statement, 0) else {
                throw LibraryError("The saved document could not be read.")
            }
            return Data(bytes: pointer, count: Int(sqlite3_column_bytes(statement, 0)))
        default: throw failure
        }
    }

    func readIndex() throws -> Data? {
        if let index = try read("index") { return index }
        // A new database is empty. Never initialize over orphaned note bodies.
        let statement = try prepare("SELECT 1 FROM documents LIMIT 1")
        defer { sqlite3_finalize(statement) }
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW: throw LibraryError("The existing library is missing its index.")
        default: throw failure
        }
    }

    func readSummaries() throws -> [UUID: Note] {
        let statement = try prepare("SELECT bytes FROM documents WHERE id GLOB 'summary:*'")
        defer { sqlite3_finalize(statement) }
        let decoder = PropertyListDecoder()
        var result = [UUID: Note]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                guard let pointer = sqlite3_column_blob(statement, 0) else {
                    throw LibraryError("A saved note summary is unreadable.")
                }
                let data = Data(bytes: pointer, count: Int(sqlite3_column_bytes(statement, 0)))
                let note = try decoder.decode(Note.self, from: data)
                guard result.updateValue(note, forKey: note.id) == nil else {
                    throw LibraryError("The library contains duplicate note identifiers.")
                }
            default: throw failure
            }
        }
    }

    private func write(_ bytes: Data, id: String) throws {
        let statement = try prepare("INSERT OR REPLACE INTO documents (id, bytes) VALUES (?, ?)", id: id)
        defer { sqlite3_finalize(statement) }
        let result = bytes.withUnsafeBytes { buffer in
            sqlite3_bind_blob64(statement, 2, buffer.baseAddress, UInt64(buffer.count), transient)
        }
        guard result == SQLITE_OK, sqlite3_step(statement) == SQLITE_DONE else { throw failure }
    }

    func commit(index: Data, summaries: [UUID: Data], bodies: [UUID: Data], removed: Set<UUID>) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            // A second process must not silently replace a more recent index.
            guard try version() == dataVersion else {
                throw LibraryError("Another copy of Lightweight Notes has changed this library. Copy your edits before reopening the app.")
            }
            try write(index, id: "index")
            for (id, data) in summaries { try write(data, id: "summary:" + id.uuidString) }
            for (id, data) in bodies { try write(data, id: id.uuidString) }
            for id in removed {
                let statement = try prepare("DELETE FROM documents WHERE id IN (?1, 'summary:' || ?1)", id: id.uuidString)
                defer { sqlite3_finalize(statement) }
                guard sqlite3_step(statement) == SQLITE_DONE else { throw failure }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}
