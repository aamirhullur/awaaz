import AwaazCore
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0007 D125
@Suite struct HistoryDeleteTests {
    typealias Contents = [String: [[DatabaseValue]]]

    static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)

    nonisolated final class Commits: TransactionObserver, Sendable {
        private let counts = Mutex((changed: false, commits: 0))

        var count: Int { counts.withLock { $0.commits } }

        func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
            switch eventKind {
            case .insert(let table), .delete(let table): table == "takes"
            case .update: false
            }
        }

        func databaseDidChange(with event: DatabaseEvent) {
            counts.withLock { $0.changed = true }
        }

        func databaseDidCommit(_ db: Database) {
            counts.withLock { counts in
                if counts.changed { counts.commits += 1 }
                counts.changed = false
            }
        }

        func databaseDidRollback(_ db: Database) { counts.withLock { $0.changed = false } }
    }

    func withHistory(
        of takes: Int, _ body: (HistoryModel, TakeStore, [UUID]) throws -> Void
    ) throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-history-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        let records = (0..<takes).map { index in
            TakeRecord(
                startedAt: Self.day.addingTimeInterval(Double(index / 3)), durationMs: 1000,
                rawText: "plim \(index)", finalText: "Plim \(index).", mode: .dictate,
                appBundleID: nil, appName: "Notes",
                words: [HeardWord(text: "plim", start: 0, end: 0.5, confidence: 0.5)])
        }
        for (index, record) in records.enumerated() {
            try store.save(record, audioData: index % 4 == 3 ? nil : Data("m4a \(index)".utf8))
            if index % 2 == 0 {
                try store.recordFixOutcome(
                    FixOutcome(
                        takeID: record.id, kind: .learned, pasted: "plim", typed: "Plym",
                        at: Self.day.addingTimeInterval(Double(index))))
                try store.recordPendingFix(
                    PendingFix(
                        heard: "plim \(index)", written: "Plym", takeID: record.id,
                        at: Self.day.addingTimeInterval(Double(index))))
            }
        }
        let history = HistoryModel()
        history.store = store
        try body(history, store, records.map(\.id))
    }

    static func contents(of store: TakeStore) throws -> Contents {
        try store.queue.read { db in
            var contents: Contents = [:]
            for (table, columns) in [
                "takes": try db.columns(in: "takes").map(\.name).filter { $0 != "createdAt" },
                "fix_outcomes": try db.columns(in: "fix_outcomes").map(\.name).filter {
                    $0 != "id"
                },
                "pending_fixes":
                    try db.columns(in: "pending_fixes").map(\.name).filter { $0 != "id" },
            ] {
                let names = columns.joined(separator: ", ")
                contents[table] = try Row.fetchAll(
                    db, sql: "SELECT \(names) FROM main.\"\(table)\" ORDER BY \(names)"
                ).map { Array($0.databaseValues) }
            }
            return contents
        }
    }

    static func audio(of ids: [UUID], in store: TakeStore) throws -> [Data?] {
        try ids.map { id in
            try store.take(id: id)?.audioPath == nil ? nil : try store.audio(for: id)
        }
    }

    static func watch(_ store: TakeStore) throws -> Commits {
        let commits = Commits()
        try store.queue.write { $0.add(transactionObserver: commits, extent: .databaseLifetime) }
        return commits
    }

    @Test func aSelectionGoesAndComesBackInOneTransactionEach() throws {
        try withHistory(of: 30) { history, store, ids in
            let commits = try Self.watch(store)
            let removed = history.delete(ids: Set(ids[5..<25]))
            #expect(history.error == nil)
            #expect(removed.count == 20)
            #expect(commits.count == 1)
            history.restore(removed)
            #expect(history.error == nil)
            #expect(commits.count == 2)
        }
    }

    @Test(arguments: [0..<0, 0..<1, 29..<30, 0..<30, 4..<21])
    func anUndoGivesBackTheSameTakesAudioFixesAndOrder(chosen: Range<Int>) throws {
        try withHistory(of: 30) { history, store, ids in
            let contents = try Self.contents(of: store)
            let audio = try Self.audio(of: ids, in: store)
            let order = history.rows.map(\.id)
            #expect(order == ids.reversed())

            let removed = history.delete(ids: Set(ids[chosen]))
            let left = ids.indices.filter { !chosen.contains($0) }.map { ids[$0] }
            #expect(history.rows.map(\.id) == left.reversed())
            #expect(try store.takes(limit: 100).count == left.count)
            #expect(
                try store.sealedAudioFiles().count
                    == ids.indices.count { !chosen.contains($0) && $0 % 4 != 3 })
            let fixes = try store.pendingFixes(takes: Array(ids[chosen]))
            #expect(fixes.isEmpty)

            history.restore(removed)
            #expect(history.error == nil)
            let isSame = try Self.contents(of: store) == contents
            #expect(isSame)
            #expect(try Self.audio(of: ids, in: store) == audio)
            #expect(Set(history.rows.map(\.id)) == Set(order))
            #expect(
                history.rows.map(\.startedAt)
                    == order.map { id in
                        Self.day.addingTimeInterval(Double((ids.firstIndex(of: id) ?? 0) / 3))
                    })
            if chosen.count == ids.count { #expect(history.rows.map(\.id) == order) }
            #expect(history.selection == Set(ids[chosen]))
        }
    }

    @Test func aTakeWhoseAudioCannotBeReadStaysAndTheOthersGo() throws {
        try withHistory(of: 6) { history, store, ids in
            let file = store.directory.appending(path: TakeStore.audioPath(for: ids[2]))
            try Data("torn".utf8).write(to: file)
            let removed = history.delete(ids: Set(ids))
            #expect(Set(removed.map(\.record.id)) == Set(ids).subtracting([ids[2]]))
            #expect(history.rows.map(\.id) == [ids[2]])
            #expect(history.error?.hasPrefix("A take could not be deleted") == true)
            #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        }
    }

    @Test func audioThatWouldNotGoIsToldAndTheTakesCanStillBeUndone() throws {
        try withHistory(of: 6) { history, store, ids in
            let contents = try Self.contents(of: store)
            let folder = store.directory.appending(path: "takes").path(percentEncoded: false)
            #expect(chmod(folder, 0o500) == 0)
            let removed = history.delete(ids: Set(ids))
            #expect(chmod(folder, 0o700) == 0)
            #expect(history.rows.isEmpty)
            #expect(history.error?.hasPrefix("A take could not be deleted") == true)
            history.restore(removed)
            #expect(history.error == nil)
            let isSame = try Self.contents(of: store) == contents
            #expect(isSame)
            #expect(try store.audio(for: ids[0]) == Data("m4a 0".utf8))
        }
    }

    @Test func aDeleteThatCannotBeWrittenLeavesEveryTakeWithItsAudio() throws {
        try withHistory(of: 6) { history, store, ids in
            let contents = try Self.contents(of: store)
            let audio = try Self.audio(of: ids, in: store)
            try store.queue.write {
                try $0.execute(
                    sql: """
                        CREATE TRIGGER refuse BEFORE DELETE ON takes WHEN OLD.rawText = 'plim 3'
                        BEGIN SELECT RAISE(ABORT, 'no'); END
                        """)
            }
            let removed = history.delete(ids: Set(ids))
            #expect(removed.isEmpty)
            #expect(history.error?.hasPrefix("A take could not be deleted") == true)
            #expect(history.rows.count == 6)
            let isSame = try Self.contents(of: store) == contents
            #expect(isSame)
            #expect(try Self.audio(of: ids, in: store) == audio)
        }
    }

    @Test func anUndoThatCannotPutOneTakeBackStillPutsTheEarlierOnesBack() throws {
        try withHistory(of: 6) { history, store, ids in
            let removed = history.delete(ids: Set(ids))
            #expect(removed.map(\.record.id) == ids)
            try store.queue.write {
                try $0.execute(
                    sql: """
                        CREATE TRIGGER refuse BEFORE INSERT ON takes WHEN NEW.rawText = 'plim 4'
                        BEGIN SELECT RAISE(ABORT, 'no'); END
                        """)
            }
            history.restore(removed)
            #expect(history.error?.hasPrefix("A take could not be restored") == true)
            #expect(history.rows.map(\.id) == ids[0..<4].reversed())
            #expect(try store.audio(for: ids[0]) == Data("m4a 0".utf8))
            #expect(try store.sealedAudioFiles().count == 3)
        }
    }
}
