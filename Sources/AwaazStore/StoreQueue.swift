import AwaazCore
import Darwin
import Foundation
import GRDB
import os

// ADR 0012 D73
final class StoreQueue: Sendable {
    private let database: DatabaseQueue
    private let closed = OSAllocatedUnfairLock(initialState: false)

    init(_ database: DatabaseQueue) {
        self.database = database
    }

    func read<T>(_ value: (Database) throws -> T) throws -> T {
        try open { try database.read(value) }
    }

    func write<T>(_ updates: (Database) throws -> T) throws -> T {
        try open { try database.write(updates) }
    }

    func write<T: Sendable>(
        _ updates: @escaping @Sendable (Database) throws -> T
    ) async throws -> T {
        try await Blocking.run(on: .global(qos: .userInitiated)) { try self.write(updates) }
    }

    func inTransaction(
        _ kind: Database.TransactionKind? = nil,
        _ updates: (Database) throws -> Database.TransactionCompletion
    ) throws {
        try open { try database.inTransaction(kind, updates) }
    }

    // ADR 0007 D123
    func copy(
        to path: String,
        cloning: (_ from: String, _ to: String) -> Int32 = { clonefile($0, $1, 0) }
    ) throws -> StoreQueue {
        var configuration = database.configuration
        try open {
            let cloned = try database.read { db in
                _ = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sqlite_master")
                guard cloning(database.path, path) != 0 else { return true }
                let code = errno
                guard code == ENOTSUP else {
                    throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                }
                return false
            }
            guard !cloned else { return }
            let target = try DatabaseQueue(path: path, configuration: configuration)
            try database.backup(to: target)
            try target.close()
        }
        configuration.readonly = true
        return StoreQueue(try DatabaseQueue(path: path, configuration: configuration))
    }

    func close() throws {
        try closed.withLockUnchecked { closed in
            guard !closed else { return }
            try database.close()
            closed = true
        }
    }

    private func open<T>(_ access: () throws -> T) throws -> T {
        try closed.withLockUnchecked { closed in
            guard !closed else { throw TakeStoreError.closed }
            return try access()
        }
    }
}
