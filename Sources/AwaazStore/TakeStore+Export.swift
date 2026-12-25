import Foundation
import GRDB
import os

extension TakeStore {
    /// The folder in the store's directory for files that never outlive a launch.
    public static let scratchDirectoryName = "tmp"

    // ADR 0007 D123
    /// The store as it is now, for reading only, on a copy of the database that later writes to this store do not reach and that keeps none of them waiting; the audio stays this store's own.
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
        return TakeStore(
            self, reading: try queue.copy(to: copy.path(percentEncoded: false)))
    }

    /// Every take's id, newest first.
    func takeIDs() throws -> [UUID] {
        try ids("SELECT id FROM takes ORDER BY startedAt DESC, createdAt DESC")
    }

    /// Every meeting's id, newest first.
    func meetingIDs() throws -> [UUID] {
        try ids("SELECT id FROM meetings ORDER BY startedAt DESC, id DESC")
    }

    /// The first of `ids` that no take has, or nil.
    func missingTake(in ids: [UUID]) throws -> UUID? {
        try queue.read { db in
            try ids.first { try !TakeRow.exists(db, key: $0.uuidString) }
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
