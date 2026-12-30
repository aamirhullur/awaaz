import AwaazCore
import Darwin
import Dispatch
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

// ADR 0007 D122
@Suite struct HousekeepingStressTests {
    struct Dice: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    static let ancient = TakeRetentionStoreTests.now.addingTimeInterval(-8_000 * 86_400)

    static func audio(of id: UUID) -> Data {
        Data(String(repeating: id.uuidString, count: 20).utf8)
    }

    static func unlessBusy(_ access: () throws -> Void) throws -> Bool {
        do {
            try access()
            return true
        } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
            return false
        }
    }

    static func onAThread(_ group: DispatchGroup, _ body: @escaping @Sendable () -> Void) {
        group.enter()
        Thread.detachNewThread {
            body()
            group.leave()
        }
    }

    static func save(_ id: UUID, daysAgo: Double = 1, in store: TakeStore) throws -> Bool {
        let started = TakeRetentionStoreTests.now.addingTimeInterval(-daysAgo * 86_400)
        return try unlessBusy {
            try store.save(
                TakeStoreTests.record(id: id, startedAt: started), audioData: audio(of: id))
        }
    }

    static func saveOnceFree(_ id: UUID, in store: TakeStore) throws {
        while try !save(id, in: store) {}
    }

    static func loseRow(_ id: UUID, in store: TakeStore) throws -> Bool {
        try unlessBusy {
            try store.queue.write { db in
                try db.execute(sql: "DELETE FROM takes WHERE id = ?", arguments: [id.uuidString])
            }
        }
    }

    static func sweep(_ store: TakeStore, beforeRemoving: () -> Void = {}) throws {
        _ = try unlessBusy {
            _ = try store.sweepUnclaimedAudio(among: store.sealedAudioFiles()) { reached in
                if reached == .removing { beforeRemoving() }
            }
        }
    }

    final class Steps: Sendable {
        private let state = Mutex((taken: 0, isOver: false))
        private let changed = DispatchSemaphore(value: 0)

        var isOver: Bool { state.withLock { $0.isOver } }

        func take() {
            state.withLock { $0.taken += 1 }
            changed.signal()
        }

        func end() {
            state.withLock { $0.isOver = true }
            changed.signal()
        }

        func waitForMore(_ count: Int) {
            let wanted = state.withLock { $0.taken } + count
            while state.withLock({ !$0.isOver && $0.taken < wanted }) { changed.wait() }
        }
    }

    static func work(
        _ seed: UInt64, steps: Int, in store: TakeStore, onStep: () -> Void
    ) throws -> [UUID] {
        var dice = Dice(state: seed)
        var kept: [UUID] = []
        var gone: [UUID] = []
        for _ in 0..<steps {
            defer { onStep() }
            switch Int.random(in: 0..<10, using: &dice) {
            case 0..<3:
                let id = UUID()
                try saveOnceFree(id, in: store)
                kept.append(id)
            case 3..<5 where !kept.isEmpty:
                let at = Int.random(in: 0..<kept.count, using: &dice)
                let id = kept[at]
                if try unlessBusy({ try store.delete(id: id) }) { gone.append(kept.remove(at: at)) }
            case 5 where !kept.isEmpty:
                let at = Int.random(in: 0..<kept.count, using: &dice)
                if try loseRow(kept[at], in: store) { gone.append(kept.remove(at: at)) }
            case 6..<8 where !gone.isEmpty:
                let at = Int.random(in: max(0, gone.count - 2)..<gone.count, using: &dice)
                try saveOnceFree(gone[at], in: store)
                kept.append(gone.remove(at: at))
            case 8:
                _ = try save(UUID(), daysAgo: 9_000, in: store)
            default:
                _ = try unlessBusy { _ = try store.deleteTakes(startedBefore: ancient) }
            }
            guard let id = kept.randomElement(using: &dice) else { continue }
            _ = try unlessBusy {
                let found = try store.audio(for: id)
                guard found == audio(of: id) else { throw TakeStoreError.noAudio(id) }
            }
        }
        return kept
    }

    @Test(arguments: [UInt64(1), 2, 3, 4])
    func freeThreadsNeverLoseATakesAudio(seed: UInt64) throws {
        try withTemporaryDirectory { directory in
            let seeded = try HousekeepingTests.Seeded(in: directory)
            let store = seeded.store
            let beside = try seeded.beside()
            let kept = Mutex<[UUID]>([])
            let failures = Mutex<[String]>([])
            let steps = Steps()
            let workers = DispatchGroup()
            let sweepers = DispatchGroup()
            for worker in 0..<4 {
                let used = worker == 3 ? beside : store
                Self.onAThread(workers) {
                    do {
                        let mine = try Self.work(
                            seed &* 1_000 &+ UInt64(worker), steps: 60, in: used, onStep: steps.take
                        )
                        kept.withLock { $0 += mine }
                    } catch { failures.withLock { $0.append("worker \(worker): \(error)") } }
                }
            }
            for housekeeping in [true, false] {
                Self.onAThread(sweepers) {
                    repeat {
                        do {
                            if housekeeping {
                                store.keepHouse()
                            } else {
                                try Self.sweep(store) { steps.waitForMore(12) }
                            }
                        } catch { failures.withLock { $0.append("sweep: \(error)") } }
                    } while !steps.isOver
                }
            }
            workers.wait()
            steps.end()
            sweepers.wait()

            #expect(failures.withLock { $0 } == [])
            try store.deleteTakes(startedBefore: Self.ancient)
            let ids = kept.withLock { $0 }
            #expect(!ids.isEmpty)
            for id in ids { #expect(try store.audio(for: id) == Self.audio(of: id)) }
            for (id, data) in seeded.audio { #expect(try store.audio(for: id) == data) }
            let owners = Set(ids).union(seeded.audio.keys)
            #expect(Set(try store.takes(limit: 1_000).map(\.id)) == owners)
            #expect(
                try HousekeepingTests.names(in: store)
                    == Set(owners.map { "\($0.uuidString).m4a.enc" }))
        }
    }

    static func reopened(_ path: String, key: String) throws -> TakeStore {
        let bytes = try #require(Data(base64Encoded: key))
        return try TakeStore(
            directory: URL(filePath: path), custody: InMemoryKeyCustody(key: DataKey(data: bytes)))
    }

    static func end() -> Never {
        kill(getpid(), SIGKILL)
        while true {}
    }

    static func dieKeepingHouse(in path: String, key: String, at point: String, hit: Int) throws {
        var hits = 0
        try reopened(path, key: key).keepHouse { reached in
            guard reached.rawValue == point else { return }
            hits += 1
            if hits == hit { end() }
        }
    }

    static func withDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    static func expectSound(_ store: TakeStore) throws {
        let integrity = try store.queue.read { db in
            try String.fetchAll(db, sql: "PRAGMA integrity_check")
        }
        #expect(integrity == ["ok"])
    }

    static let ends: [(HousekeepingPoint, Int)] = [
        (.walking, 1), (.walking, 13), (.listed, 1), (.readingClaims, 1), (.readingClaims, 2),
        (.removing, 1), (.removed, 1), (.removed, 7), (.removed, 21),
    ]

    @Test(arguments: ends)
    func anEndAnywhereLosesNothingAndTheNextRunFinishes(
        point: HousekeepingPoint, hit: Int
    ) async throws {
        try await Self.withDirectory { directory in
            let seeded = try HousekeepingTests.Seeded(in: directory)
            try seeded.store.close()
            let takes = seeded.store.directory.appending(path: "takes")
            for name in try HousekeepingTests.names(in: seeded.store) {
                #expect(chmod(takes.appending(path: name).path(percentEncoded: false), 0o644) == 0)
            }
            let path = seeded.store.directory.path(percentEncoded: false)
            let key = seeded.key.data.base64EncodedString()
            let name = point.rawValue
            await #expect(processExitsWith: ExitTest.Condition.signal(SIGKILL)) {
                [
                    path = path as String, key = key as String, name = name as String,
                    hit = hit as Int
                ]
                in
                try HousekeepingStressTests.dieKeepingHouse(in: path, key: key, at: name, hit: hit)
            }

            let store = try Self.reopened(path, key: key)
            try Self.expectSound(store)
            for (id, data) in seeded.audio { #expect(try store.audio(for: id) == data) }
            let left = seeded.strays.count + 1 - (point == .removed ? hit : 0)
            #expect(try HousekeepingTests.names(in: store).count == seeded.audio.count + left)
            #expect(store.keepHouse() == left)
            #expect(
                try HousekeepingTests.names(in: store)
                    == Set(seeded.audio.keys.map { "\($0.uuidString).m4a.enc" }))
            for name in try HousekeepingTests.names(in: store) {
                #expect(try posixPermissions(of: takes.appending(path: name)) == 0o600)
            }
            for (id, data) in seeded.audio { #expect(try store.audio(for: id) == data) }
        }
    }

    static func dieAtWork(in path: String, key: String, after saves: Int) throws {
        let store = try reopened(path, key: key)
        let total = Mutex(0)
        let log = Darwin.open("\(path)/../saved", O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o600)
        let threads = DispatchGroup()
        for _ in 0..<3 {
            onAThread(threads) {
                var last: UUID?
                while true {
                    let id = UUID()
                    guard (try? save(id, in: store)) == true else { continue }
                    note("+", id, in: log)
                    let count = total.withLock { total in
                        total += 1
                        return total
                    }
                    if count == saves { end() }
                    if count.isMultiple(of: 3), let last {
                        note("-", last, in: log)
                        if count.isMultiple(of: 2) {
                            try? store.delete(id: last)
                        } else {
                            _ = try? loseRow(last, in: store)
                        }
                    }
                    last = id
                }
            }
        }
        onAThread(threads) { while true { try? sweep(store) } }
        onAThread(threads) { while true { store.keepHouse() } }
        threads.wait()
    }

    static func note(_ mark: String, _ id: UUID, in log: Int32) {
        let bytes = Array("\(mark)\(id.uuidString)\n".utf8)
        _ = Darwin.write(log, bytes, bytes.count)
    }

    @Test(arguments: [3, 20, 75])
    func anEndWhileThreadsSaveAndSweepKeepsEverySavedTake(saves: Int) async throws {
        try await Self.withDirectory { directory in
            let seeded = try HousekeepingTests.Seeded(in: directory)
            try seeded.store.close()
            let path = seeded.store.directory.path(percentEncoded: false)
            let key = seeded.key.data.base64EncodedString()
            await #expect(processExitsWith: ExitTest.Condition.signal(SIGKILL)) {
                [path = path as String, key = key as String, saves = saves as Int] in
                try HousekeepingStressTests.dieAtWork(in: path, key: key, after: saves)
            }

            let lines = try String(
                contentsOf: directory.appending(path: "saved"), encoding: .utf8
            ).split(separator: "\n")
            let saved = Set(lines.filter { $0.hasPrefix("+") }.map { String($0.dropFirst()) })
            let deleted = Set(lines.filter { $0.hasPrefix("-") }.map { String($0.dropFirst()) })
            #expect(saved.count >= saves)

            let store = try Self.reopened(path, key: key)
            try Self.expectSound(store)
            store.keepHouse()
            let rows = try store.takes(limit: 1_000).map(\.id)
            #expect(Set(rows.map(\.uuidString)).isSuperset(of: saved.subtracting(deleted)))
            #expect(Set(rows).isSuperset(of: seeded.audio.keys))
            for id in rows {
                let expected = seeded.audio[id] ?? Self.audio(of: id)
                #expect(try store.audio(for: id) == expected)
            }
            #expect(
                try HousekeepingTests.names(in: store)
                    == Set(rows.map { "\($0.uuidString).m4a.enc" }))
        }
    }
}
