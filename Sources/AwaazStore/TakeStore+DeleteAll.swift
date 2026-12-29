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
        try queue.replace { db in
            // ADR 0007 D121
            listed.withLock { $0 = ListedMeetings() }
            return try Self.kept(of: db)
        }
        Log.store.info("Deleted all history")
    }

    private static func kept(of db: Database) throws -> DatabaseQueue {
        let kept = try DatabaseQueue(configuration: db.configuration)
        let schema = try String.fetchAll(
            db,
            sql: """
                SELECT sql FROM main.sqlite_master WHERE sql IS NOT NULL AND name NOT GLOB 'sqlite_*'
                ORDER BY type = 'table' DESC, rowid
                """)
        let tables = try String.fetchAll(
            db,
            sql: """
                SELECT name FROM main.sqlite_master WHERE type = 'table' AND name NOT GLOB 'sqlite_*'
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
        let select = try db.makeStatement(sql: "SELECT rowid, * FROM main.\(name) ORDER BY rowid")
        let columns = ["rowid"] + select.columnNames.dropFirst().map(\.quotedDatabaseIdentifier)
        let marks = columns.map { _ in "?" }.joined(separator: ", ")
        let insert = try copy.makeStatement(
            sql: "INSERT INTO \(name) (\(columns.joined(separator: ", "))) VALUES (\(marks))")
        let rows = try Row.fetchCursor(select)
        while let row = try rows.next() {
            try insert.execute(arguments: StatementArguments(row.databaseValues))
        }
    }

    /// Removes the sealed audio no take names, holding the store only while it reads which files the takes name; tries every file, then throws the first failure.
    public func removeDeletedAudio(betweenSteps: () -> Void = {}) throws {
        let listed = try sealedAudioFiles()
        betweenSteps()
        defer { savedMeanwhile.withLock { $0 = nil } }
        var claimed: Set<String> = []
        try queue.inTransaction(.immediate) { db in
            claimed = Set(
                try String.fetchAll(
                    db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
            savedMeanwhile.withLock { $0 = [] }
            return .commit
        }
        betweenSteps()
        let files = listed.map { Self.takesPrefix + $0 }.filter { !claimed.contains($0) }
            .map { directory.appending(path: $0) }
        var firstFailure: POSIXError?
        for file in files {
            let code = savedMeanwhile.withLock { saved in
                guard saved?.contains(file.lastPathComponent) != true else { return Int32(0) }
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

    // ADR 0007 D108
    func cutDeletedPages(_ cutting: (_ file: String, _ size: off_t) -> Int32) {
        guard sweepsAudio else { return }
        let path = directory.appending(path: Self.databaseName).path(percentEncoded: false)
        do {
            try queue.inTransaction(.immediate) { db in
                let pages = try Int64.fetchOne(db, sql: "PRAGMA page_count") ?? 0
                let pageSize = try Int64.fetchOne(db, sql: "PRAGMA page_size") ?? 0
                var file = stat()
                guard pages > 0, pageSize > 0, stat(path, &file) == 0,
                    file.st_size > pages * pageSize,
                    try String.fetchOne(db, sql: "PRAGMA journal_mode") == "delete"
                else { return .commit }
                guard cutting(path, pages * pageSize) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                Log.store.notice("cut deleted pages a crash left in the database")
                return .commit
            }
        } catch {
            Log.store.error("deleted pages not cut, tried again at the next open: \(error)")
        }
    }
}
