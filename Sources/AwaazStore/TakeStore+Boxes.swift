import AwaazCore
import Foundation
import GRDB

extension TakeStore {
    /// One app's, or one browser site's, remembered boxes as a row keeps them.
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
        let stored = StoredBoxes(name: memory.names[key], boxes: boxes)
        let json = String(decoding: try JSONEncoder().encode(stored), as: UTF8.self)
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO landing_boxes (key, json) VALUES (?, ?)
                    ON CONFLICT (key) DO UPDATE SET json = excluded.json
                    """,
                arguments: [key, json])
        }
    }

    /// Removes `key`'s boxes; an unknown key is not an error.
    public func forgetBoxes(_ key: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM landing_boxes WHERE key = ?", arguments: [key])
        }
    }
}
