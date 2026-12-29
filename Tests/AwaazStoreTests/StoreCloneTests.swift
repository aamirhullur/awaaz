import AwaazCore
import AwaazTestSupport
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

// ADR 0007 D123
@Suite struct StoreCloneTests {
    static let jobKey = "AWAAZ_STORE_CHILD"
    static let folderKey = "AWAAZ_STORE_CHILD_FOLDER"
    static let secretKey = "AWAAZ_STORE_CHILD_KEY"
    static let takes = 300

    static func text(_ value: Int) -> String {
        "\(value) " + String(repeating: "plim the vorrel ", count: 200)
    }

    static func rewrite(_ value: Int, in store: TakeStore, then act: () -> Void = {}) throws {
        try store.queue.write { db in
            try db.execute(sql: "UPDATE takes SET finalText = ?", arguments: [text(value)])
            act()
        }
    }

    static func held(by store: TakeStore) throws -> Set<String> {
        try store.queue.read { db in
            #expect(try String.fetchAll(db, sql: "PRAGMA integrity_check") == ["ok"])
            #expect(try String.fetchAll(db, sql: "PRAGMA cipher_integrity_check").isEmpty)
            let texts = try String.fetchAll(db, sql: "SELECT finalText FROM takes")
            #expect(texts.count == takes)
            return Set(texts.map { String($0.prefix { $0 != " " }) })
        }
    }

    static func withSharedStore(
        _ body: (TakeStore, URL, [String: String]) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = DataKey.random()
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody(key: key))
        for index in 0..<takes {
            try store.save(
                TakeRecord(
                    startedAt: Date(timeIntervalSinceReferenceDate: Double(index)), durationMs: 1,
                    rawText: "a", finalText: text(0), mode: .dictate), audio: nil)
        }
        try await body(
            store, folder,
            [
                folderKey: folder.path(percentEncoded: false),
                secretKey: key.data.base64EncodedString(),
            ])
        try store.close()
    }

    @Test func aCloneAfterAWriterCrashedHoldsWhatWasCommitted() async throws {
        try await Self.withSharedStore { store, folder, shared in
            let database = folder.appending(path: TakeStore.databaseName)
            let journal = folder.appending(path: "\(TakeStore.databaseName)-journal")
            let committed = try Data(contentsOf: database)

            let child = try await TestingHelper.run(
                filter: "StoreCloneTests/writesAsAsked",
                adding: shared.merging([Self.jobKey: "crash"]) { $1 })

            #expect(!child.exited && child.status == SIGKILL, "\(child.report)")
            #expect(try Data(contentsOf: journal).count > 512, "the crash left its journal")
            #expect(try Data(contentsOf: database) != committed, "and pages of its write")
            let moment = try store.moment()
            #expect(try Self.held(by: moment) == ["0"])
            #expect(try Self.held(by: store) == ["0"])
        }
    }

    @Test func clonesWhileAnotherProcessWritesHoldWholeCommits() async throws {
        try await Self.withSharedStore { store, folder, shared in
            let stop = folder.appending(path: "stop")
            let over = Mutex(false)
            async let writer = {
                defer { over.withLock { $0 = true } }
                return try await TestingHelper.run(
                    filter: "StoreCloneTests/writesAsAsked",
                    adding: shared.merging([Self.jobKey: "write"]) { $1 })
            }()
            var seen: Set<String> = []
            var clones = 0
            var refused = 0
            while !over.withLock({ $0 }), clones < 20 || seen.count < 5 {
                await Task.yield()
                do {
                    let moment = try store.moment()
                    let held = try Self.held(by: moment)
                    #expect(held.count == 1, "one commit, not parts of two: \(held)")
                    if held != ["0"] { clones += 1 }
                    seen.formUnion(held)
                } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
                    refused += 1
                }
            }
            try Data().write(to: stop)
            let child = try await writer
            #expect(child.succeeded, "\(child.report)")
            #expect(
                clones >= 20 && seen.count >= 5,
                "\(clones) clones, \(refused) refused, held \(seen.sorted())")
            #expect(
                try FileManager.default.contentsOfDirectory(
                    atPath: folder.appending(path: TakeStore.scratchDirectoryName)
                        .path(percentEncoded: false)
                ).isEmpty)
        }
    }

    @Test func writesAsAsked() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let job = environment[Self.jobKey] else { return }
        let folder = URL(filePath: try #require(environment[Self.folderKey]))
        let secret = try #require(environment[Self.secretKey].flatMap { Data(base64Encoded: $0) })
        let store = try TakeStore(
            directory: folder, custody: InMemoryKeyCustody(key: DataKey(data: secret)),
            sweepsAudio: false)
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = 20") }
        if job == "crash" {
            try Self.rewrite(1, in: store) { kill(getpid(), SIGKILL) }
        }
        let stop = folder.appending(path: "stop").path(percentEncoded: false)
        var value = 0
        while !FileManager.default.fileExists(atPath: stop), value < 100_000 {
            value += 1
            let pages = value.isMultiple(of: 2) ? 20 : 2000
            do {
                try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = \(pages)") }
                try Self.rewrite(value, in: store)
            } catch let error as DatabaseError where error.resultCode == .SQLITE_BUSY {
                continue
            }
        }
        try store.close()
    }
}
