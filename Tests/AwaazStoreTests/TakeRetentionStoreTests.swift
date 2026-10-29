import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

/// Keep takes for in the store: counting and removing the takes that started before a moment,
/// with their audio and what fixes to them did, and nothing the dictionary learned.
@Suite struct TakeRetentionStoreTests {
    static let now = Date(timeIntervalSinceReferenceDate: 780_000_000)

    static func take(daysAgo: Double, audio: Bool = false) -> (TakeRecord, Data?) {
        let record = TakeStoreTests.record(
            startedAt: now.addingTimeInterval(-daysAgo * 86_400))
        return (record, audio ? randomBytes(200) : nil)
    }

    /// A store holding takes 10, 3 and 1 days old and one from an hour ago, the oldest two with
    /// audio.
    static func seeded(in directory: URL) throws -> (TakeStore, [TakeRecord]) {
        let store = try TakeStore(
            directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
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
            // Counting removes nothing.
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

    /// What fixes to a removed take did goes with it, and so does an outcome whose take was
    /// already gone; the replacement learned from the take, the dictionary and the pending fixes
    /// stay.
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
                    heard: "tail scale", written: "Tailscale", takeID: old.id,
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
