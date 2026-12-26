import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D118
@Suite struct TakeWordsStoreTests {
    static let heard = "plim the vorrel and grask it twice"

    static func words(of text: String = heard, alternativesEvery: Int = 3) -> [HeardWord] {
        text.split(separator: " ").enumerated().map { index, word in
            let unsure = index % alternativesEvery == 1
            return HeardWord(
                text: String(word), start: Double(index * 480 + 160) / 1000,
                end: Double(index * 480 + 400) / 1000, confidence: unsure ? 0.412 : 0.987,
                alternatives: unsure
                    ? [
                        HeardWord.Alternative(text: String(word) + "s", score: 0.305),
                        HeardWord.Alternative(text: "b" + String(word.dropFirst()), score: 0.052),
                    ] : [])
        }
    }

    static func record(words: [HeardWord]?, at seconds: Double = 0) -> TakeRecord {
        TakeRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000 + seconds),
            durationMs: 3400, rawText: heard, finalText: "Plim the vorrel and grask it twice.",
            mode: .dictate, words: words)
    }

    @Test func migratesAVersionSixteenStoreKeepingEveryTakeWithNoWords() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            let ids = [UUID(), UUID(), UUID()]
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v16")
                try queue.write { db in
                    for (index, id) in ids.enumerated() {
                        try db.execute(
                            sql: """
                                INSERT INTO takes (id, startedAt, durationMs, mode, rawText,
                                finalText, createdAt) VALUES (?, ?, 1500, '{"kind":"dictate"}',
                                'plim the vorrel', 'Plim the vorrel.', 780000001)
                                """,
                            arguments: [id.uuidString, 780_000_000 + index])
                    }
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("words"))
            let takes = try store.takes(limit: 10)
            #expect(Set(takes.map(\.id)) == Set(ids))
            #expect(takes.allSatisfy { $0.words == nil && $0.rawText == "plim the vorrel" })
            let fresh = Self.record(words: Self.words(), at: 10)
            try store.save(fresh, audio: nil)
            #expect(try store.take(id: fresh.id)?.words == Self.words())
        }
    }

    @Test func savesWordsToTheThousandthAndATakeWithoutThemReadsNone() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let heard = Self.record(words: Self.words())
            let none = Self.record(words: nil, at: 1)
            try store.save(heard, audio: nil)
            try store.save(none, audio: nil)
            #expect(try store.take(id: heard.id) == heard)
            #expect(try store.take(id: none.id)?.words == nil)
            let column = try store.queue.read { db in
                try Data.fetchOne(
                    db, sql: "SELECT words FROM takes WHERE id = ?",
                    arguments: [none.id.uuidString])
            }
            #expect(column == nil)
        }
    }

    @Test func listSearchAndSinceReadsLeaveTheWordsOutAndOneTakeReadsThem() async throws {
        try await withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let take = Self.record(words: Self.words())
            try store.save(take, audio: nil)
            let listed = try store.takes(limit: 10)
            let later = take.startedAt.addingTimeInterval(1)
            let found = try await store.takes(matching: "vorrel", limit: 10, before: later)
            let reread = try store.takes([take.id], matching: "vorrel", before: later)
            let since = try store.takes(since: take.startedAt)
            for read in [listed, found, reread, since] {
                #expect(read.map(\.id) == [take.id])
                #expect(read.first?.words == nil)
                #expect(read.first?.rawText == Self.heard)
            }
            #expect(try store.take(id: take.id)?.words == Self.words())
        }
    }

    @Test func wordsThisBuildCannotReadLeaveAnExportedTakeReadable() throws {
        let take = Self.record(words: Self.words())
        var json = try #require(
            try JSONSerialization.jsonObject(with: Exporter.encoder.encode(take))
                as? [String: Any])
        json["words"] = [["text": "plim"]]
        let read = try Exporter.decoder.decode(
            TakeRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(read.rawText == Self.heard)
        #expect(read.words == nil)
    }

    @Test func migratingToSeventeenIgnoresAnOrphanRowElsewhere() throws {
        try withTemporaryDirectory { directory in
            let key = DataKey.random()
            do {
                let path = directory.appending(path: TakeStore.databaseName)
                let queue = try DatabaseQueue(
                    path: path.path(percentEncoded: false),
                    configuration: TakeStore.configuration(key: key))
                try Migrations.migrator.migrate(queue, upTo: "v16")
                try queue.writeWithoutTransaction { db in
                    try db.execute(sql: "PRAGMA foreign_keys = OFF")
                    try db.execute(
                        sql: """
                            INSERT INTO meeting_marks (meetingID, name, startSeconds, endSeconds)
                            VALUES ('gone', 'plim', 1, 2)
                            """)
                }
            }
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody(key: key))
            let columns = try store.queue.read { db in try db.columns(in: "takes").map(\.name) }
            #expect(columns.contains("words"))
        }
    }

    @Test func aWordBlobThisBuildCannotReadLeavesTheTakeReadable() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let take = Self.record(words: Self.words())
            try store.save(take, audio: nil)
            try store.queue.write { db in
                try db.execute(
                    sql: "UPDATE takes SET words = ? WHERE id = ?",
                    arguments: [Data("[\"plim\",1]".utf8), take.id.uuidString])
            }
            let read = try #require(try store.take(id: take.id))
            #expect(read.rawText == Self.heard)
            #expect(read.words == nil)
        }
    }

    @Test func theExportWritesEachWordKeyed() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(
                directory: directory.appending(path: "store"), custody: InMemoryKeyCustody())
            let take = Self.record(words: Self.words())
            try store.save(take, audio: nil)
            let folder = try Exporter(store: store).export(
                ids: [take.id], to: directory.appending(path: "out"))
            let json = try Data(contentsOf: folder.appending(path: "takes.json"))
            let decoded = try Exporter.decoder.decode([TakeRecord].self, from: json)
            #expect(decoded.first?.words == Self.words())
            let text = String(decoding: json, as: UTF8.self)
            #expect(text.contains("\"words\" : ["))
            #expect(text.contains("\"confidence\" : "))
            #expect(text.contains("\"alternatives\" : ["))
        }
    }

    // ADR 0007 D118
    @Test func aTakesWordsCostFewBytesAndLittleTime() throws {
        let text = (0..<60).map { ["plim", "vorrel", "grask", "the", "twice"][$0 % 5] }
            .joined(separator: " ")
        let words = Self.words(of: text)
        let bytes = try JSONEncoder().encode(StoredHeardWords(words)).count
        let keyed = try JSONEncoder().encode(words).count
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let takes = 200
            let clock = ContinuousClock()
            var without = Duration.zero
            var withWords = Duration.zero
            for index in 0..<takes {
                var plain = Self.record(words: nil, at: Double(index * 2))
                plain.rawText = text
                without += try clock.measure {
                    try store.save(plain, audio: nil)
                    _ = try store.take(id: plain.id)
                }
                var heard = Self.record(words: words, at: Double(index * 2 + 1))
                heard.rawText = text
                withWords += try clock.measure {
                    try store.save(heard, audio: nil)
                    _ = try store.take(id: heard.id)
                }
            }
            let added = (withWords - without) / takes
            let blob = try JSONEncoder().encode(StoredHeardWords(words))
            let listRead = try clock.measure {
                for _ in 0..<takes {
                    _ = try JSONDecoder().decode(StoredHeardWords.self, from: blob)
                }
            }
            print(
                "take words: \(words.count) words, \(bytes) bytes stored (\(keyed) keyed), "
                    + "\(Double(bytes) / Double(words.count)) bytes a word, "
                    + "\(added) added to a save and read of one take, "
                    + "\(listRead) to decode the words of \(takes) takes, which list reads leave out"
            )
        }
        #expect(Double(bytes) / Double(words.count) < 40)
        #expect(bytes * 2 < keyed)
    }
}
