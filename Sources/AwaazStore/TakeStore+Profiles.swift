import AwaazCore
import Foundation
import GRDB

extension TakeStore {
    /// Every saved app profile, sorted by id; the built-in defaults live in AwaazCore.
    public func profiles() throws -> [AppProfile] {
        try queue.read { db in
            try String.fetchAll(db, sql: "SELECT json FROM app_profiles ORDER BY id").map {
                try JSONDecoder().decode(AppProfile.self, from: Data($0.utf8))
            }
        }
    }

    /// Inserts a profile, or replaces the one with the same id.
    public func saveProfile(_ profile: AppProfile) throws {
        let json = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO app_profiles (id, json) VALUES (?, ?)
                    ON CONFLICT (id) DO UPDATE SET json = excluded.json
                    """,
                arguments: [profile.id, json])
        }
    }

    /// Removes a profile; an unknown id is not an error.
    public func deleteProfile(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM app_profiles WHERE id = ?", arguments: [id])
        }
    }
}
