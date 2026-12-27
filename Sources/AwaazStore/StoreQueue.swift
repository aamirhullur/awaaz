import AwaazCore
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

    // ADR 0007 D108
    func replace(with kept: (Database) throws -> DatabaseQueue) throws {
        try open {
            try database.writeWithoutTransaction { db in
                try kept(db).read { try $0.backup(to: db) }
            }
        }
    }

    func inTransaction(
        _ kind: Database.TransactionKind? = nil,
        _ updates: (Database) throws -> Database.TransactionCompletion
    ) throws {
        try open { try database.inTransaction(kind, updates) }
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
