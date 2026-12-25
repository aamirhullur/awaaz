import AwaazCore
import Dispatch
import GRDB
import Synchronization
import os

// ADR 0012 D73
final class StoreQueue: Sendable {
    private let database: DatabaseQueue
    private let closed = OSAllocatedUnfairLock(initialState: false)
    private let closing = Atomic(false)
    // ADR 0007 D122
    private let accesses = DispatchGroup()

    /// Whether `close()` was asked for, so long work off the queue can end.
    var isClosing: Bool { closing.load(ordering: .relaxed) }

    // ADR 0007 D122
    /// Returns once no access runs or waits its turn, so work done in many short accesses never keeps a longer waiting one out. Never call it inside an access.
    func waitForOthers() {
        accesses.wait()
    }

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
        closing.store(true, ordering: .relaxed)
        try closed.withLockUnchecked { closed in
            guard !closed else { return }
            try database.close()
            closed = true
        }
    }

    private func open<T>(_ access: () throws -> T) throws -> T {
        accesses.enter()
        defer { accesses.leave() }
        return try closed.withLockUnchecked { closed in
            guard !closed else { throw TakeStoreError.closed }
            return try access()
        }
    }
}
