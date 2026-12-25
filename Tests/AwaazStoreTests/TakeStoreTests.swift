import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

@Suite struct TakeStoreTests {
    static func record(
        id: UUID = UUID(), startedAt: Date = Date(timeIntervalSinceReferenceDate: 780_000_000),
        mode: TakeMode = .dictate, receipt: Receipt? = nil
    ) -> TakeRecord {
        TakeRecord(
            id: id, startedAt: startedAt, durationMs: 1500, rawText: "um hello world",
            finalText: "Hello, world.", mode: mode, appBundleID: "com.apple.Notes",
            appName: "Notes", windowTitle: "Untitled", receipt: receipt)
    }

    // ADR 0012 D73
    @Test func everyAccessAfterCloseThrowsClosedInsteadOfReachingTheDatabase() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: directory, custody: custody)
            let kept = Self.record()
            try store.save(kept, audioData: Data([1, 2, 3]))
            try store.close()
            try store.close()
            let late = Self.record()
            #expect(throws: TakeStoreError.closed) { try store.takes(limit: 1) }
            #expect(throws: TakeStoreError.closed) { try store.take(id: kept.id) }
            #expect(throws: TakeStoreError.closed) { try store.hasHistory() }
            #expect(throws: TakeStoreError.closed) { try store.save(late, audioData: Data([4])) }
            #expect(throws: TakeStoreError.closed) {
                try store.deleteTakes(startedBefore: .distantFuture)
            }
            #expect(throws: TakeStoreError.closed) { try store.sweepUnclaimedAudio(among: []) }
            #expect(throws: TakeStoreError.closed) { try store.queue.read { _ in } }
            #expect(throws: TakeStoreError.closed) { try store.queue.write { _ in } }
            #expect(throws: TakeStoreError.closed) {
                try store.queue.inTransaction(.immediate) { _ in .commit }
            }
            let audio = directory.appending(path: TakeStore.audioPath(for: late.id))
            #expect(!FileManager.default.fileExists(atPath: audio.path(percentEncoded: false)))
            let reopened = try TakeStore(directory: directory, custody: custody)
            #expect(try reopened.takes(limit: 10).map(\.id) == [kept.id])
        }
    }

    // ADR 0012 D73
    @Test func anAsyncWriteAfterCloseThrowsClosed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try store.close()
        await #expect(throws: TakeStoreError.closed) { try await store.queue.write { _ in } }
    }

    @Test func migratesAnEmptyDirectory() throws {
        try withTemporaryDirectory { directory in
            let root = directory.appending(path: "nested/store")
            let store = try TakeStore(directory: root, custody: InMemoryKeyCustody())
            let tables = try store.queue.read { db in
                try String.fetchAll(
                    db,
                    sql: """
                        SELECT name FROM sqlite_master WHERE type = 'table'
                        AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%' ORDER BY name
                        """)
            }
            #expect(
                tables == [
                    "app_profiles", "fix_outcomes", "imports", "landing_boxes", "learn_health",
                    "learn_undos",
                    "meeting_bookmarks", "meeting_lines", "meeting_marks", "meeting_names",
                    "meeting_speakers",
                    "meetings", "never_learn", "pending_fixes", "replacements", "snippets",
                    "takes", "vocabulary_words",
                ])
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: root.path()))
            #expect(files.isSuperset(of: ["awaaz.sqlite", "takes"]))
            #expect(try store.takes(limit: 10).isEmpty)
            #expect(try store.vocabulary() == Vocabulary())
        }
    }

    @Test func createsTheStoreDirectoryOwnerOnly() throws {
        try withTemporaryDirectory { directory in
            let root = directory.appending(path: "nested/store")
            _ = try TakeStore(directory: root, custody: InMemoryKeyCustody())
            #expect(try posixPermissions(of: root) == 0o700)
            #expect(try posixPermissions(of: root.appending(path: "takes")) == 0o700)
        }
    }

    @Test(arguments: TakeRecordTests.modes)
    func savesAndFetchesARecordWithoutAudio(mode: TakeMode) throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let receipt = Receipt(
                appName: "Notes", bundleID: "com.apple.Notes", text: "Hello, world.",
                insertedAt: Date(timeIntervalSinceReferenceDate: 780_000_002.125), anchorCaret: 13)
            let record = Self.record(mode: mode, receipt: receipt)
            try store.save(record, audio: nil)
            #expect(try store.takes(limit: 10) == [record])
            #expect(try store.take(id: record.id) == record)
            #expect(try store.take(id: UUID()) == nil)
        }
    }

    @Test func sealsAudioOnSaveAndOpensItOnRead() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let plain = randomBytes(3000)
            let audioURL = directory.appending(path: "take.m4a")
            try plain.write(to: audioURL)
            let record = Self.record()
            try store.save(record, audio: audioURL)

            let saved = try #require(try store.take(id: record.id))
            #expect(saved.audioPath == "takes/\(record.id.uuidString).m4a.enc")
            let sealedURL = store.directory.appending(path: "takes/\(record.id.uuidString).m4a.enc")
            let sealed = try Data(contentsOf: sealedURL)
            #expect(sealed.count == plain.count + SealedFile.nonceLength + SealedFile.tagLength)
            #expect(!sealed.contains(plain.prefix(64)))
            #expect(try store.audio(for: record.id) == plain)
        }
    }

    @Test func sealedAudioIsOwnerOnlyTheMomentItIsSaved() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let record = Self.record()
            try store.save(record, audioData: randomBytes(300))
            let sealed = store.directory.appending(path: TakeStore.audioPath(for: record.id))
            #expect(try posixPermissions(of: sealed) == Int(FolderLock.fileMode))
        }
    }

    @Test func aSealThatCannotBeWrittenSavesNoRow() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let sealedFolder = store.directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            #expect(chmod(sealedFolder, 0o500) == 0)
            defer { chmod(sealedFolder, 0o700) }
            let record = Self.record()
            #expect(throws: (any Error).self) {
                try store.save(record, audioData: randomBytes(300))
            }
            #expect(try store.take(id: record.id) == nil)
        }
    }

    @Test func aSaveThatFailsAfterItsSealIsWrittenLeavesNoFile() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE TABLE refused_parents (id TEXT PRIMARY KEY);
                        CREATE TABLE refused_takes (
                            takeID TEXT REFERENCES refused_parents(id) DEFERRABLE INITIALLY DEFERRED);
                        CREATE TRIGGER refuse_at_commit AFTER INSERT ON takes
                        BEGIN INSERT INTO refused_takes VALUES (NEW.id); END;
                        """)
            }
            let record = Self.record()
            #expect(throws: (any Error).self) {
                try store.save(record, audioData: randomBytes(300))
            }
            #expect(try store.take(id: record.id) == nil)
            let sealed = store.directory.appending(path: TakeStore.audioPath(for: record.id))
            #expect(!FileManager.default.fileExists(atPath: sealed.path(percentEncoded: false)))
        }
    }

    @Test func aTakeWhoseAudioWouldNotDeleteSavesAgainWithItsAudio() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let record = Self.record()
            let audio = randomBytes(300)
            try store.save(record, audioData: audio)
            let sealedFolder = store.directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            #expect(chmod(sealedFolder, 0o500) == 0)
            #expect(throws: (any Error).self) { try store.delete(id: record.id) }
            #expect(chmod(sealedFolder, 0o700) == 0)
            #expect(try store.take(id: record.id) == nil)

            var restored = record
            restored.audioPath = nil
            try store.save(restored, audioData: audio)
            #expect(try store.audio(for: record.id) == audio)
            let sealed = store.directory.appending(path: TakeStore.audioPath(for: record.id))
            #expect(try posixPermissions(of: sealed) == Int(FolderLock.fileMode))
        }
    }

    @Test func sealsAudioFromMemoryWithoutAPlaintextFile() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let plain = randomBytes(3000)
            let record = Self.record()
            try store.save(record, audioData: plain)

            let saved = try #require(try store.take(id: record.id))
            let audioPath = try #require(saved.audioPath)
            #expect(audioPath == "takes/\(record.id.uuidString).m4a.enc")
            #expect(try store.audio(for: record.id) == plain)
            let sealed = try Data(contentsOf: store.directory.appending(path: audioPath))
            #expect(!sealed.contains(plain.prefix(64)))
            let files = try FileManager.default.subpathsOfDirectory(atPath: directory.path())
            #expect(!files.contains { $0.hasSuffix(".m4a") })
        }
    }

    @Test func savingNoAudioDataKeepsNoAudio() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let record = Self.record()
            try store.save(record, audioData: nil)
            #expect(try store.take(id: record.id)?.audioPath == nil)
            #expect(throws: TakeStoreError.noAudio(record.id)) {
                try store.audio(for: record.id)
            }
        }
    }

    @Test func deleteRemovesTheRowAndTheAudio() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let audioURL = directory.appending(path: "take.m4a")
            try randomBytes(100).write(to: audioURL)
            let record = Self.record()
            try store.save(record, audio: audioURL)
            let sealedPath = store.directory.appending(path: TakeStore.audioPath(for: record.id))
            #expect(FileManager.default.fileExists(atPath: sealedPath.path()))

            try store.delete(id: record.id)
            #expect(try store.takes(limit: 10).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: sealedPath.path()))
            #expect(throws: TakeStoreError.notFound(record.id)) { try store.audio(for: record.id) }
        }
    }

    @Test func savesAndFetchesLevels() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var record = Self.record()
            record.levels = (0..<400).map { UInt8($0 % 256) }
            let silent = Self.record(startedAt: Date(timeIntervalSinceReferenceDate: 780_000_100))
            try store.save(record, audio: nil)
            try store.save(silent, audio: nil)
            #expect(try store.take(id: record.id)?.levels == record.levels)
            #expect(try store.take(id: silent.id)?.levels == [])
            #expect(try store.takes(limit: 10) == [silent, record])
        }
    }

    @Test func migratesAVersionOneDatabaseAndKeepsItsTakes() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let id = UUID()
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v1")
                try queue.write { db in
                    try db.execute(
                        sql: """
                            INSERT INTO takes (id, startedAt, durationMs, mode, rawText, finalText,
                            createdAt) VALUES (?, 780000000, 1500, '{"kind":"dictate"}', 'um hi',
                            'Hi.', 780000001)
                            """,
                        arguments: [id.uuidString])
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("levels"))
            let migrated = try #require(try store.take(id: id))
            #expect(migrated.finalText == "Hi.")
            #expect(migrated.levels.isEmpty)
            var updated = Self.record()
            updated.levels = [1, 2, 3]
            try store.save(updated, audio: nil)
            #expect(try store.take(id: updated.id)?.levels == [1, 2, 3])
        }
    }

    @Test func migratesAVersionTwoDatabaseAndReadsNoLiveText() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let id = UUID()
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v2")
                try queue.write { db in
                    try db.execute(
                        sql: """
                            INSERT INTO takes (id, startedAt, durationMs, mode, rawText, finalText,
                            createdAt, levels) VALUES (?, 780000000, 1500, '{"kind":"dictate"}',
                            'um hi', 'Hi.', 780000001, X'010203')
                            """,
                        arguments: [id.uuidString])
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("liveText"))
            let migrated = try #require(try store.take(id: id))
            #expect(migrated.rawText == "um hi")
            #expect(migrated.liveText == nil)
            #expect(migrated.levels == [1, 2, 3])
        }
    }

    @Test func migratesAVersionFiveDatabaseAndReadsNoMicrophone() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let id = UUID()
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v5")
                try queue.write { db in
                    try db.execute(
                        sql: """
                            INSERT INTO takes (id, startedAt, durationMs, mode, rawText, finalText,
                            createdAt, liveText) VALUES (?, 780000000, 1500, '{"kind":"dictate"}',
                            'um hi', 'Hi.', 780000001, 'Um, hi.')
                            """,
                        arguments: [id.uuidString])
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("microphone"))
            #expect(columns.contains("microphoneTransport"))
            #expect(columns.contains("bridgedMs"))
            let migrated = try #require(try store.take(id: id))
            #expect(migrated.liveText == "Um, hi.")
            #expect(migrated.microphone == nil)
            #expect(migrated.microphoneTransport == nil)
            #expect(migrated.bridgedMs == nil)
        }
    }

    @Test func migratesAVersionSixDatabaseAndReadsNoDictionaryChanges() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let id = UUID()
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v6")
                try queue.write { db in
                    try db.execute(
                        sql: """
                            INSERT INTO takes (id, startedAt, durationMs, mode, rawText, finalText,
                            createdAt, microphone) VALUES (?, 780000000, 1500, '{"kind":"dictate"}',
                            'um hi', 'Hi.', 780000001, 'AirPods Pro')
                            """,
                        arguments: [id.uuidString])
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("dictionaryChanges"))
            let migrated = try #require(try store.take(id: id))
            #expect(migrated.microphone == "AirPods Pro")
            #expect(migrated.dictionaryChanges.isEmpty)
            #expect(try store.fixOutcomes(takes: [id]).isEmpty)
        }
    }

    @Test func savesAndFetchesTheDictionaryChanges() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var changed = Self.record()
            changed.rawText = "log into etme and post grass"
            changed.finalText = "log into Aetme and Postgres"
            changed.dictionaryChanges = [
                DictionaryChange(
                    heard: "etme", written: "Aetme", range: 9..<14,
                    origin: .replacement(Replacement(spoken: "etme", written: "Aetme"))),
                DictionaryChange(
                    heard: "post grass", written: "Postgres", range: 19..<27,
                    origin: .matcher(term: "Postgres")),
            ]
            try store.save(changed, audio: nil)
            #expect(try store.take(id: changed.id) == changed)
            let untouched = Self.record(
                startedAt: Date(timeIntervalSinceReferenceDate: 780_000_100))
            try store.save(untouched, audio: nil)
            let column = try store.queue.read { db in
                try String.fetchOne(
                    db, sql: "SELECT dictionaryChanges FROM takes WHERE id = ?",
                    arguments: [untouched.id.uuidString])
            }
            #expect(column == nil)
        }
    }

    @Test func savesAndFetchesTheMicrophone() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var bridged = Self.record()
            bridged.microphone = "AirPods Pro"
            bridged.microphoneTransport = "bluetooth"
            bridged.bridgedMs = 700
            var builtIn = Self.record(startedAt: Date(timeIntervalSinceReferenceDate: 780_000_100))
            builtIn.microphone = "MacBook Pro Microphone"
            builtIn.microphoneTransport = "builtIn"
            try store.save(bridged, audio: nil)
            try store.save(builtIn, audio: nil)
            #expect(try store.take(id: bridged.id) == bridged)
            #expect(try store.take(id: builtIn.id)?.bridgedMs == nil)
            #expect(try store.takes(limit: 10) == [builtIn, bridged])
        }
    }

    @Test func savesAndFetchesTheLiveText() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            var passed = Self.record()
            passed.rawText = "um so the tidefield thing"
            passed.liveText = "Um, so the tide field thing."
            let live = Self.record(startedAt: Date(timeIntervalSinceReferenceDate: 780_000_100))
            try store.save(passed, audio: nil)
            try store.save(live, audio: nil)
            #expect(try store.take(id: passed.id) == passed)
            #expect(try store.take(id: live.id)?.liveText == nil)
            #expect(try store.takes(limit: 10) == [live, passed])
        }
    }

    @Test func aLaterPasteIsRecordedAsTheReceipt() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let record = Self.record()
            try store.save(record, audioData: nil)
            let receipt = Receipt(
                appName: "Mail", bundleID: "com.apple.mail", text: "Hello, world. ",
                insertedAt: Date(timeIntervalSinceReferenceDate: 780_000_050.5), anchorCaret: 14,
                pid: 42)

            try store.update(id: record.id, receipt: receipt)
            var expected = record
            expected.receipt = receipt
            #expect(try store.take(id: record.id) == expected)
            #expect(throws: TakeStoreError.self) {
                try store.update(id: UUID(), receipt: receipt)
            }
        }
    }

    @Test func aTakesLandingRoundTripsAndADropRecordsIt() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            var pointed = Self.record()
            pointed.landing = .pointed
            try store.save(pointed, audioData: nil)
            #expect(try store.take(id: pointed.id)?.landing == .pointed)
            let carried = Self.record(id: UUID())
            try store.save(carried, audioData: nil)
            #expect(try store.take(id: carried.id)?.landing == nil)
            try store.update(
                id: carried.id, receipt: Receipt(appName: "Messages", text: "x"),
                landing: .dropped(app: "Messages"))
            #expect(try store.take(id: carried.id)?.landing == .dropped(app: "Messages"))
        }
    }

    @Test func updateChangesOnlyTheFinalText() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let audio = randomBytes(300)
            var record = Self.record()
            record.levels = [4, 5, 6]
            try store.save(record, audioData: audio)
            let saved = try #require(try store.take(id: record.id))

            try store.update(id: record.id, finalText: "Hello, tech debt.")
            let updated = try #require(try store.take(id: record.id))
            #expect(updated.finalText == "Hello, tech debt.")
            #expect(updated.rawText == saved.rawText)
            #expect(updated.audioPath == saved.audioPath)
            #expect(updated.levels == saved.levels)
            #expect(updated.startedAt == saved.startedAt)
            var expected = saved
            expected.finalText = "Hello, tech debt."
            #expect(updated == expected)
            #expect(try store.audio(for: record.id) == audio)
        }
    }

    @Test func updatingAnUnknownIdThrows() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let id = UUID()
            #expect(throws: TakeStoreError.notFound(id)) {
                try store.update(id: id, finalText: "Nothing here.")
            }
        }
    }

    @Test func deletingAnUnknownIdIsNotAnError() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.delete(id: UUID())
        }
    }

    @Test func listsNewestFirstAndPagesBeforeADate() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let records = (1...5).map { index in
                Self.record(
                    startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000 + Double(index)))
            }
            for record in records.shuffled() {
                try store.save(record, audio: nil)
            }
            #expect(try store.takes(limit: 2) == [records[4], records[3]])
            #expect(try store.takes(limit: 10) == records.reversed())
            #expect(
                try store.takes(limit: 2, before: records[3].startedAt) == [records[2], records[1]])
            #expect(try store.takes(limit: 10, before: records[0].startedAt).isEmpty)
        }
    }

    @Test func audioForATakeSavedWithoutAudioThrows() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let record = Self.record()
            try store.save(record, audio: nil)
            #expect(throws: TakeStoreError.noAudio(record.id)) { try store.audio(for: record.id) }
        }
    }

    @Test func aDuplicateIdLeavesTheExistingTakeAndItsAudioIntact() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let first = randomBytes(200)
            let second = randomBytes(200)
            let firstURL = directory.appending(path: "first.m4a")
            let secondURL = directory.appending(path: "second.m4a")
            try first.write(to: firstURL)
            try second.write(to: secondURL)
            let record = Self.record()
            try store.save(record, audio: firstURL)

            var again = record
            again.finalText = "Something else."
            #expect(throws: (any Error).self) { try store.save(again, audio: secondURL) }
            let fetched = try store.take(id: record.id)
            let listed = try store.takes(limit: 1).first
            #expect(fetched == listed)
            #expect(try store.take(id: record.id)?.finalText == record.finalText)
            #expect(try store.audio(for: record.id) == first)
            let takesDirectory = store.directory.appending(path: "takes")
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: takesDirectory.path()).count
                    == 1)
        }
    }

    @Test func aMissingAudioFileSavesNothing() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let record = Self.record()
            #expect(throws: (any Error).self) {
                try store.save(record, audio: directory.appending(path: "missing.m4a"))
            }
            #expect(try store.takes(limit: 10).isEmpty)
        }
    }

    @Test func reopeningWithTheSameKeySeesTheData() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let record = Self.record()
            do {
                let store = try TakeStore(
                    directory: directory, custody: InMemoryKeyCustody(key: key))
                try store.save(record, audio: nil)
                try store.addWord("razah")
            }
            let reopened = try TakeStore(
                directory: directory, custody: InMemoryKeyCustody(key: key))
            #expect(try reopened.takes(limit: 10) == [record])
            #expect(try reopened.vocabulary().words == ["razah"])
        }
    }

    @Test func reopeningWithAnotherKeyFails() throws {
        try withTemporaryDirectory { directory in
            do {
                let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
                try store.save(Self.record(), audio: nil)
            }
            let path = directory.appending(path: "awaaz.sqlite").path(percentEncoded: false)
            #expect(throws: TakeStoreError.unreadableDatabase(path: path)) {
                try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            }
        }
    }
}
