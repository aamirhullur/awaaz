import AwaazCore
import Dispatch
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

// ADR 0007 D122
@Suite struct HousekeepingTests {
    enum Meanwhile: CaseIterable {
        case save, undoOfALeftover, deleteAndUndo, delete, deleteAll, retention
        case saveBeside, undoBeside, secondAppStore, close
    }

    struct Seeded {
        let store: TakeStore
        let key: DataKey
        var audio: [UUID: Data]
        let deleted: (record: TakeRecord, audio: Data)
        let strays: [String]

        init(in directory: URL) throws {
            key = .random()
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody(key: key)
            )
            var audio: [UUID: Data] = [:]
            for days in 1...4 {
                let (record, data) = TakeRetentionStoreTests.take(
                    daysAgo: Double(days), audio: true)
                try store.save(record, audioData: data)
                audio[record.id] = data
            }
            let (record, data) = TakeRetentionStoreTests.take(daysAgo: 0.5, audio: true)
            try store.save(record, audioData: data)
            deleted = (record, data!)
            try store.queue.write { db in
                try db.execute(
                    sql: "DELETE FROM takes WHERE id = ?", arguments: [record.id.uuidString])
            }
            strays = (0..<20).map { _ in "\(UUID().uuidString).m4a.enc" }
            for name in strays {
                try TakeStore.writeOwnerOnly(
                    Data("left".utf8), to: store.directory.appending(path: "takes/\(name)"))
            }
            try store.close()
            self.audio = audio
            self.store = try TakeStore(
                directory: store.directory, custody: InMemoryKeyCustody(key: key))
        }

        func beside(sweepsAudio: Bool = false) throws -> TakeStore {
            try TakeStore(
                directory: store.directory, custody: InMemoryKeyCustody(key: key),
                sweepsAudio: sweepsAudio)
        }

        mutating func save(_ take: (TakeRecord, Data?), in store: TakeStore) throws {
            var record = take.0
            record.audioPath = nil
            try store.save(record, audioData: take.1)
            audio[record.id] = take.1
        }

        mutating func run(_ action: Meanwhile) throws {
            let undone = (deleted.record, Optional(deleted.audio))
            let fresh = TakeRetentionStoreTests.take(daysAgo: 0, audio: true)
            let oldest = try #require(
                try store.takes(limit: 10).last, "the store holds its takes before the action")
            switch action {
            case .save: try save(fresh, in: store)
            case .undoOfALeftover: try save(undone, in: store)
            case .deleteAndUndo:
                let data = audio[oldest.id]
                try store.delete(id: oldest.id)
                try save((oldest, data), in: store)
            case .delete:
                try store.delete(id: oldest.id)
                audio[oldest.id] = nil
            case .deleteAll:
                try store.deleteAllTakes()
                audio = [:]
            case .retention:
                #expect(
                    try store.deleteTakes(
                        startedBefore: TakeRetentionStoreTests.now.addingTimeInterval(-3.5 * 86_400)
                    ) == 1)
                audio[oldest.id] = nil
            case .saveBeside: try save(fresh, in: beside())
            case .undoBeside: try save(undone, in: beside())
            case .secondAppStore:
                let second = try beside(sweepsAudio: true)
                second.keepHouse()
                try save(undone, in: second)
            case .close: try store.close()
            }
        }
    }

    static func names(in store: TakeStore) throws -> Set<String> {
        Set(
            try FileManager.default.contentsOfDirectory(
                atPath: store.directory.appending(path: "takes").path(percentEncoded: false)))
    }

    @Test(arguments: [HousekeepingPoint.listed, .readingClaims, .removing], Meanwhile.allCases)
    func neverTakesTheAudioOfATakeWhateverHappensMeanwhile(
        point: HousekeepingPoint, action: Meanwhile
    ) throws {
        try expectEveryTakeKept(at: point, action) { $0.keepHouse(reached: $1) }
    }

    // ADR 0007 D122
    @Test(arguments: [HousekeepingPoint.readingClaims, .removing], Meanwhile.allCases)
    func theClaimCheckAloneNeverTakesTheAudioOfATake(
        point: HousekeepingPoint, action: Meanwhile
    ) throws {
        try expectEveryTakeKept(at: point, action) { store, reached in
            do { try store.removeUnclaimedAudio(reached: reached) } catch TakeStoreError.closed {}
        }
    }

    func expectEveryTakeKept(
        at point: HousekeepingPoint, _ action: Meanwhile,
        whenSwept sweep: (TakeStore, (HousekeepingPoint) -> Void) throws -> Void
    ) throws {
        try withTemporaryDirectory { directory in
            var seeded = try Seeded(in: directory)
            var acted = false
            try sweep(seeded.store) { reached in
                guard reached == point, !acted else { return }
                acted = true
                do { try seeded.run(action) } catch {
                    Issue.record("\(action) at \(point) failed: \(error)")
                }
            }
            #expect(acted)

            let reopened = action == .close ? try seeded.beside(sweepsAudio: true) : seeded.store
            #expect(Set(try reopened.takes(limit: 20).map(\.id)) == Set(seeded.audio.keys))
            for (id, data) in seeded.audio {
                #expect(try reopened.audio(for: id) == data)
            }
            if action == .close {
                #expect(try Self.names(in: reopened).isSuperset(of: seeded.strays))
                #expect(reopened.keepHouse() == seeded.strays.count + 1)
            }
            #expect(
                try Self.names(in: reopened)
                    == Set(seeded.audio.keys.map { "\($0.uuidString).m4a.enc" }))
        }
    }

    @Test func aStoreIsInUseBeforeItsFilesAreChecked() throws {
        try withTemporaryDirectory { directory in
            var seeded = try Seeded(in: directory)
            try seeded.store.close()
            let root = seeded.store.directory
            let database = root.appending(path: TakeStore.databaseName)
            let key = root.appending(path: "data.key.sealed")
            try Data("sealed".utf8).write(to: key)
            let takes = root.appending(path: "takes")
            let files = try Self.names(in: seeded.store).map { takes.appending(path: $0) }
            for file in files + [database, key] { try loosen(file, to: 0o644) }
            for folder in [takes, root] { try loosen(folder, to: 0o755) }

            let store = try seeded.beside(sweepsAudio: true)
            for folder in [takes, root] { #expect(try posixPermissions(of: folder) == 0o700) }
            for file in [database, key] { #expect(try posixPermissions(of: file) == 0o600) }
            for file in files { #expect(try posixPermissions(of: file) == 0o644) }
            try seeded.save(TakeRetentionStoreTests.take(daysAgo: 0, audio: true), in: store)
            #expect(try store.takes(limit: 10).count == 5)

            #expect(store.keepHouse() == seeded.strays.count + 1)
            for name in try Self.names(in: store) {
                #expect(try posixPermissions(of: takes.appending(path: name)) == 0o600)
            }
            for (id, data) in seeded.audio { #expect(try store.audio(for: id) == data) }
        }
    }

    @Test func theTaskEndsOnceTheHouseIsKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let seeded = try Seeded(in: directory)
        #expect(await seeded.store.startHousekeeping().value == seeded.strays.count + 1)
        #expect(try Self.names(in: seeded.store).count == seeded.audio.count)
        #expect(await seeded.store.startHousekeeping().value == 0)
        try seeded.store.close()
        #expect(await seeded.store.startHousekeeping().value == 0)
    }

    @Test func aStoreBesideTheAppLocksFilesAndRemovesNone() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            let stray = seeded.store.directory.appending(path: "takes/\(seeded.strays[0])")
            try loosen(stray, to: 0o666)
            let before = try Self.names(in: seeded.store)
            #expect(try seeded.beside().keepHouse() == 0)
            #expect(try Self.names(in: seeded.store) == before)
            #expect(try posixPermissions(of: stray) == 0o600)
        }
    }

    @Test func leftoversBehindALinkedTakesFolderStillGo() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            let takes = seeded.store.directory.appending(path: "takes")
            let elsewhere = directory.appending(path: "elsewhere")
            try FileManager.default.moveItem(at: takes, to: elsewhere)
            try FileManager.default.createSymbolicLink(at: takes, withDestinationURL: elsewhere)
            #expect(seeded.store.keepHouse() == seeded.strays.count + 1)
            for (id, data) in seeded.audio { #expect(try seeded.store.audio(for: id) == data) }
        }
    }

    @Test func aFileThatWillNotGoLeavesTheRestToGo() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            let kept = seeded.store.directory.appending(path: "takes/\(seeded.strays[3])")
                .path(percentEncoded: false)
            #expect(chflags(kept, UInt32(UF_IMMUTABLE)) == 0)
            #expect(seeded.store.keepHouse() == seeded.strays.count)
            #expect(FileManager.default.fileExists(atPath: kept))
            #expect(chflags(kept, 0) == 0)
            #expect(seeded.store.keepHouse() == 1)
        }
    }

    // ADR 0007 D101
    @Test(arguments: [0, 1, 500, 501, 1_250])
    func removesWhatASweepUnderOneLockRemoved(takes: Int) throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let earlier = try TakeStore(
                directory: directory.appending(path: "store"), custody: custody)
            let ids = (0..<takes).map { _ in UUID() }
            try earlier.queue.write { db in
                for (index, id) in ids.enumerated() {
                    var record = TakeStoreTests.record(id: id)
                    record.audioPath =
                        index == 0 ? "takes/odd.m4a.enc" : TakeStore.audioPath(for: id)
                    try TakeRow(record, createdAt: TakeRetentionStoreTests.now).insert(db)
                }
            }
            let sorted = ids.dropFirst().map(\.uuidString).sorted()
            let claimed = [sorted.first, sorted.last].compactMap(\.self).map { "\($0).m4a.enc" }
            let others = [
                "odd.m4a.enc", ".m4a.enc", "notes.txt", "x.m4a", "\(UUID().uuidString).m4a.enc",
                "\(UUID().uuidString.lowercased()).m4a.enc", "00000000.m4a.enc", "~.m4a.enc",
                "caf\u{e9}.m4a.enc",
            ]
            for name in claimed + others {
                try Data("sealed".utf8).write(
                    to: earlier.directory.appending(path: "takes/\(name)"))
            }
            try earlier.close()
            let store = try TakeStore(directory: earlier.directory, custody: custody)

            let named = Set(
                try store.queue.read { db in
                    try String.fetchAll(
                        db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL")
                })
            let expected = try Self.names(in: store).filter {
                !$0.hasSuffix(".m4a.enc") || named.contains("takes/\($0)")
            }
            store.keepHouse()
            #expect(try Self.names(in: store) == expected)
            #expect(expected.count == claimed.count + (takes == 0 ? 2 : 3))
        }
    }

    @Test func aFileMadeSinceTheStoreOpenedStaysEvenWithNoTake() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            let (fresh, data) = TakeRetentionStoreTests.take(daysAgo: 0, audio: true)
            try seeded.store.save(fresh, audioData: data)
            try seeded.store.queue.write { db in
                try db.execute(
                    sql: "DELETE FROM takes WHERE id = ?", arguments: [fresh.id.uuidString])
            }
            #expect(seeded.store.keepHouse() == seeded.strays.count + 1)
            let name = "\(fresh.id.uuidString).m4a.enc"
            #expect(try Self.names(in: seeded.store).contains(name))
            #expect(try seeded.beside(sweepsAudio: true).keepHouse() == 1)
            #expect(try !Self.names(in: seeded.store).contains(name))
        }
    }

    // ADR 0007 D101
    @Test func aTakeKeptWithoutAudioStillOwnsItsFileName() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            var silent = seeded.deleted.record
            silent.audioPath = nil
            try seeded.store.save(silent, audioData: nil)
            #expect(seeded.store.keepHouse() == seeded.strays.count)
            let name = "\(silent.id.uuidString).m4a.enc"
            #expect(try Self.names(in: seeded.store).contains(name))
            try seeded.store.delete(id: silent.id)
            #expect(seeded.store.keepHouse() == 1)
        }
    }

    @Test func aWalkStopsWhereItIsToldTo() throws {
        try withTemporaryDirectory { directory in
            let seeded = try Seeded(in: directory)
            var files = 0
            FolderLock.apply(to: seeded.store.directory, while: { files < 3 }) { _, _ in files += 1
            }
            #expect(files == 3)
        }
    }

    @Test func waitsForAnAccessInFlight() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let order = Mutex<[String]>([])
            let started = DispatchSemaphore(value: 0)
            let ended = DispatchSemaphore(value: 0)
            try store.queue.read { _ in
                DispatchQueue.global(qos: .userInitiated).async {
                    started.signal()
                    store.queue.waitForOthers()
                    order.withLock { $0.append("housekeeping") }
                    ended.signal()
                }
                started.wait()
                order.withLock { $0.append("read") }
            }
            ended.wait()
            #expect(order.withLock { $0 } == ["read", "housekeeping"])
        }
    }

    // ADR 0007 D124
    @Test(arguments: [HousekeepingPoint.walking, .readingClaims, .removing], [true, false])
    func aGateHoldsTheWorkAndLetsItGoOnOrEnd(point: HousekeepingPoint, goesOn: Bool) throws {
        try withTemporaryDirectory { directory in
            var seeded = try Seeded(in: directory)
            let store = seeded.store
            let gate = HousekeepingGate()
            gate.open()
            let removed = Mutex<Int?>(nil)
            let held = DispatchSemaphore(value: 0)
            let ended = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .utility).async {
                var isFirst = true
                let count = store.keepHouse(passing: gate.pass) { reached in
                    guard reached == point, isFirst else { return }
                    isFirst = false
                    gate.hold()
                    held.signal()
                }
                removed.withLock { $0 = count }
                ended.signal()
            }
            held.wait()
            try seeded.run(.undoOfALeftover)
            try seeded.run(.save)
            #expect(try Self.names(in: store).isSuperset(of: seeded.strays))
            #expect(removed.withLock { $0 } == nil)
            if goesOn { gate.open() } else { gate.stop() }
            ended.wait()
            #expect(removed.withLock { $0 } == (goesOn ? seeded.strays.count : 0))
            for (id, data) in seeded.audio { #expect(try store.audio(for: id) == data) }
            #expect(store.keepHouse() == (goesOn ? 0 : seeded.strays.count))
        }
    }

    private func loosen(_ url: URL, to mode: Int) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
    }
}
