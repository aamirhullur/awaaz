import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D71
@Suite struct TakeRetentionStoreTests {
    static let now = Date(timeIntervalSinceReferenceDate: 780_000_000)

    static func take(daysAgo: Double, audio: Bool = false) -> (TakeRecord, Data?) {
        let record = TakeStoreTests.record(
            startedAt: now.addingTimeInterval(-daysAgo * 86_400))
        return (record, audio ? randomBytes(200) : nil)
    }

    static func seeded(
        in directory: URL, key: DataKey = .random()
    ) throws -> (TakeStore, [TakeRecord]) {
        let store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody(key: key))
        let takes = [
            take(daysAgo: 10, audio: true), take(daysAgo: 3, audio: true), take(daysAgo: 1),
            take(daysAgo: 1.0 / 24),
        ]
        for (record, audio) in takes {
            try store.save(record, audioData: audio)
        }
        return (store, takes.map(\.0))
    }

    func sealedFile(_ id: UUID, in store: TakeStore) -> String {
        store.directory.appending(path: TakeStore.audioPath(for: id)).path(percentEncoded: false)
    }

    @Test func countsTheTakesThatStartedBeforeAMoment() throws {
        try withTemporaryDirectory { directory in
            let (store, takes) = try Self.seeded(in: directory)
            let weekAgo = Self.now.addingTimeInterval(-7 * 86_400)
            #expect(try store.countTakes(startedBefore: weekAgo) == 1)
            #expect(
                try store.countTakes(startedBefore: Self.now.addingTimeInterval(-86_400 / 2)) == 3)
            #expect(try store.countTakes(startedBefore: Self.now) == 4)
            #expect(try store.countTakes(startedBefore: Self.now, keeping: takes[3].id) == 3)
            #expect(
                try store.countTakes(startedBefore: Self.now.addingTimeInterval(-30 * 86_400)) == 0)
            #expect(try store.takes(limit: 10).count == 4)
        }
    }

    @Test func deletesOldTakesWithTheirAudioAndKeepsNewerOnes() throws {
        try withTemporaryDirectory { directory in
            let (store, takes) = try Self.seeded(in: directory)
            let files = FileManager.default
            #expect(files.fileExists(atPath: sealedFile(takes[0].id, in: store)))
            let removed = try store.deleteTakes(
                startedBefore: Self.now.addingTimeInterval(-2 * 86_400))
            #expect(removed == 2)
            #expect(try store.takes(limit: 10).map(\.id) == [takes[3].id, takes[2].id])
            #expect(!files.fileExists(atPath: sealedFile(takes[0].id, in: store)))
            #expect(!files.fileExists(atPath: sealedFile(takes[1].id, in: store)))
            #expect(
                try store.deleteTakes(startedBefore: Self.now.addingTimeInterval(-2 * 86_400)) == 0)
        }
    }

    @Test func deletingEverythingButOneKeepsThatOne() throws {
        try withTemporaryDirectory { directory in
            let (store, takes) = try Self.seeded(in: directory)
            #expect(try store.deleteTakes(startedBefore: Self.now, keeping: takes[3].id) == 3)
            #expect(try store.takes(limit: 10).map(\.id) == [takes[3].id])
            #expect(try store.deleteTakes(startedBefore: Self.now) == 1)
            #expect(try store.takes(limit: 10).isEmpty)
            let sealed = try FileManager.default.contentsOfDirectory(
                atPath: store.directory.appending(path: TakeStore.takesDirectoryName)
                    .path(percentEncoded: false))
            #expect(sealed.isEmpty)
        }
    }

    // ADR 0007 D72
    @Test func deletingKeepsWhatWasLearned() throws {
        try withTemporaryDirectory { directory in
            let (store, takes) = try Self.seeded(in: directory)
            let old = takes[0]
            let recent = takes[3]
            try store.learnReplacement(
                Replacement(spoken: "get hub", written: "GitHub"), appBundleID: "com.apple.Notes",
                appName: "Notes", takeID: old.id, at: old.startedAt)
            try store.addWord("Parakeet")
            try store.recordPendingFix(
                PendingFix(
                    heard: "tide field", written: "Tidefield", takeID: old.id,
                    appBundleID: nil, appName: nil, at: old.startedAt))
            for (id, at) in [
                (old.id, old.startedAt), (recent.id, recent.startedAt), (UUID(), old.startedAt),
            ] {
                try store.recordFixOutcome(
                    FixOutcome(
                        takeID: id, kind: .addedWord, pasted: "Mark", typed: "Marc",
                        spoken: "Mark", written: "Marc", at: at))
            }

            #expect(
                try store.deleteTakes(startedBefore: Self.now.addingTimeInterval(-2 * 86_400)) == 2)
            #expect(try store.fixOutcomes(takes: [old.id]).isEmpty)
            #expect(try store.fixOutcomes(takes: [recent.id]).count == 1)
            let orphans = try store.queue.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM fix_outcomes") ?? 0
            }
            #expect(orphans == 1)
            let vocabulary = try store.vocabulary()
            #expect(vocabulary.words.contains("Parakeet"))
            #expect(vocabulary.learnedReplacements.contains { $0.spoken == "get hub" })
            #expect(try store.pendingFixes().count == 1)
        }
    }

    @Test func audioThatWouldNotDeleteGoesAtTheNextOpen() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let (store, takes) = try Self.seeded(in: directory, key: key)
            let sealedFolder = store.directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            #expect(chmod(sealedFolder, 0o500) == 0)
            defer { chmod(sealedFolder, 0o700) }
            #expect(
                try store.deleteTakes(startedBefore: Self.now.addingTimeInterval(-5 * 86_400)) == 1)
            let files = FileManager.default
            #expect(files.fileExists(atPath: sealedFile(takes[0].id, in: store)))

            let reopened = try TakeStore(
                directory: store.directory, custody: InMemoryKeyCustody(key: key))
            #expect(reopened.keepHouse() == 1)
            #expect(!files.fileExists(atPath: sealedFile(takes[0].id, in: reopened)))
            #expect(try !reopened.audio(for: takes[1].id).isEmpty)
        }
    }

    @Test func audioWhoseRowIsGoneGoesAtTheNextOpen() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let (store, takes) = try Self.seeded(in: directory, key: key)
            let stray = store.directory.appending(path: "takes/notes.txt")
            try Data("keep".utf8).write(to: stray)
            try store.queue.write { db in
                try db.execute(
                    sql: "DELETE FROM takes WHERE id = ?", arguments: [takes[0].id.uuidString])
            }

            let reopened = try TakeStore(
                directory: store.directory, custody: InMemoryKeyCustody(key: key))
            #expect(reopened.keepHouse() == 1)
            let files = FileManager.default
            #expect(!files.fileExists(atPath: sealedFile(takes[0].id, in: reopened)))
            #expect(try !reopened.audio(for: takes[1].id).isEmpty)
            #expect(files.fileExists(atPath: stray.path(percentEncoded: false)))
        }
    }

    @Test func audioLeftByAFailedRemovalGoesAtAPassThatDeletesNothing() throws {
        try withTemporaryDirectory { directory in
            let (store, takes) = try Self.seeded(in: directory)
            let sealedFolder = store.directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            #expect(chmod(sealedFolder, 0o500) == 0)
            #expect(
                try store.deleteTakes(startedBefore: Self.now.addingTimeInterval(-5 * 86_400)) == 1)
            #expect(chmod(sealedFolder, 0o700) == 0)
            let files = FileManager.default
            #expect(files.fileExists(atPath: sealedFile(takes[0].id, in: store)))

            #expect(
                try store.deleteTakes(startedBefore: Self.now.addingTimeInterval(-30 * 86_400)) == 0
            )
            #expect(!files.fileExists(atPath: sealedFile(takes[0].id, in: store)))
            #expect(try !store.audio(for: takes[1].id).isEmpty)
        }
    }

    @Test func aStoreOpenedBesideTheAppLeavesUnclaimedAudioToIt() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let (app, takes) = try Self.seeded(in: directory, key: key)
            try app.queue.write { db in
                try db.execute(
                    sql: "DELETE FROM takes WHERE id = ?", arguments: [takes[0].id.uuidString])
            }
            let files = FileManager.default

            let beside = try TakeStore(
                directory: app.directory, custody: InMemoryKeyCustody(key: key),
                sweepsAudio: false)
            #expect(files.fileExists(atPath: sealedFile(takes[0].id, in: beside)))
            #expect(try beside.deleteTakes(startedBefore: .distantPast) == 0)
            #expect(files.fileExists(atPath: sealedFile(takes[0].id, in: beside)))

            #expect(try app.deleteTakes(startedBefore: .distantPast) == 0)
            #expect(!files.fileExists(atPath: sealedFile(takes[0].id, in: app)))
        }
    }

    @Test func theAppOpenedBesideAnotherStoreKeepsTheAudioOfItsSaveInFlight() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let folder = directory.appending(path: "store")
            let beside = try TakeStore(
                directory: folder, custody: InMemoryKeyCustody(key: key), sweepsAudio: false)
            let (record, audio) = Self.take(daysAgo: 1, audio: true)
            var stored = record
            stored.audioPath = TakeStore.audioPath(for: record.id)
            try beside.queue.write { db in
                try TakeRow(stored, createdAt: Self.now).insert(db)
                try TakeStore.writeOwnerOnly(
                    SealedFile.seal(audio!, key: key.fileKey),
                    to: folder.appending(path: stored.audioPath!))
                let app = try TakeStore(directory: folder, custody: InMemoryKeyCustody(key: key))
                #expect(app.keepHouse() == 0)
            }

            #expect(try beside.take(id: record.id) != nil)
            #expect(try beside.audio(for: record.id) == audio)
        }
    }

    @Test func deleteAllKeepsAudioWhenTheRowDeletionCannotCommit() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let (store, takes) = try Self.seeded(in: directory, key: key)
            let reader = try TakeStore(
                directory: store.directory, custody: InMemoryKeyCustody(key: key),
                sweepsAudio: false)
            let audio = try store.audio(for: takes[0].id)

            try reader.queue.inTransaction(.deferred) { db in
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM takes")
                #expect(count == takes.count)
                #expect(throws: DatabaseError.self) { try store.deleteAllTakes() }
                return .commit
            }

            #expect(try store.take(id: takes[0].id) != nil)
            #expect(try store.audio(for: takes[0].id) == audio)
        }
    }

    @Test func theOldestTakeStartIsTheEarliest() throws {
        try withTemporaryDirectory { directory in
            let empty = try TakeStore(
                directory: directory.appending(path: "empty"), custody: InMemoryKeyCustody())
            #expect(try empty.oldestTakeStart() == nil)
            let (store, takes) = try Self.seeded(in: directory)
            #expect(try store.oldestTakeStart() == takes[0].startedAt)
        }
    }
}
