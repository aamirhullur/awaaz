import AwaazCore
import GRDB
import Synchronization
import os

// ADR 0012 D73
final class StoreQueue: Sendable {
    private let database: DatabaseQueue
    private let closed = OSAllocatedUnfairLock(initialState: false)
    private let waiting = Atomic(0)

    // ADR 0007 D99
    var hasWaiter: Bool { waiting.load(ordering: .relaxed) > 0 }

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

    func close() throws {
        try closed.withLockUnchecked { closed in
            guard !closed else { return }
            try database.close()
            closed = true
        }
    }

    private func open<T>(_ access: () throws -> T) throws -> T {
        waiting.add(1, ordering: .relaxed)
        return try closed.withLockUnchecked { closed in
            waiting.subtract(1, ordering: .relaxed)
            guard !closed else { throw TakeStoreError.closed }
            return try access()
        }
    }
}
