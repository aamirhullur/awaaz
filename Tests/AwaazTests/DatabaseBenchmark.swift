import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore
@testable import AwaazWriting

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct DatabaseBenchmark {
    typealias Kit = DatabaseBenchKit

    @Test(arguments: [1_000, 20_000, 100_000]) func takes(count: Int) throws {
        try Kit.withFolder { folder in
            let custody = InMemoryKeyCustody()
            let now = AppClock.now
            let seeded = try TakeStore(directory: folder, custody: custody)
            let ids = try Kit.seedTakes(count, into: seeded, now: now)
            try seeded.close()
            let tag = "takes=\(count)"
            print("BENCH \(tag) file \(Kit.megabytes(of: folder)) MB")

            try Kit.measure("\(tag) open store", 3) {
                let opened = try TakeStore(directory: folder, custody: custody)
                try opened.close()
            }
            try Kit.measure("\(tag) open store, no audio sweep", 3) {
                let opened = try TakeStore(
                    directory: folder, custody: custody, sweepsAudio: false)
                try opened.close()
            }
            let store = try TakeStore(directory: folder, custody: custody)
            let history = HistoryModel()
            history.store = store
            #expect(history.error == nil)
            Kit.measure("\(tag) HistoryModel.reload (main, each take)", 20) { history.reload() }
            for typed in ["quz", "vorrel", "grask the"] {
                history.query = ""
                Kit.measure("\(tag) HistoryModel search '\(typed)' (main, each key)", 1) {
                    history.query = typed
                }
            }
            history.query = ""

            let before = now.addingTimeInterval(-2 * 86_400)
            let parts: [(String, () throws -> Void)] = [
                ("hasHistory", { _ = try store.hasHistory() }),
                ("takes(limit 200)", { _ = try store.takes(limit: 200) }),
                (
                    "stats week",
                    {
                        _ = try store.stats(
                            from: now.addingTimeInterval(-7 * 86_400), to: now)
                    }
                ),
                ("fixOutcomes 200", { _ = try store.fixOutcomes(takes: Array(ids.prefix(200))) }),
                ("take(id)", { _ = try store.take(id: ids[count / 2]) }),
                ("oldestTakeStart", { _ = try store.oldestTakeStart() }),
                ("vocabulary", { _ = try store.vocabulary() }),
                ("replacementRecords", { _ = try store.replacementRecords() }),
                ("recordFirings 1", { try store.recordFirings(spoken: ["heard 1"]) }),
                (
                    "expirePendingFixes (each take)",
                    { _ = try store.expirePendingFixes(before: .distantPast) }
                ),
                (
                    "prune with a window, nothing due (each take)",
                    { _ = try store.deleteTakes(startedBefore: .distantPast) }
                ),
            ]
            for (name, body) in parts { try Kit.measure("\(tag) \(name)", 15, body) }
            try Kit.measure("\(tag) search none", 3) {
                _ = try store.takes(matching: "quzzt", limit: 201, before: before)
            }
            try Kit.measure("\(tag) search common", 3) {
                _ = try store.takes(matching: "vorrel", limit: 201, before: before)
            }
            try Kit.measure("\(tag) heardTranscripts (each fix)", 3) {
                _ = try store.heardTranscripts()
            }
            try Kit.waitBehind("\(tag) take(id) behind heardTranscripts", store) {
                _ = try store.heardTranscripts()
            } small: {
                _ = try store.take(id: ids[0])
            }
            let audio = Data(repeating: 7, count: 120_000)
            try Kit.measure("\(tag) save with audio", 30) {
                try store.save(Kit.take(at: now, index: 3), audioData: audio)
            }
            let receipt = try #require(Kit.take(at: now, index: 3).receipt)
            try Kit.measure("\(tag) update receipt (main)", 30) {
                try store.update(id: ids[1], receipt: receipt)
            }
            do {
                _ = try store.fixOutcomes(takes: ids)
                print("BENCH \(tag) export's fixOutcomes of every id: works")
            } catch {
                print(
                    "BENCH \(tag) export's fixOutcomes of every id FAILS: \("\(error)".prefix(80))")
            }
            try Kit.measure("\(tag) export's take(id) loop, 1000 takes", 3) {
                for id in ids.prefix(1000) { _ = try store.take(id: id) }
            }
            try Self.takeCandidates(store, tag: tag, before: before, ids: ids)
            try store.close()
            try Kit.measure("\(tag) CANDIDATE open store, audioPath index", 5) {
                let opened = try TakeStore(directory: folder, custody: custody)
                try opened.close()
            }
        }
    }

    private static func takeCandidates(
        _ store: TakeStore, tag: String, before: Date, ids: [UUID]
    ) throws {
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = -65536") }
        try Kit.measure("\(tag) CANDIDATE 64 MB cache, search none", 3) {
            _ = try store.takes(matching: "quzzt", limit: 201, before: before)
        }
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = -2000") }
        try Kit.measure("\(tag) CANDIDATE build indexes", 1) {
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE INDEX bench_audio ON takes(audioPath) WHERE audioPath IS NOT NULL;
                        CREATE INDEX bench_text
                            ON takes(startedAt, id, rawText, finalText, appName);
                        """)
            }
        }
        try Kit.measure("\(tag) CANDIDATE prune with a window, audioPath index", 5) {
            _ = try store.deleteTakes(startedBefore: .distantPast)
        }
        try Kit.measure("\(tag) CANDIDATE heardTranscripts, covering index", 5) {
            _ = try store.heardTranscripts()
        }
        func covering(_ text: String) throws -> Int {
            let like = TakeStore.likePattern(text)
            return try store.queue.read { db in
                try TakeRow.listed.filter(
                    sql: """
                        rowid IN (SELECT rowid FROM takes INDEXED BY bench_text
                        WHERE startedAt < ? AND (finalText LIKE ? ESCAPE '\\'
                        OR rawText LIKE ? ESCAPE '\\' OR appName LIKE ? ESCAPE '\\')
                        ORDER BY startedAt DESC LIMIT 201)
                        """,
                    arguments: [before.timeIntervalSinceReferenceDate, like, like, like]
                )
                .order(sql: "startedAt DESC, createdAt DESC").fetchAll(db).map { try $0.record() }
                .count
            }
        }
        for text in ["quzzt", "vorrel"] {
            try Kit.measure("\(tag) CANDIDATE search '\(text)', covering index", 5) {
                _ = try covering(text)
            }
        }
        try Kit.measure("\(tag) CANDIDATE build trigram index", 1) {
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE VIRTUAL TABLE bench_find USING fts5(
                            finalText, rawText, appName,
                            content='takes', content_rowid='rowid', tokenize='trigram');
                        INSERT INTO bench_find(bench_find) VALUES ('rebuild');
                        """)
            }
        }
        for text in ["quzzt", "vorrel", "rare \(ids.count / 2) "] {
            let like = TakeStore.likePattern(text)
            var found = 0
            try Kit.measure("\(tag) CANDIDATE search '\(text)', trigram", 5) {
                found = try store.queue.read { db in
                    try TakeRow.listed.filter(
                        sql: """
                            rowid IN (SELECT rowid FROM bench_find WHERE bench_find MATCH ?)
                            AND startedAt < ? AND (finalText LIKE ? ESCAPE '\\'
                            OR rawText LIKE ? ESCAPE '\\' OR appName LIKE ? ESCAPE '\\')
                            """,
                        arguments: [
                            "\"\(text)\"", before.timeIntervalSinceReferenceDate, like, like, like,
                        ]
                    )
                    .order(sql: "startedAt DESC, createdAt DESC").limit(201).fetchAll(db)
                    .map { try $0.record() }.count
                }
            }
            let now = try store.takes(matching: text, limit: 201, before: before).count
            print("BENCH \(tag) trigram finds \(found), the scan \(now)")
        }
        let bytes = try store.queue.read { db in
            try Int.fetchOne(
                db, sql: "SELECT SUM(LENGTH(block)) FROM bench_find_data") ?? 0
        }
        print("BENCH \(tag) trigram index \(bytes / 1_000_000) MB")
    }

    @Test(arguments: [50, 500, 3_000]) func meetings(count: Int) throws {
        try Kit.withFolder { folder in
            let custody = InMemoryKeyCustody()
            let now = AppClock.now
            let store = try TakeStore(directory: folder, custody: custody)
            let ids = try Kit.seedMeetings(count, lines: 600, into: store, now: now)
            let tag = "meetings=\(count)"
            print("BENCH \(tag) file \(Kit.megabytes(of: folder)) MB")
            let live = ids[0]

            let model = MeetingsModel()
            model.store = store
            #expect(model.error == nil)
            Kit.measure("\(tag) MeetingsModel.reload, list only (main)", 10) { model.reload() }
            model.open(live)
            #expect(model.error == nil)
            Kit.measure("\(tag) MeetingsModel.reload, live call open (main, each line)", 10) {
                model.reload()
            }
            for lines in [2_400] where count == 500 {
                try Kit.addLines(lines, to: live, in: store, from: 600)
                Kit.measure("\(tag) MeetingsModel.reload, 3000-line call open (main)", 10) {
                    model.reload()
                }
            }
            for limit in [1, 25, 50, 100, 201] {
                try Kit.measure("\(tag) meetings(limit \(limit))", 5) {
                    _ = try store.meetings(limit: limit)
                }
            }
            let parts: [(String, () throws -> Void)] = [
                ("meeting(id)", { _ = try store.meeting(id: ids[1]) }),
                ("meetingRecord", { _ = try store.meetingRecord(id: ids[1]) }),
                ("voiceprints", { _ = try store.voiceprints() }),
                (
                    "appendLine",
                    {
                        _ = try store.appendLine(
                            to: live, track: .call, start: 9000, end: 9008, heard: Kit.text(5),
                            text: Kit.text(5), words: Kit.meetingWords(5, at: 9000))
                    }
                ),
                (
                    "deleteMeetings, nothing due",
                    { _ = try store.deleteMeetings(startedBefore: .distantPast) }
                ),
                ("interruptUnfinishedMeetings", { _ = try store.interruptUnfinishedMeetings() }),
            ]
            for (name, body) in parts { try Kit.measure("\(tag) \(name)", 15, body) }
            try Kit.measure("\(tag) meetings(matching none), no caller in the app", 2) {
                _ = try store.meetings(matching: "quzzt", limit: 50, before: .distantFuture)
            }
            if count <= 500 {
                let start = Kit.footprint()
                var held = 0
                try Kit.measure("\(tag) exportSnapshot", 1) {
                    let snapshot = try store.exportSnapshot()
                    held = Kit.footprint() - start + snapshot.meetings.count * 0
                }
                print("BENCH \(tag) exportSnapshot holds \(held / 1_000_000) MB")
            }
            try Self.meetingCandidates(store, tag: tag, open: ids[1], live: live)
            try Kit.measure("\(tag) deleteMeeting", 1) { try store.deleteMeeting(id: ids[2]) }
        }
    }

    private static func meetingCandidates(
        _ store: TakeStore, tag: String, open: UUID, live: UUID
    ) throws {
        for (name, column) in [
            ("COUNT(*)", "(SELECT COUNT(*) FROM meeting_lines WHERE meetingID = meetings.id)"),
            (
                "MAX(endSeconds)",
                "(SELECT MAX(endSeconds) FROM meeting_lines WHERE meetingID = meetings.id)"
            ),
            (
                "you",
                """
                (SELECT speakerID FROM meeting_lines WHERE meetingID = meetings.id
                AND track = 'you' AND speakerID IS NOT NULL ORDER BY startSeconds, id LIMIT 1)
                """
            ),
        ] {
            try Kit.measure("\(tag) list split, \(name) alone", 5) {
                _ = try store.queue.read { db in
                    try Row.fetchAll(
                        db,
                        sql:
                            "SELECT \(column) FROM meetings ORDER BY startedAt DESC, id DESC LIMIT 201"
                    )
                }
            }
        }
        try Kit.measure("\(tag) CANDIDATE open meeting without word times", 10) {
            _ = try store.queue.read { db in
                try Row.fetchAll(
                    db,
                    sql: """
                        SELECT id, track, speakerID, startSeconds, endSeconds, heard, text, edited
                        FROM meeting_lines WHERE meetingID = ? ORDER BY startSeconds, id
                        """, arguments: [open.uuidString]
                ).map { ($0["id"] as Int64, $0["heard"] as String, $0["text"] as String) }
            }
        }
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = -65536") }
        try Kit.measure("\(tag) CANDIDATE 64 MB cache, meetings(limit 201)", 6) {
            _ = try store.meetings(limit: 201)
        }
        try store.queue.write { try $0.execute(sql: "PRAGMA cache_size = -2000") }
        try Kit.measure("\(tag) CANDIDATE build line indexes", 1) {
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE INDEX bench_end ON meeting_lines(meetingID, endSeconds);
                        CREATE INDEX bench_you ON meeting_lines(meetingID, startSeconds)
                            WHERE track = 'you' AND speakerID IS NOT NULL;
                        """)
            }
        }
        try Kit.measure("\(tag) CANDIDATE two indexes, meetings(limit 201) unchanged", 10) {
            _ = try store.meetings(limit: 201)
        }
        try Kit.measure("\(tag) CANDIDATE only the live meeting's row and its new lines", 10) {
            _ = try store.meetings(limit: 1)
            _ = try store.queue.read { db in
                try MeetingLineRow.fetchAll(
                    db,
                    sql: "SELECT * FROM meeting_lines WHERE meetingID = ? AND startSeconds > ?",
                    arguments: [live.uuidString, 2980.0]
                ).map { try $0.record() }
            }
        }
    }

    @Test func plans() throws {
        try Kit.withFolder { folder in
            let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
            let now = AppClock.now
            let ids = try Kit.seedTakes(400, into: store, now: now)
            let meetings = try Kit.seedMeetings(5, lines: 40, into: store, now: now)
            let log = Kit.Statements()
            try store.queue.read { db in
                db.trace { event in
                    if case .statement(let statement) = event {
                        log.add(statement.sql, statement.expandedSQL)
                    }
                }
            }
            let some = Array(ids.prefix(3))
            _ = try store.hasHistory()
            _ = try store.takes(limit: 200)
            _ = try store.takes(limit: 1, before: now)
            _ = try store.takes(since: now.addingTimeInterval(-86_400))
            _ = try store.takes(matching: "vorrel", limit: 201, before: now)
            _ = try store.take(id: ids[0])
            _ = try store.stats(from: now.addingTimeInterval(-86_400), to: now)
            _ = try store.countTakes(startedBefore: now)
            _ = try store.oldestTakeStart()
            _ = try store.fixOutcomes(takes: some)
            _ = try store.pendingFixes(takes: some)
            _ = try store.pendingFixes(heard: "heard")
            _ = try store.pendingFixes()
            _ = try store.expirePendingFixes(before: .distantPast)
            _ = try store.heardTranscripts()
            _ = try store.vocabulary()
            _ = try store.wordRecords()
            _ = try store.replacementRecords()
            _ = try store.learnHealth()
            _ = try store.boxMemory()
            try store.recordFirings(spoken: ["heard 1"])
            try store.setFixOutcomesNoticed(true, takes: some)
            try store.update(id: ids[0], finalText: "Plim.")
            _ = try store.learnReplacement(Replacement(spoken: "plim", written: "Plym"))
            _ = try store.undoLearned(spoken: "plim")
            try store.delete(id: ids[1])
            _ = try store.deleteTakes(startedBefore: now.addingTimeInterval(-3 * 86_400))
            _ = try store.meetings(limit: 201)
            _ = try store.meeting(id: meetings[0])
            _ = try store.storedMeeting(id: meetings[0])
            _ = try store.meetings(matching: "vorrel", limit: 50, before: .distantFuture)
            _ = try store.voiceprints()
            _ = try store.exportSnapshot()
            _ = try store.titleUntitledMeeting(id: meetings[0], "Plan")
            _ = try store.nameUnsortedLines(of: meetings[0], track: .you, to: "Plim")
            _ = try store.deleteMeetings(startedBefore: .distantPast)
            _ = try store.interruptUnfinishedMeetings()
            try store.queue.read { db in
                db.trace(nil)
                for sql in log.all {
                    let steps = try Row.fetchAll(
                        db,
                        sql: "EXPLAIN QUERY PLAN " + sql.expanded.replacing("Inf", with: "9e999")
                    )
                    .map { $0["detail"] as String }.joined(separator: " | ")
                    print("BENCH PLAN \(sql.short) => \(steps)")
                }
            }
        }
    }

    @Test(arguments: [20_000, 100_000]) func followTakes(count: Int) throws {
        try Kit.withFolder { folder in
            let now = AppClock.now
            let custody = InMemoryKeyCustody()
            let store = try TakeStore(directory: folder, custody: custody)
            _ = try Kit.seedTakes(count, into: store, now: now)
            FolderLock.apply(to: folder)
            let tag = "follow takes=\(count)"
            let takes = folder.appending(path: TakeStore.takesDirectoryName)
                .path(percentEncoded: false)
            for round in 1...2 {
                Kit.measure("\(tag) open split \(round): FolderLock.apply", 3) {
                    _ = FolderLock.apply(to: folder)
                }
                try Kit.measure("\(tag) open split \(round): sealedAudioFiles", 3) {
                    _ = try store.sealedAudioFiles()
                }
                try Kit.measure("\(tag) open split \(round): claimed paths read", 3) {
                    _ = try store.queue.read { db in
                        try String.fetchAll(
                            db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL")
                    }
                }
                try Kit.measure("\(tag) open split \(round): connect and migrate", 3) {
                    let path = folder.appending(path: TakeStore.databaseName)
                        .path(percentEncoded: false)
                    let database = try DatabaseQueue(
                        path: path,
                        configuration: TakeStore.configuration(key: custody.loadOrCreate()))
                    try Migrations.migrator.migrate(database)
                    try database.close()
                }
                var loose = 0
                Kit.measure("\(tag) CANDIDATE \(round): readdir and fstatat, no URLs", 3) {
                    loose = Kit.looseFiles(in: takes)
                }
                print("BENCH \(tag) readdir finds \(loose) loose files")
            }

            let heard = try store.heardTranscripts()
            let rule = Shaper(
                replacements: [Replacement(spoken: "sollow tarn", written: "Sollotarn")],
                snippets: [])
            Kit.measure("\(tag) learner replay of one rule over every transcript", 1) {
                _ = heard.filter { rule.expand($0.text) != $0.text }.count
            }

            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE VIRTUAL TABLE bench_find USING fts5(
                            finalText, rawText, appName,
                            content='takes', content_rowid='rowid', tokenize='trigram');
                        INSERT INTO bench_find(bench_find) VALUES ('rebuild');
                        """)
            }
            for text in ["vorrel", "grask the", "quzzt"] {
                let like = TakeStore.likePattern(text)
                try Kit.measure("\(tag) CANDIDATE trigram newest rowid first '\(text)'", 5) {
                    _ = try store.queue.read { db in
                        try TakeRow.listed.filter(
                            sql: """
                                rowid IN (SELECT rowid FROM bench_find WHERE bench_find MATCH ?
                                ORDER BY rowid DESC LIMIT 400) AND (finalText LIKE ? ESCAPE '\\'
                                OR rawText LIKE ? ESCAPE '\\' OR appName LIKE ? ESCAPE '\\')
                                """, arguments: ["\"\(text)\"", like, like, like]
                        )
                        .order(sql: "startedAt DESC, createdAt DESC").limit(201).fetchAll(db)
                        .map { try $0.record() }.count
                    }
                }
            }
            try Kit.measure("\(tag) CANDIDATE transcripts holding 'sollow tarn', trigram", 5) {
                _ = try store.queue.read { db in
                    try Row.fetchAll(
                        db,
                        sql: """
                            SELECT id, startedAt, rawText FROM takes WHERE rowid IN
                            (SELECT rowid FROM bench_find WHERE bench_find MATCH ?)
                            """, arguments: ["rawText : \"sollow tarn\""])
                }
            }
        }
    }

    @Test func followMeetings() throws {
        try Kit.withFolder { folder in
            let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
            let ids = try Kit.seedMeetings(500, lines: 600, into: store, now: AppClock.now)
            let tag = "follow meetings=500"
            let model = MeetingsModel()
            Kit.measure("\(tag) store given to MeetingsModel at launch (main)", 1) {
                model.store = store
            }
            model.open(ids[0])
            Kit.measure("\(tag) MeetingsModel.reload, live call open", 10) { model.reload() }
            Kit.measure("\(tag) click a meeting: MeetingsModel.open", 10) { model.open(ids[4]) }
            try Kit.measure("\(tag) the live row alone: meetings(limit 1)", 10) {
                _ = try store.meetings(limit: 1)
            }
            try Kit.measure("\(tag) the live row alone and lines after the last seen", 10) {
                _ = try store.meetings(limit: 1)
                _ = try store.queue.read { db in
                    try MeetingLineRow.fetchAll(
                        db, sql: "SELECT * FROM meeting_lines WHERE meetingID = ? AND id > ?",
                        arguments: [ids[0].uuidString, Int64.max - 1]
                    ).map { try $0.record() }
                }
            }
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE INDEX bench_end ON meeting_lines(meetingID, endSeconds);
                        CREATE INDEX bench_you ON meeting_lines(meetingID, startSeconds)
                            WHERE track = 'you' AND speakerID IS NOT NULL;
                        """)
            }
            Kit.measure("\(tag) CANDIDATE two indexes, click a meeting", 10) {
                model.open(ids[4])
            }
            try Kit.measure("\(tag) two indexes, meetings(limit 201)", 10) {
                _ = try store.meetings(limit: 201)
            }
            for (name, columns) in [
                ("with voice", "*"), ("without voice", "id, meetingID, label, name, nameSource"),
            ] {
                try Kit.measure("\(tag) speakers of 201 meetings, \(name)", 10) {
                    _ = try store.queue.read { db in
                        try MeetingSpeakerRow.fetchAll(
                            db,
                            sql: """
                                SELECT \(columns) FROM meeting_speakers WHERE meetingID IN
                                (SELECT id FROM meetings ORDER BY startedAt DESC LIMIT 201)
                                """
                        ).map { try $0.record() }
                    }
                }
            }
            try Kit.waitBehind("\(tag) meetingRecord behind exportSnapshot", store) {
                _ = try store.exportSnapshot()
            } small: {
                _ = try store.meetingRecord(id: ids[0])
            }
        }
    }
}

nonisolated enum DatabaseBenchKit {
    static func looseFiles(in folder: String) -> Int {
        guard let directory = opendir(folder) else { return -1 }
        defer { closedir(directory) }
        var loose = 0
        while let entry = readdir(directory) {
            var info = stat()
            let found = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                    fstatat(dirfd(directory), $0, &info, AT_SYMLINK_NOFOLLOW)
                }
            }
            if found == 0, info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o7777 != 0o600 {
                loose += 1
            }
        }
        return loose
    }

    final class Statements: Sendable {
        private let seen = Mutex<[(short: String, expanded: String)]>([])

        var all: [(short: String, expanded: String)] { seen.withLock { $0 } }

        func add(_ sql: String, _ expanded: String) {
            let short = sql.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard ["SELECT", "UPDATE", "DELETE"].contains(where: { short.hasPrefix($0) }) else {
                return
            }
            seen.withLock { seen in
                guard !seen.contains(where: { $0.short == short }) else { return }
                seen.append((short, expanded))
            }
        }
    }

    static let vocabulary = [
        "plim", "the", "vorrel", "and", "grask", "it", "twice", "before", "a", "munted", "sollow",
        "reaches", "every", "tarn", "with", "no", "drellick", "left", "over", "so", "we", "can",
        "bring", "that", "forward", "to", "next", "week", "wendle", "agrees",
    ]

    static func text(_ index: Int, words: Int = 24) -> String {
        (0..<words).map { vocabulary[(index &* 7 &+ $0 &* (index % 11 + 1)) % vocabulary.count] }
            .joined(separator: " ")
    }

    static func meetingWords(_ index: Int, at start: Double) -> [MeetingWord] {
        text(index).split(separator: " ").enumerated().map {
            MeetingWord(
                text: String($1), start: start + Double($0) * 0.3,
                end: start + Double($0) * 0.3 + 0.2)
        }
    }

    static func take(at date: Date, index: Int, audioPath: String? = nil) -> TakeRecord {
        let seconds = 3 + index % 25
        let raw = text(index, words: seconds * 5 / 2)
        let final = raw.prefix(1).uppercased() + raw.dropFirst() + "."
        return TakeRecord(
            startedAt: date, durationMs: seconds * 1000, rawText: raw, finalText: final,
            mode: .dictate, appBundleID: "com.example.notes", appName: "Notes",
            windowTitle: "Untitled", audioPath: audioPath,
            receipt: Receipt(
                appName: "Notes", bundleID: "com.example.notes", text: final, insertedAt: date),
            levels: (0..<(seconds * 12)).map { UInt8(($0 * 37 + index) % 200) },
            microphone: "Desk Microphone", microphoneTransport: "usb",
            words: raw.split(separator: " ").enumerated().map { place, word in
                HeardWord(
                    text: String(word), start: Double(place) * 0.4,
                    end: Double(place) * 0.4 + 0.24, confidence: place % 4 == 1 ? 0.412 : 0.987,
                    alternatives: place % 4 == 1
                        ? [HeardWord.Alternative(text: String(word) + "s", score: 0.305)] : [])
            })
    }

    static func seedTakes(_ count: Int, into store: TakeStore, now: Date) throws -> [UUID] {
        let ids = (0..<count).map { _ in UUID() }
        let templates = try (0..<100).map {
            try TakeRow(take(at: now, index: $0, audioPath: "x"), createdAt: now)
        }
        let start = now.timeIntervalSinceReferenceDate
        try store.queue.write { db in
            for index in stride(from: count - 1, through: 0, by: -1) {
                var row = templates[index % templates.count]
                row.id = ids[index].uuidString
                row.startedAt = start - Double(index + 1) * 864
                row.createdAt = row.startedAt + 20
                row.audioPath = TakeStore.audioPath(for: ids[index])
                row.rawText = "rare \(index) " + row.rawText
                row.finalText = "Rare \(index) " + row.finalText
                try row.insert(db)
                if index % 20 == 0 {
                    try db.execute(
                        sql: """
                            INSERT INTO fix_outcomes (takeID, kind, pasted, typed, at)
                            VALUES (?, 'learned', 'plim', 'Plym', ?)
                            """, arguments: [row.id, row.startedAt])
                }
            }
            for index in 0..<300 {
                try db.execute(
                    sql: """
                        INSERT INTO replacements (spoken, written, origin, createdAt)
                        VALUES (?, ?, ?, 0)
                        """,
                    arguments: [
                        "heard \(index)", "Written \(index)", index % 2 == 0 ? "typed" : "learned",
                    ])
                try db.execute(
                    sql: "INSERT INTO vocabulary_words (word, origin) VALUES (?, 'typed')",
                    arguments: ["Word\(index)"])
                try db.execute(
                    sql:
                        "INSERT INTO pending_fixes (heard, written, takeID, at) VALUES (?, ?, ?, ?)",
                    arguments: ["plim \(index)", "Plym", ids[index % count].uuidString, start])
            }
        }
        let files = FileManager.default
        for id in ids {
            let url = store.directory.appending(path: TakeStore.audioPath(for: id))
            _ = files.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        }
        return ids
    }

    static func seedMeetings(
        _ count: Int, lines: Int, into store: TakeStore, now: Date
    ) throws -> [UUID] {
        let ids = (0..<count).map { _ in UUID() }
        let words = try (0..<100).map { try MeetingLineRow.data(meetingWords($0, at: 1000)) }
        let texts = (0..<lines).map { text($0) }
        let voice = (0..<256).map { Float(($0 * 37) % 100) / 100 - 0.5 }
        try store.queue.write { db in
            let insert = try db.makeStatement(sql: insertLine)
            for index in stride(from: count - 1, through: 0, by: -1) {
                let id = ids[index]
                let started = now.addingTimeInterval(-Double(index) * 28_800 - 3600)
                let meeting = MeetingRecord(
                    id: id, startedAt: started,
                    endedAt: index == 0 ? nil : started.addingTimeInterval(3000),
                    title: "Plan \(index)", appBundleID: "com.example.call", appName: "Call",
                    state: index == 0 ? .recording : .ready, locale: "en-US")
                try MeetingRow(meeting).insert(db)
                let speakers = (1...5).map {
                    MeetingSpeakerRecord(
                        label: $0, name: $0 < 4 ? "Wendle \($0)" : nil,
                        nameSource: $0 < 4 ? .meet : nil, voice: voice, speech: 300)
                }
                for speaker in speakers {
                    try MeetingSpeakerRow(speaker, meetingID: id).insert(db)
                }
                let key = id.uuidString
                let voices = speakers.map(\.id.uuidString)
                for line in 0..<lines {
                    let you = line % 3 == 0
                    try insert.execute(arguments: [
                        key, you ? "you" : "call",
                        you ? nil : voices[line % 5], Double(line) * 5,
                        Double(line) * 5 + 4.5, texts[line], texts[line], words[line % 100],
                    ])
                }
            }
        }
        return ids
    }

    static let insertLine = """
        INSERT INTO meeting_lines
            (meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """

    static func addLines(_ count: Int, to id: UUID, in store: TakeStore, from first: Int) throws {
        try store.queue.write { db in
            for line in first..<(first + count) {
                try db.execute(
                    sql: insertLine,
                    arguments: [
                        id.uuidString, line % 3 == 0 ? "you" : "call", nil, Double(line) * 5,
                        Double(line) * 5 + 4.5, text(line), text(line),
                        try MeetingLineRow.data(meetingWords(line, at: Double(line) * 5)),
                    ])
            }
        }
    }

    static func waitBehind(
        _ name: String, _ store: TakeStore, _ big: @escaping @Sendable () throws -> Void,
        small: () throws -> Void
    ) throws {
        var waits: [Double] = []
        for _ in 0..<3 {
            let begun = DispatchSemaphore(value: 0)
            let ended = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                begun.signal()
                try? big()
                ended.signal()
            }
            begun.wait()
            usleep(2000)
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            try small()
            waits.append(Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6)
            ended.wait()
        }
        report(name, waits, 0)
    }

    static func measure(_ name: String, _ runs: Int, _ body: () throws -> Void) rethrows {
        var times: [Double] = []
        let work = instructions()
        for _ in 0..<runs {
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            try body()
            times.append(Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6)
        }
        report(name, times, Double(instructions() - work) / Double(runs) / 1e6)
    }

    private static func report(_ name: String, _ times: [Double], _ work: Double) {
        let sorted = times.sorted()
        print(
            "BENCH \(name): "
                + String(
                    format: "median %.2f ms, worst %.2f ms, %.1f M instructions, n=%d",
                    sorted[sorted.count / 2], sorted[sorted.count - 1], work, sorted.count))
    }

    private static func usage() -> rusage_info_v4 {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return info
    }

    static func instructions() -> UInt64 { usage().ri_instructions }

    static func footprint() -> Int { Int(usage().ri_phys_footprint) }

    static func megabytes(of folder: URL) -> Int {
        let path = folder.appending(path: TakeStore.databaseName).path(percentEncoded: false)
        let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int
        return (size ?? 0) / 1_000_000
    }

    static func withFolder(_ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }
}
