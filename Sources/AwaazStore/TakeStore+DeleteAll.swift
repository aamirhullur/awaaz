import Darwin
import Foundation
import GRDB
import Synchronization
import os

// ADR 0007 D108
extension TakeStore {
    // ADR 0007 D14
    static let historyTables: Set<String> = [
        "takes", "fix_outcomes", "pending_fixes", "meetings", "meeting_speakers", "meeting_lines",
        "meeting_names", "meeting_marks", "meeting_bookmarks",
    ]

    /// Removes every take, fix outcome, pending fix and meeting in one transaction, and gives their space back; `removeDeletedAudio()` then removes the takes' sealed audio.
    public func deleteHistory() throws {
        try queue.replace(with: Self.kept)
        Log.store.info("Deleted all history")
    }

    private static func kept(of db: Database) throws -> DatabaseQueue {
        let kept = try DatabaseQueue(configuration: db.configuration)
        let schema = try String.fetchAll(
            db,
            sql: """
                SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT GLOB 'sqlite_*'
                ORDER BY type = 'table' DESC, rowid
                """)
        let tables = try String.fetchAll(
            db,
            sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT GLOB 'sqlite_*'
                """)
        try kept.write { copy in
            for sql in schema { try copy.execute(sql: sql) }
            for table in tables where !historyTables.contains(table) {
                try copyRows(of: table, from: db, to: copy)
            }
            try copy.execute(sql: "DELETE FROM sqlite_sequence")
            try copyRows(of: "sqlite_sequence", from: db, to: copy)
        }
        return kept
    }

    private static func copyRows(of table: String, from db: Database, to copy: Database) throws {
        let name = table.quotedDatabaseIdentifier
        let select = try db.makeStatement(sql: "SELECT rowid, * FROM \(name) ORDER BY rowid")
        let columns = ["rowid"] + select.columnNames.dropFirst().map(\.quotedDatabaseIdentifier)
        let marks = columns.map { _ in "?" }.joined(separator: ", ")
        let insert = try copy.makeStatement(
            sql: "INSERT INTO \(name) (\(columns.joined(separator: ", "))) VALUES (\(marks))")
        let rows = try Row.fetchCursor(select)
        while let row = try rows.next() {
            try insert.execute(arguments: StatementArguments(row.databaseValues))
        }
    }

    /// Removes the sealed audio no take names, holding the store only while it lists the files; tries every file, then throws the first failure.
    public func removeDeletedAudio(listed: () -> Void = {}) throws {
        var files: [URL] = []
        try queue.inTransaction(.immediate) { db in
            let claimed = Set(
                try String.fetchAll(
                    db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
            files = try sealedAudioFiles().filter {
                !claimed.contains("\(Self.takesDirectoryName)/\($0.lastPathComponent)")
            }
            resaved.withLock { $0 = [] }
            return .commit
        }
        listed()
        var firstFailure: POSIXError?
        for file in files {
            let code = resaved.withLock { resaved in
                guard !resaved.contains(file.lastPathComponent) else { return Int32(0) }
                return unlink(file.path(percentEncoded: false)) == 0 ? 0 : errno
            }
            guard code != 0, code != ENOENT else { continue }
            let error = POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            firstFailure = firstFailure ?? error
            Log.store.error(
                "sealed audio \(file.lastPathComponent, privacy: .public) not removed: \(error)")
        }
        if let firstFailure { throw firstFailure }
    }

    /// Cuts off the deleted pages a crash left past the end of the database, between the commit of `deleteHistory()` and the cut that follows it.
    func cutDeletedPages() throws {
        guard sweepsAudio else { return }
        let path = directory.appending(path: Self.databaseName).path(percentEncoded: false)
        do {
            try queue.inTransaction(.immediate) { db in
                let pages = try Int64.fetchOne(db, sql: "PRAGMA page_count") ?? 0
                let pageSize = try Int64.fetchOne(db, sql: "PRAGMA page_size") ?? 0
                var file = stat()
                guard pages > 0, pageSize > 0, stat(path, &file) == 0,
                    file.st_size > pages * pageSize
                else { return .commit }
                guard truncate(path, pages * pageSize) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                Log.store.notice("cut deleted pages a crash left in the database")
                return .commit
            }
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            Log.store.notice("deleted pages not looked for while another connection writes")
        }
    }
}
