import Foundation
import GRDB
import os

extension TakeStore {
    /// The folder in the store's directory for files that never outlive a launch.
    public static let scratchDirectoryName = "tmp"

    // ADR 0007 D123
    func moment() throws -> TakeStore {
        let scratch = directory.appending(path: Self.scratchDirectoryName)
        try FileManager.default.createDirectory(
            at: scratch, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let copy = scratch.appending(path: "export-\(UUID().uuidString).sqlite")
        defer {
            do {
                try removeIfPresent(copy)
            } catch {
                Log.store.error("Could not remove the export's copy of the store: \(error)")
            }
        }
        let database = directory.appending(path: Self.databaseName)
        return TakeStore(
            self,
            reading: try queue.copy(
                database.path(percentEncoded: false), to: copy.path(percentEncoded: false)))
    }

    func takeIDs() throws -> [UUID] {
        try ids("SELECT id FROM takes ORDER BY startedAt DESC, createdAt DESC")
    }

    func meetingIDs() throws -> [UUID] {
        try ids("SELECT id FROM meetings ORDER BY startedAt DESC, id DESC")
    }

    func missingTakes(in ids: [UUID]) throws -> [UUID] {
        let list = try TakeRow.json(ids.map(\.uuidString))
        return try queue.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT value FROM json_each(?) AS asked
                    WHERE NOT EXISTS (SELECT 1 FROM takes WHERE id = asked.value)
                    ORDER BY asked.key
                    """, arguments: [list])
        }.compactMap(UUID.init(uuidString:))
    }

    func takes(ids: [UUID]) throws -> [TakeRecord] {
        try queue.read { db in
            try ids.map { id in
                guard let row = try TakeRow.fetchOne(db, key: id.uuidString) else {
                    throw TakeStoreError.notFound(id)
                }
                return try row.record()
            }
        }
    }

    private func ids(_ sql: String) throws -> [UUID] {
        try queue.read { db in try String.fetchAll(db, sql: sql) }.map { id in
            guard let uuid = UUID(uuidString: id) else {
                throw TakeStoreError.corruptRow(id: id, reason: "id is not a UUID")
            }
            return uuid
        }
    }
}
