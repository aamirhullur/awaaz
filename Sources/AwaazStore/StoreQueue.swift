import AwaazCore
import Dispatch
import GRDB
import Synchronization
import os

// ADR 0012 D73
final class StoreQueue: Sendable {
    private let wanted = Atomic(0)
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

    // ADR 0007 D124
    func giveWay() throws {
        waitForOthers()
        guard !isClosing else { throw TakeStoreError.closed }
    }

    // ADR 0007 D99
    var isWanted: Bool { wanted.load(ordering: .relaxed) > 0 }

    private func queued<T>(_ access: () throws -> T) throws -> T {
        wanted.add(1, ordering: .relaxed)
        defer { wanted.subtract(1, ordering: .relaxed) }
        return try open(access)
    }

    func read<T>(_ value: (Database) throws -> T) throws -> T {
        try queued { try database.read(value) }
    }

    func write<T>(_ updates: (Database) throws -> T) throws -> T {
        try queued { try database.write(updates) }
    }

    @discardableResult
    func execute(_ sql: SQL) throws -> Int {
        try write { db -> Int in
            try db.execute(literal: sql)
            return db.changesCount
        }
    }

    func execute(_ sql: SQL, orThrow missing: TakeStoreError) throws {
        guard try execute(sql) > 0 else { throw missing }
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
        try queued { try database.inTransaction(kind, updates) }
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
