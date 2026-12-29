import Darwin
import Foundation
import GRDB

extension StoreQueue {
    // ADR 0007 D123
    func copy(
        _ source: String, to path: String,
        cloning: (_ from: String, _ to: String) -> Int32 = { clonefile($0, $1, 0) }
    ) throws -> StoreQueue {
        var configuration = try read { db in
            _ = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sqlite_master")
            guard cloning(source, path) != 0 else { return db.configuration }
            let code = errno
            guard code == ENOTSUP else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            let target = try DatabaseQueue(path: path, configuration: db.configuration)
            try target.writeWithoutTransaction { try db.backup(to: $0) }
            try target.close()
            return db.configuration
        }
        configuration.readonly = true
        return StoreQueue(try DatabaseQueue(path: path, configuration: configuration))
    }
}
