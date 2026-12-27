import AwaazCore
import CommonCrypto
import CryptoKit
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D108
@Suite struct DeleteAllTests {
    static let day = Date(timeIntervalSinceReferenceDate: 780_000_000)
    static let said = "vorrelgrask"

    static func fill(_ store: TakeStore, takes: Int = 40) throws -> [TakeRecord] {
        let long = Array(repeating: said, count: 400).joined(separator: " ")
        let records = (0..<takes).map {
            TakeRecord(
                startedAt: day.addingTimeInterval(Double($0)), durationMs: 1000, rawText: long,
                finalText: long, mode: .dictate, appName: "Notes")
        }
        for record in records {
            try store.save(record, audioData: Data(said.utf8))
            try store.recordFixOutcome(outcome(of: record.id))
            try store.recordPendingFix(
                PendingFix(heard: said, written: "Vorrel", takeID: record.id, at: day))
        }
        for index in 0..<3 {
            let meeting = MeetingStoreTests.meeting(
                startedAt: day.addingTimeInterval(Double(index)), state: .ready)
            let speaker = MeetingSpeakerRecord(label: 1, name: said, nameSource: .meet)
            try store.createMeeting(meeting, speakers: [speaker])
            for line in 0..<20 {
                try store.appendLine(
                    to: meeting.id, track: .call, speakerID: speaker.id, start: Double(line),
                    end: Double(line) + 1, heard: said, text: said)
            }
            try store.addMeetingNames([MeetingName(name: said, source: .meet)], to: meeting.id)
            try store.addSpeakingMarks([SpeakingMark(name: said, start: 0, end: 1)], to: meeting.id)
            try store.addBookmark(at: 0.5, to: meeting.id)
        }
        return records
    }

    static func outcome(of take: UUID) -> FixOutcome {
        FixOutcome(takeID: take, kind: .learned, pasted: said, typed: said, at: day)
    }

    static func keep(in store: TakeStore) throws {
        for word in ["tarn", "Drellick", "it's \"quoted\""] { try store.addWord(word) }
        try store.queue.write { db in
            try db.execute(sql: "DELETE FROM vocabulary_words WHERE word = 'tarn'")
            try db.execute(sql: "INSERT INTO snippets VALUES ('sig', 'Best' || char(10) || 'W')")
            try db.execute(sql: "INSERT INTO app_profiles VALUES ('p', '{\"a\":1}')")
            try db.execute(sql: "INSERT INTO landing_boxes VALUES ('b', '{}')")
            try db.execute(sql: "INSERT INTO imports VALUES ('landing_boxes')")
            try db.execute(sql: "INSERT INTO learn_health VALUES ('n', 1, 2)")
            try db.execute(sql: "INSERT INTO never_learn VALUES ('a', 'b', 'told', NULL)")
            try db.execute(sql: "INSERT INTO learn_undos VALUES ('a', 'b', 2)")
            try db.execute(
                sql: """
                    INSERT INTO replacements (spoken, written, origin, createdAt)
                    VALUES ('plim', 'Plym', 'learned', 12.25)
                    """)
        }
    }

    static func deleteRowByRow(_ store: TakeStore) throws {
        try store.queue.write { db in
            for table in ["fix_outcomes", "pending_fixes", "takes", "meetings"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
        }
    }

    static func contents(of store: TakeStore) throws -> [String: [[DatabaseValue]]] {
        try store.queue.read { db in try contents(db) }
    }

    static func contents(_ db: Database) throws -> [String: [[DatabaseValue]]] {
        let tables = try String.fetchAll(
            db, sql: "SELECT name FROM main.sqlite_master WHERE type = 'table'")
        var contents = [
            "sqlite_master": try Row.fetchAll(
                db, sql: "SELECT type, name, tbl_name, sql FROM main.sqlite_master ORDER BY name"
            ).map { Array($0.databaseValues) }
        ]
        for table in tables {
            contents[table] = try Row.fetchAll(
                db, sql: "SELECT rowid, * FROM main.\"\(table)\" ORDER BY rowid"
            ).map { Array($0.databaseValues) }
        }
        return contents
    }

    static func decrypted(_ file: URL, key: DataKey) throws -> Data {
        let bytes = try Data(contentsOf: file)
        let page = 4096
        let reserved = 80
        let key = key.databaseKey.withUnsafeBytes { Data($0) }
        var plain = Data()
        for start in stride(from: 0, to: bytes.count, by: page) {
            let sealed = bytes[
                (start == 0 ? kCCKeySizeAES128 : start)..<(start + page - reserved)]
            let nonce = bytes[(start + page - reserved)..<(start + page - reserved + 16)]
            var out = Data(count: sealed.count)
            let status = out.withUnsafeMutableBytes { out in
                Data(sealed).withUnsafeBytes { sealed in
                    Data(nonce).withUnsafeBytes { nonce in
                        key.withUnsafeBytes { key in
                            CCCrypt(
                                CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), 0,
                                key.baseAddress, key.count, nonce.baseAddress, sealed.baseAddress,
                                sealed.count, out.baseAddress, out.count, nil)
                        }
                    }
                }
            }
            try #require(status == CCCryptorStatus(kCCSuccess))
            plain.append(out)
        }
        return plain
    }

    static func database(in store: TakeStore) -> URL {
        store.directory.appending(path: TakeStore.databaseName)
    }

    func files(in store: TakeStore) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(
            atPath: store.directory.path(percentEncoded: false)
        ).sorted()
    }

    @Test func itLeavesWhatDeletingEveryRowLeaves() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: custody)
            _ = try Self.fill(store)
            try Self.keep(in: store)
            try store.close()
            let twin = directory.appending(path: "twin")
            try FileManager.default.copyItem(at: store.directory, to: twin)
            let byRow = try TakeStore(directory: twin, custody: custody)
            let whole = try TakeStore(directory: store.directory, custody: custody)

            try Self.deleteRowByRow(byRow)
            try whole.deleteHistory()

            let left = try Self.contents(of: whole)
            #expect(try left == Self.contents(of: byRow))
            for table in TakeStore.historyTables { #expect(left[table] == [], "\(table)") }
            #expect(left["vocabulary_words"]?.count == 2)
            #expect(left["replacements"]?.count == 1)
            #expect(
                try whole.queue.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") }
                    == "ok")
        }
    }

    @Test func aTemporaryTableOnTheConnectionIsNeverCopiedForAKeptOne() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            _ = try Self.fill(store, takes: 2)
            try Self.keep(in: store)
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE TEMP TABLE beside (place INTEGER PRIMARY KEY AUTOINCREMENT, word TEXT);
                        INSERT INTO beside (word) VALUES ('a');
                        CREATE TEMP TABLE snippets (name TEXT, text TEXT);
                        """)
            }
            let before = try Self.contents(of: store)
            #expect(before["sqlite_sequence"]?.isEmpty == false)
            try store.deleteHistory()
            let left = try Self.contents(of: store)
            #expect(left["sqlite_sequence"] == before["sqlite_sequence"])
            #expect(left["snippets"] == before["snippets"])
            #expect(left["snippets"]?.count == 1)
        }
    }

    @Test func everyTableIsEitherHistoryOrKept() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let tables = try store.queue.read {
                try String.fetchAll(
                    $0,
                    sql: """
                        SELECT name FROM sqlite_master
                        WHERE type = 'table' AND name NOT GLOB 'sqlite_*'
                        """)
            }
            let kept: Set = [
                "grdb_migrations", "vocabulary_words", "replacements", "snippets", "app_profiles",
                "never_learn", "learn_undos", "learn_health", "landing_boxes", "imports",
            ]
            #expect(
                Set(tables) == TakeStore.historyTables.union(kept),
                "a new table holds words of a take or a meeting, or it does not: say which")
        }
    }

    @Test func noWordOfATakeOrMeetingIsLeftInTheFiles() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            _ = try Self.fill(store)
            try store.addWord("Drellick")
            try store.queue.write { try $0.execute(sql: "DELETE FROM takes WHERE rowid % 2 = 0") }
            let file = Self.database(in: store)
            let before = try Self.decrypted(file, key: key)
            #expect(before.contains(Data(Self.said.utf8)))

            try store.deleteHistory()
            try store.removeDeletedAudio()

            let after = try Self.decrypted(file, key: key)
            #expect(!after.contains(Data(Self.said.utf8)))
            #expect(after.contains(Data("Drellick".utf8)))
            #expect(after.count < before.count)
            #expect(try files(in: store) == [TakeStore.databaseName, "takes"])
            #expect(try posixPermissions(of: file) == Int(FolderLock.fileMode))
        }
    }

    @Test func openingCutsOffPagesACrashLeftPastTheEnd() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let custody = InMemoryKeyCustody(key: key)
            let store = try TakeStore(directory: directory, custody: custody)
            _ = try Self.fill(store)
            try store.addWord("Drellick")
            let file = Self.database(in: store)
            let before = try Data(contentsOf: file)
            try store.deleteHistory()
            try store.close()
            let whole = try Data(contentsOf: file)
            try (whole + before.dropFirst(whole.count)).write(to: file)
            #expect(try Self.decrypted(file, key: key).contains(Data(Self.said.utf8)))

            let beside = try TakeStore(directory: directory, custody: custody, sweepsAudio: false)
            #expect(try beside.vocabulary().words == ["Drellick"])
            try beside.close()
            #expect(try Data(contentsOf: file).count == before.count)

            let opened = try TakeStore(directory: directory, custody: custody)
            #expect(try Data(contentsOf: file).count == whole.count)
            #expect(try !Self.decrypted(file, key: key).contains(Data(Self.said.utf8)))
            #expect(try opened.vocabulary().words == ["Drellick"])
            let next = TakeStoreTests.record()
            try opened.save(next, audioData: nil)
            #expect(try opened.takes(limit: 5).map(\.id) == [next.id])
        }
    }

    @Test func theStoreWorksOnAfterItAndAgainWithNothingLeft() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: directory, custody: custody)
            try store.deleteHistory()
            _ = try Self.fill(store, takes: 3)
            #expect(try store.takes(limit: 10).count == 3)
            try store.deleteHistory()
            try store.deleteHistory()
            #expect(try store.takes(limit: 10).isEmpty)
            _ = try Self.fill(store, takes: 2)
            try store.close()
            let reopened = try TakeStore(directory: directory, custody: custody)
            #expect(try reopened.takes(limit: 10).count == 2)
            #expect(try reopened.meetings(limit: 10).count == 3)
        }
    }

    @Test func aStoreAnotherConnectionReadsKeepsEverything() throws {
        try withTemporaryDirectory { directory in
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: directory, custody: custody)
            let takes = try Self.fill(store, takes: 5)
            let reader = try TakeStore(directory: directory, custody: custody, sweepsAudio: false)
            try reader.queue.inTransaction(.deferred) { db in
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM takes")
                #expect(count == 5)
                #expect(throws: DatabaseError.self) { try store.deleteHistory() }
                return .commit
            }
            #expect(try store.takes(limit: 10).count == 5)
            #expect(try store.meetings(limit: 10).count == 3)
            #expect(try store.pendingFixes().count == 5)
            #expect(try store.audio(for: takes[0].id) == Data(Self.said.utf8))
            try store.deleteHistory()
            #expect(try store.takes(limit: 10).isEmpty)
        }
    }

    @Test func audioOfATakeSavedMeanwhileStays() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let takes = try Self.fill(store, takes: 4)
            try store.deleteHistory()
            let before = TakeStoreTests.record()
            try store.save(before, audioData: Data([1]))
            let during = TakeStoreTests.record()
            var again = Array(takes[1...2])
            for index in again.indices { again[index].audioPath = nil }
            let late = TakeStoreTests.record()
            var steps = [[during, again[0]], [late, again[1]]]
            try store.removeDeletedAudio {
                #expect(throws: Never.self) {
                    for take in steps.removeFirst() {
                        try store.save(take, audioData: Data(take.id.uuidString.utf8))
                    }
                }
            }
            #expect(steps.isEmpty)
            #expect(try store.audio(for: before.id) == Data([1]))
            for take in again + [during, late] {
                #expect(try store.audio(for: take.id) == Data(take.id.uuidString.utf8))
            }
            #expect(try store.sealedAudioFiles().count == 5)

            try store.deleteHistory()
            try store.removeDeletedAudio()
            #expect(try store.sealedAudioFiles().isEmpty)
        }
    }

    @Test func audioOfATakeDeletedAndPutBackMeanwhileStays() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            _ = try Self.fill(store, takes: 2)
            try store.deleteHistory()
            let take = TakeStoreTests.record()
            try store.save(take, audioData: Data([1]))
            var steps = [
                { try store.delete(id: take.id) }, { try store.save(take, audioData: Data([1])) },
            ]
            try store.removeDeletedAudio {
                #expect(throws: Never.self) { try steps.removeFirst()() }
            }
            #expect(steps.isEmpty)
            #expect(try store.audio(for: take.id) == Data([1]))
            #expect(try store.sealedAudioFiles().count == 1)
        }
    }

    @Test func aFileThatWillNotGoIsReported() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            _ = try Self.fill(store, takes: 2)
            try store.deleteHistory()
            let folder = directory.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            #expect(chmod(folder, 0o500) == 0)
            defer { chmod(folder, 0o700) }
            #expect(throws: POSIXError.self) { try store.removeDeletedAudio() }
            #expect(try store.hasHistory())
            #expect(chmod(folder, 0o700) == 0)
            try store.removeDeletedAudio()
            #expect(try !store.hasHistory())
        }
    }
}
