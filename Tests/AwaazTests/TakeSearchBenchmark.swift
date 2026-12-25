import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct TakeSearchBenchmark {
    typealias Kit = DatabaseBenchKit

    nonisolated static func now() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6
    }

    nonisolated static func wholeScan(
        _ store: TakeStore, _ query: String, limit: Int, before: Date
    ) throws -> [TakeRecord] {
        let like = TakeStore.likePattern(query)
        return try store.queue.read { db in
            try TakeRow.listed.filter(
                sql: """
                    startedAt < ? AND (finalText LIKE ? ESCAPE '\\' OR rawText LIKE ? ESCAPE '\\'
                    OR appName LIKE ? ESCAPE '\\')
                    """, arguments: [before.timeIntervalSinceReferenceDate, like, like, like]
            )
            .order(sql: "startedAt DESC, createdAt DESC").limit(limit).fetchAll(db)
            .map { try $0.record() }
        }
    }

    @Test(arguments: [1_000, 20_000, 40_000, 100_000]) func search(count: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(
            directory: folder, custody: InMemoryKeyCustody(), sweepsAudio: false)
        let ids = try Kit.seedTakes(count, into: store, now: AppClock.now)
        let tag = "search takes=\(count)"
        let history = HistoryModel()
        history.store = store
        #expect(history.error == nil && history.hasOlder)
        let before = try #require(history.rows.last?.startedAt)

        for typed in ["quzzt", "rare 7", "grask the", "vorrel"] {
            var old: [Double] = []
            var key: [Double] = []
            var answer: [Double] = []
            var stall: [Double] = []
            var sliced: [Double] = []
            for _ in 0..<5 {
                var start = Self.now()
                let rows = try Self.wholeScan(store, typed, limit: 201, before: before)
                    .map(HistoryRow.init)
                old.append(Self.now() - start)

                history.query = ""
                let probe = Probe()
                let watch = Task {
                    while !probe.done {
                        let at = Self.now()
                        await Task.yield()
                        probe.worst = max(probe.worst, Self.now() - at)
                    }
                }
                await Task.yield()
                start = Self.now()
                history.query = typed
                key.append(Self.now() - start)
                await Task.yield()
                probe.worst = 0
                await history.search?.value
                answer.append(Self.now() - start)
                probe.done = true
                await watch.value
                stall.append(probe.worst)
                #expect(history.found == Array(rows.prefix(200)))

                start = Self.now()
                _ = try await store.takes(matching: typed, limit: 201, before: before)
                sliced.append(Self.now() - start)
            }
            Kit.report("\(tag) '\(typed)' BEFORE main thread, one scan and its rows", old, 0)
            Kit.report("\(tag) '\(typed)' AFTER main thread, the key", key, 0)
            Kit.report("\(tag) '\(typed)' AFTER main thread, longest hold until answered", stall, 0)
            Kit.report("\(tag) '\(typed)' AFTER key to answer", answer, 0)
            Kit.report("\(tag) '\(typed)' AFTER store only, sliced", sliced, 0)
        }
        history.query = ""

        for word in ["quzzt", "drellick", "rare 777", "grask the"] {
            let prefixes = (1...word.count).map { String(word.prefix($0)) }
            var old: [Double] = []
            for prefix in prefixes {
                let start = Self.now()
                _ = try Self.wholeScan(
                    store, prefix.trimmingCharacters(in: .whitespaces), limit: 201, before: before
                ).map(HistoryRow.init)
                old.append(Self.now() - start)
            }
            history.reload()
            var held: [Double] = []
            var reads = 0
            for prefix in prefixes {
                let probe = Probe()
                let watch = Task {
                    while !probe.done {
                        let at = Self.now()
                        await Task.yield()
                        probe.worst = max(probe.worst, Self.now() - at)
                    }
                }
                await Task.yield()
                let start = Self.now()
                history.query = prefix
                let key = Self.now() - start
                if history.search != nil { reads += 1 }
                await Task.yield()
                probe.worst = 0
                try await Task.sleep(for: .milliseconds(120))
                probe.done = true
                await watch.value
                held.append(max(key, probe.worst))
            }
            let start = Self.now()
            await history.search?.value
            let left = Self.now() - start
            for (name, times) in [("BEFORE", old), ("AFTER", held)] {
                print(
                    "BENCH \(tag) word '\(word)' \(name) main thread: "
                        + String(
                            format: "total %.1f ms, worst key %.1f ms", times.reduce(0, +),
                            times.max() ?? 0))
            }
            print(
                "BENCH \(tag) word '\(word)' AFTER: \(reads) of \(prefixes.count) keys read the store, last answer \(String(format: "%.1f", left)) ms after the pause"
            )
            history.query = ""
        }

        let taken = ids[0]
        let read = { @Sendable in _ = try store.take(id: taken) }
        let save = { @Sendable in
            try store.save(Kit.take(at: AppClock.now, index: 3), audio: nil)
        }
        let reload = { history.reload() }
        for (name, small) in [("take(id)", read), ("save", save), ("page reload", reload)]
            as [(String, () throws -> Void)]
        {
            var alone: [Double] = []
            for _ in 0..<60 {
                let start = Self.now()
                try small()
                alone.append(Self.now() - start)
                usleep(1500)
            }
            Kit.report("\(tag) main \(name), no search", alone, 0)
            for sliced in [false, true] {
                let stop = Stop()
                let busy = Task { @concurrent in
                    while !stop.asked.withLock({ $0 }) {
                        if sliced {
                            _ = try? await store.takes(
                                matching: "quzzt", limit: 201, before: before)
                        } else {
                            _ = try? await store.onQueue {
                                try Self.wholeScan($0, "quzzt", limit: 201, before: before)
                            }
                        }
                    }
                }
                try await Task.sleep(for: .milliseconds(20))
                var waits: [Double] = []
                for _ in 0..<(sliced ? 60 : 5) {
                    let start = Self.now()
                    try small()
                    waits.append(Self.now() - start)
                    usleep(1500)
                }
                stop.asked.withLock { $0 = true }
                await busy.value
                Kit.report(
                    "\(tag) main \(name) behind \(sliced ? "the sliced search" : "one scan off the main thread")",
                    waits, 0)
            }
        }
        try Self.index(store, tag: tag, folder: folder, ids: ids, before: before)
        try store.close()
    }

    static func size(_ store: TakeStore) throws -> Double {
        try store.queue.read { db in
            Double(try Int.fetchOne(db, sql: "PRAGMA page_count") ?? 0) * 4096 / 1e6
        }
    }

    static func writes(_ store: TakeStore, _ name: String, _ ids: ArraySlice<UUID>) throws {
        var index = 0
        try Kit.measure("\(name) save", 300) {
            index += 1
            try store.save(Kit.take(at: AppClock.now, index: index), audio: nil)
        }
        var left = ids
        try Kit.measure("\(name) edit", 100) {
            index += 1
            try store.update(id: left.removeFirst(), finalText: Kit.text(index, words: 40))
        }
        try Kit.measure("\(name) delete", 100) { try store.delete(id: left.removeFirst()) }
    }

    static func index(
        _ store: TakeStore, tag: String, folder: URL, ids: [UUID], before: Date
    ) throws {
        try writes(store, "\(tag) NO INDEX", ids[300..<500])
        let was = try size(store)
        try Kit.measure("\(tag) INDEX build in one go", 1) {
            try store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE VIRTUAL TABLE bench_find USING fts5(
                            finalText, rawText, appName,
                            content='takes', content_rowid='rowid', tokenize='trigram');
                        INSERT INTO bench_find(bench_find, rank) VALUES ('secure-delete', 1);
                        INSERT INTO bench_find(bench_find) VALUES ('rebuild');
                        CREATE TRIGGER bench_i AFTER INSERT ON takes BEGIN
                            INSERT INTO bench_find(rowid, finalText, rawText, appName)
                            VALUES (new.rowid, new.finalText, new.rawText, new.appName);
                        END;
                        CREATE TRIGGER bench_d AFTER DELETE ON takes BEGIN
                            INSERT INTO bench_find(bench_find, rowid, finalText, rawText, appName)
                            VALUES ('delete', old.rowid, old.finalText, old.rawText, old.appName);
                        END;
                        CREATE TRIGGER bench_u
                        AFTER UPDATE OF finalText, rawText, appName ON takes BEGIN
                            INSERT INTO bench_find(bench_find, rowid, finalText, rawText, appName)
                            VALUES ('delete', old.rowid, old.finalText, old.rawText, old.appName);
                            INSERT INTO bench_find(rowid, finalText, rawText, appName)
                            VALUES (new.rowid, new.finalText, new.rawText, new.appName);
                        END;
                        """)
            }
        }
        let grown = try size(store)
        print("BENCH \(tag) INDEX file \(Int(was)) MB, with the index \(Int(grown)) MB")
        try writes(store, "\(tag) INDEX", ids[500..<700])
        for text in ["quzzt", "rare 7", "grask the", "vorrel"] {
            let like = TakeStore.likePattern(text)
            var found: [String] = []
            try Kit.measure("\(tag) INDEX store search '\(text)', exact order", 5) {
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
                    .map { try $0.record().id.uuidString }
                }
            }
            let scan = try wholeScan(store, text, limit: 201, before: before)
            print(
                "BENCH \(tag) INDEX '\(text)' equals the scan: \(found == scan.map(\.id.uuidString))"
            )
        }
    }

    nonisolated final class Stop: Sendable {
        let asked = Mutex(false)
    }

    final class Probe {
        var done = false
        var worst = 0.0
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

    static func report(_ name: String, _ times: [Double], _ work: Double) {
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
