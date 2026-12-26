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

    var isClosing: Bool { closing.load(ordering: .relaxed) }

    // ADR 0007 D122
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
        let asked = ContinuousClock.now
        return try closed.withLockUnchecked { closed in
            let got = ContinuousClock.now
            defer { StoreTrace.note(asked: asked, got: got) }
            guard !closed else { throw TakeStoreError.closed }
            return try access()
        }
    }
}
