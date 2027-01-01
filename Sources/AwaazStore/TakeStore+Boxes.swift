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
        guard let boxes = memory.boxes[key] else { return try forgetBoxes(key) }
        try queue.write { db in try Self.save(key, boxes, name: memory.names[key], in: db) }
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
                for (key, boxes) in legacy.boxes {
                    try Self.save(key, boxes, name: legacy.names[key], in: db)
                }
            }
            try db.execute(
                sql: "INSERT INTO imports (name) VALUES (?)", arguments: [Self.legacyBoxesImport])
        }
    }

    private static let legacyBoxesImport = "landing_boxes"

    private static func save(
        _ key: String, _ boxes: [BoxMemory.Box], name: String?, in db: Database
    ) throws {
        let json = try TakeRow.json(StoredBoxes(name: name, boxes: boxes))
        try db.execute(
            sql: """
                INSERT INTO landing_boxes (key, json) VALUES (?, ?)
                ON CONFLICT (key) DO UPDATE SET json = excluded.json
                """,
            arguments: [key, json])
    }

    /// Removes `key`'s boxes; an unknown key is not an error.
    public func forgetBoxes(_ key: String) throws {
        try queue.execute("DELETE FROM landing_boxes WHERE key = \(key)")
    }
}
