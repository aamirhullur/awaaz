import Foundation
import GRDB

extension Row {
    // ADR 0007 D56
    func date(_ column: String) -> Date? {
        (self[column] as Double?).map(Date.init(timeIntervalSinceReferenceDate:))
    }

    func uuid(_ column: String) -> UUID? {
        (self[column] as String?).flatMap(UUID.init(uuidString:))
    }
}

extension UUID {
    init(stored text: String, as column: String = "id") throws {
        guard let id = UUID(uuidString: text) else {
            throw TakeStoreError.corruptRow(id: text, reason: "\(column) is not a UUID")
        }
        self = id
    }
}

extension TakeStore {
    // ADR 0007 D123
    static func list(of ids: [UUID]) throws -> SQL {
        let json = try TakeRow.json(ids.map(\.uuidString))
        return "(SELECT value FROM json_each(\(json)))"
    }
}
