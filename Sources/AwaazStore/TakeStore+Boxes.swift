import AwaazCore
import Foundation
import GRDB

extension TakeStore {
    private struct StoredBoxes: Codable {
        var name: String?
        var boxes: [BoxMemory.Box]
    }

    /// Every remembered box, keyed by app or by browser and site.
    public func boxMemory() throws -> BoxMemory {
        try queue.read { db in
            var boxes: [String: [BoxMemory.Box]] = [:]
            var names: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT key, json FROM landing_boxes") {
                let key: String = row["key"]
                let json: String = row["json"]
                let stored = try JSONDecoder().decode(StoredBoxes.self, from: Data(json.utf8))
                boxes[key] = stored.boxes
                if let name = stored.name { names[key] = name }
            }
            return BoxMemory(boxes: boxes, names: names)
        }
    }

    /// Keeps `key`'s boxes as `memory` has them, or removes them when it has none.
    public func saveBoxes(_ key: String, from memory: BoxMemory) throws {
        guard memory.boxes[key] != nil else { return try forgetBoxes(key) }
        try queue.write { db in try Self.save(key, from: memory, in: db) }
    }

    // ADR 0007 D116
    /// Takes in the boxes an earlier build kept in preferences, the first time it is asked only.
    public func importLegacyBoxes(_ legacy: BoxMemory?) throws {
        try queue.write { db in
            let done = try Bool.fetchOne(
                db, sql: "SELECT EXISTS (SELECT 1 FROM imports WHERE name = ?)",
                arguments: [Self.legacyBoxesImport])
            guard done != true else { return }
            if let legacy {
                for key in legacy.boxes.keys { try Self.save(key, from: legacy, in: db) }
            }
            try db.execute(
                sql: "INSERT INTO imports (name) VALUES (?)", arguments: [Self.legacyBoxesImport])
        }
    }

    private static let legacyBoxesImport = "landing_boxes"

    private static func save(_ key: String, from memory: BoxMemory, in db: Database) throws {
        guard let boxes = memory.boxes[key] else { return }
        let stored = StoredBoxes(name: memory.names[key], boxes: boxes)
        let json = String(decoding: try JSONEncoder().encode(stored), as: UTF8.self)
        try db.execute(
            sql: """
                INSERT INTO landing_boxes (key, json) VALUES (?, ?)
                ON CONFLICT (key) DO UPDATE SET json = excluded.json
                """,
            arguments: [key, json])
    }

    /// Removes `key`'s boxes; an unknown key is not an error.
    public func forgetBoxes(_ key: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM landing_boxes WHERE key = ?", arguments: [key])
        }
    }
}
