import AwaazCore
import AwaazTestSupport
import Darwin
import Foundation
import GRDB
import Testing

@testable import Awaaz
@testable import AwaazStore

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct StartupStoreBenchmark {
    static let clock = ContinuousClock()
    static let spacing: TimeInterval = 15 * 60

    @Test(arguments: [5_000, 40_000, 80_000]) func opening(takes: Int) async throws {
        let volume = try await BenchVolume()
        do { try await measure(takes, on: volume) } catch {
            await volume.remove()
            throw error
        }
        await volume.remove()
    }

    private func measure(_ takes: Int, on volume: BenchVolume) async throws {
        let directory = volume.mount.appending(path: "store")
        let key = DataKey.random()
        let custody = InMemoryKeyCustody(key: key)
        let seeded = Self.clock.now
        try Self.seed(takes, in: directory, custody: custody)
        let database = directory.appending(path: TakeStore.databaseName)
        let bytes = try database.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        print(
            "BENCH seed \(takes) takes: database \(bytes >> 20) MB, took \(Self.clock.now - seeded)"
        )

        try Self.report("open, whole TakeStore.init", takes, rounds: 5) {
            try TakeStore(directory: directory, custody: custody).close()
        }
        try Self.report("open, database and migrations only", takes, rounds: 5) {
            try Self.databaseOnly(directory, key: key)
        }
        try Self.report("candidate, whole open with walk and sweep by id", takes, rounds: 5) {
            let found = try Self.candidateOpen(directory, key: key)
            #expect(found == 0)
        }
        try Self.report("step, FolderLock.apply", takes, rounds: 5) {
            #expect(FolderLock.apply(to: directory) == 0)
        }
        let store = try TakeStore(directory: directory, custody: custody)
        try Self.report("step, sweepUnclaimedAudio", takes, rounds: 5) {
            let found = try store.sweepUnclaimedAudio().removed
            #expect(found == 0)
        }
        try Self.report("part, sealedAudioFiles listing", takes, rounds: 5) {
            let found = try store.sealedAudioFiles().count
            #expect(found == takes)
        }
        try Self.report("part, SELECT audioPath (table scan)", takes, rounds: 5) {
            let found = try Self.claimedPaths(store).count
            #expect(found == takes)
        }
        try Self.report("part, SELECT id (its own index)", takes, rounds: 5) {
            let found = try Self.claimedIDs(store).count
            #expect(found == takes)
        }
        try Self.report("candidate, one fts walk that checks modes and lists", takes, rounds: 5) {
            #expect(Self.walk(directory).names.count == takes)
        }
        try Self.report("candidate, walk and sweep by id", takes, rounds: 5) {
            let found = try Self.housekeeping(directory, store: store)
            #expect(found == 0)
        }
        try store.close()

        for round in 1...3 where takes >= 40_000 {
            try await volume.goCold()
            try Self.report("cold \(round), whole TakeStore.init", takes, rounds: 1) {
                try TakeStore(directory: directory, custody: custody).close()
            }
            try await volume.goCold()
            try Self.report("cold \(round), database and migrations only", takes, rounds: 1) {
                try Self.databaseOnly(directory, key: key)
            }
            try await volume.goCold()
            try Self.report("cold \(round), candidate walk and sweep by id", takes, rounds: 1) {
                let found = try Self.candidateOpen(directory, key: key)
                #expect(found == 0)
            }
        }

        let opened = try TakeStore(directory: directory, custody: custody, sweepsAudio: false)
        try Self.report("main actor, HistoryModel store set", takes, rounds: 5) {
            let model = HistoryModel()
            model.store = opened
            #expect(model.rows.count == HistoryModel.limit)
        }
        try Self.report("main actor, VocabularyModel store set", takes, rounds: 5) {
            let model = VocabularyModel()
            model.store = opened
            #expect(model.wordCount == 300)
        }
        let defaults = TestDefaults()
        try Self.report("main actor, AppState with the store set", takes, rounds: 5) {
            _ = AppState(offscreen: opened, defaults: defaults, storeDirectory: directory)
        }
        try opened.close()
    }

    @Test(arguments: [(50, 300), (100, 600), (200, 600), (200, 1200)])
    func meetingList(meetings: Int, lines: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-startup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let custody = InMemoryKeyCustody()
        do {
            let store = try TakeStore(directory: directory, custody: custody)
            try Self.seed(meetings: meetings, lines: lines, in: store)
            try store.close()
        }
        let size = meetings * lines
        var expected: [String] = []
        var found: [String] = []
        try Self.reportTimes(
            "meetings list, first read of a fresh open", size, rounds: 7,
            timing: {
                let store = try TakeStore(directory: directory, custody: custody)
                return try Self.timed {
                    expected = try store.meetings(limit: MeetingsModel.limit + 1).map {
                        "\($0.meeting.id) \($0.lineCount) \($0.firstLine ?? "") \($0.lastLine ?? "") \($0.you?.uuidString ?? "")"
                    }
                }
            })
        try Self.reportTimes(
            "candidate list, first read of a fresh open", size, rounds: 7,
            timing: {
                let store = try TakeStore(directory: directory, custody: custody)
                return try Self.timed { found = try Self.candidateList(store) }
            })
        #expect(expected == found && expected.count == meetings)
        let store = try TakeStore(directory: directory, custody: custody)
        try Self.report("meetings list, same connection again", size, rounds: 7) {
            _ = try store.meetings(limit: MeetingsModel.limit + 1)
        }
        try Self.report("part, MAX(endSeconds) of every meeting", size, rounds: 7) {
            _ = try store.queue.read { db in
                try Row.fetchAll(
                    db,
                    sql: """
                        SELECT (SELECT MAX(endSeconds) FROM meeting_lines
                            WHERE meetingID = meetings.id) FROM meetings
                        """)
            }
        }
        try Self.report("part, COUNT(*) of every meeting", size, rounds: 7) {
            _ = try store.queue.read { db in
                try Row.fetchAll(
                    db,
                    sql: """
                        SELECT (SELECT COUNT(*) FROM meeting_lines
                            WHERE meetingID = meetings.id) FROM meetings
                        """)
            }
        }
        try Self.report("main actor, MeetingsModel store set", size, rounds: 7) {
            let model = MeetingsModel()
            model.store = store
            #expect(model.rows.count == meetings)
        }
    }

    static func candidateList(_ store: TakeStore) throws -> [String] {
        try store.queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT meetings.*,
                        (SELECT COUNT(*) FROM meeting_lines WHERE meetingID = meetings.id)
                            AS lineCount,
                        CASE WHEN endedAt IS NULL THEN
                            (SELECT MAX(endSeconds) FROM meeting_lines
                                WHERE meetingID = meetings.id) END AS lastEnd,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds, id LIMIT 1) AS firstLine,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds DESC, id DESC LIMIT 1) AS lastLine,
                        (SELECT speakerID FROM meeting_lines WHERE meetingID = meetings.id
                            AND track = 'you' AND speakerID IS NOT NULL
                            ORDER BY startSeconds, id LIMIT 1) AS you
                    FROM meetings ORDER BY startedAt DESC, id DESC LIMIT ?
                    """, arguments: [MeetingsModel.limit + 1])
            return rows.map { row in
                let id: String = row["id"]
                let count: Int = row["lineCount"]
                let first: String? = row["firstLine"]
                let last: String? = row["lastLine"]
                let you: String? = row["you"]
                return "\(id) \(count) \(first ?? "") \(last ?? "") \(you ?? "")"
            }
        }
    }

    static func databaseOnly(_ directory: URL, key: DataKey) throws {
        let queue = try DatabaseQueue(
            path: directory.appending(path: TakeStore.databaseName).path(percentEncoded: false),
            configuration: TakeStore.configuration(key: key))
        try Migrations.migrator.migrate(queue)
        try queue.close()
    }

    static func candidateOpen(_ directory: URL, key: DataKey) throws -> Int {
        let queue = try DatabaseQueue(
            path: directory.appending(path: TakeStore.databaseName).path(percentEncoded: false),
            configuration: TakeStore.configuration(key: key))
        try Migrations.migrator.migrate(queue)
        let found = walk(directory)
        let claimed = try queue.read { db in
            Set(try String.fetchAll(db, sql: "SELECT id FROM takes"))
        }
        try queue.close()
        return unclaimed(found.names, claimed)
    }

    static func claimedPaths(_ store: TakeStore) throws -> Set<String> {
        try store.queue.read { db in
            Set(
                try String.fetchAll(
                    db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
        }
    }

    static func claimedIDs(_ store: TakeStore) throws -> Set<String> {
        try store.queue.read { db in
            Set(try String.fetchAll(db, sql: "SELECT id FROM takes"))
        }
    }

    static func walk(_ directory: URL) -> (loose: Int, names: [String]) {
        var loose = 0
        var names: [String] = []
        let root = strdup(directory.path(percentEncoded: false))
        defer { free(root) }
        var roots: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return (0, []) }
        defer { fts_close(tree) }
        while let entry = fts_read(tree) {
            let info = Int32(entry.pointee.fts_info)
            guard info == FTS_D || info == FTS_F, let stat = entry.pointee.fts_statp else {
                continue
            }
            let wanted = info == FTS_D ? FolderLock.directoryMode : FolderLock.fileMode
            if stat.pointee.st_mode & 0o7777 != wanted { loose += 1 }
            guard info == FTS_F, entry.pointee.fts_level == 2 else { continue }
            let name = String(cString: entry.pointee.fts_accpath)
            if name.hasSuffix(".m4a.enc") { names.append(name) }
        }
        return (loose, names)
    }

    static func housekeeping(_ directory: URL, store: TakeStore) throws -> Int {
        let found = walk(directory)
        #expect(found.loose == 0)
        return unclaimed(found.names, try claimedIDs(store))
    }

    static func unclaimed(_ names: [String], _ claimed: Set<String>) -> Int {
        names.count { path in
            let file = path.utf8.lastIndex(of: UInt8(ascii: "/")).map {
                path[path.index(after: $0)...]
            }
            return !claimed.contains(String((file ?? path[...]).dropLast(".m4a.enc".count)))
        }
    }

    static let sentence =
        "Look at the list again. I think the rows are redrawn on every scroll and that is why it "
        + "feels slow, so measure it first and then change one thing at a time until it moves."

    static func seed(_ count: Int, in directory: URL, custody: InMemoryKeyCustody) throws {
        let store = try TakeStore(directory: directory, custody: custody)
        let now = Date.now
        let audio = Data(repeating: 7, count: 1024)
        let texts = [
            "Yes, that works.", "Could we move the meeting to Thursday morning instead?", sentence,
            sentence + " " + sentence,
        ]
        for chunk in stride(from: 0, to: count, by: 5_000) {
            try store.queue.write { db in
                for index in chunk..<min(count, chunk + 5_000) {
                    let text = texts[index % texts.count]
                    let start = now.addingTimeInterval(-Double(index) * spacing)
                    let parts = text.split(separator: " ")
                    let id = UUID()
                    let path = TakeStore.audioPath(for: id)
                    let take = TakeRecord(
                        id: id, startedAt: start, durationMs: parts.count * 400,
                        rawText: text.lowercased(), finalText: text, mode: .dictate,
                        appBundleID: "com.example.notes", appName: "Notes",
                        windowTitle: "Weekly plan", audioPath: path,
                        receipt: Receipt(
                            appName: "Notes", bundleID: "com.example.notes", text: text,
                            insertedAt: start),
                        levels: [UInt8](repeating: 90, count: parts.count * 5),
                        liveText: text.lowercased(), microphone: "Built-in Microphone",
                        microphoneTransport: "builtIn",
                        words: parts.enumerated().map { at, part in
                            HeardWord(
                                text: String(part), start: Double(at) * 0.4,
                                end: Double(at) * 0.4 + 0.32, confidence: 0.97,
                                alternatives: at % 6 == 0
                                    ? [HeardWord.Alternative(text: "other", score: 0.02)] : [])
                        })
                    try TakeRow(take, createdAt: start).insert(db)
                    try TakeStore.writeOwnerOnly(audio, to: directory.appending(path: path))
                }
            }
        }
        for index in 0..<300 {
            try store.setReplacement(
                Replacement(spoken: "spoken form \(index)", written: "Written \(index)"))
        }
        try store.close()
    }

    static func seed(meetings: Int, lines: Int, in store: TakeStore) throws {
        let text = String(sentence.prefix(80))
        let words = text.split(separator: " ").enumerated().map { at, part in
            MeetingWord(text: String(part), start: Double(at) * 0.4, end: Double(at) * 0.4 + 0.32)
        }
        let now = Date.now
        for index in 0..<meetings {
            let start = now.addingTimeInterval(-Double(index + 1) * 86_400)
            let speakers = (1...4).map { MeetingSpeakerRecord(label: $0) }
            let records = (0..<lines).map { line in
                MeetingLineRecord(
                    id: Int64(index * lines + line + 1), track: line % 3 == 0 ? .you : .call,
                    speakerID: speakers[line % 3 == 0 ? 0 : 1 + line % 3].id,
                    start: Double(line) * 3, end: Double(line) * 3 + 2.5, heard: text.lowercased(),
                    text: text, words: words)
            }
            try store.restore(
                StoredMeeting(
                    meeting: MeetingRecord(
                        startedAt: start, endedAt: start.addingTimeInterval(Double(lines) * 3),
                        state: .ready, locale: "en-US"),
                    speakers: speakers, lines: records, names: [], marks: []))
        }
    }

    static func timed(_ body: () throws -> Void) rethrows -> Duration {
        try clock.measure(body)
    }

    static func report(
        _ name: String, _ size: Int, rounds: Int, _ body: () throws -> Void
    ) rethrows {
        try reportTimes(name, size, rounds: rounds, timing: { try timed(body) })
    }

    static func reportTimes(
        _ name: String, _ size: Int, rounds: Int, timing body: () throws -> Duration
    ) rethrows {
        var times: [Double] = []
        for _ in 0..<rounds {
            let time = try body().components
            times.append(Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15)
        }
        times.sort()
        print(
            "BENCH \(size) | \(name) | median \(String(format: "%.2f", times[times.count / 2])) ms | worst \(String(format: "%.2f", times[times.count - 1])) ms"
        )
    }
}

@MainActor private final class BenchVolume {
    let folder: URL
    let mount: URL
    private var image: URL { folder.appending(path: "bench.sparseimage") }

    init() async throws {
        folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-startup-\(UUID().uuidString)")
        mount = folder.appending(path: "volume")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try await Self.run(
            "/usr/bin/hdiutil",
            [
                "create", "-size", "6g", "-type", "SPARSE", "-fs", "APFS", "-volname",
                "startupbench", image.path(percentEncoded: false),
            ])
        try await attach()
    }

    func goCold() async throws {
        try await Self.run(
            "/usr/bin/hdiutil", ["detach", "-force", mount.path(percentEncoded: false)])
        try await Self.run("/usr/bin/sudo", ["-n", "/usr/sbin/purge"])
        try await attach()
    }

    func remove() async {
        try? await Self.run(
            "/usr/bin/hdiutil", ["detach", "-force", mount.path(percentEncoded: false)])
        try? FileManager.default.removeItem(at: folder)
    }

    private func attach() async throws {
        try await Self.run(
            "/usr/bin/hdiutil",
            [
                "attach", "-nobrowse", "-mountpoint", mount.path(percentEncoded: false),
                image.path(percentEncoded: false),
            ])
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        let done = try await ChildProcess.run(URL(filePath: tool), arguments)
        guard done.succeeded else { throw ChildProcess.Failed(done) }
    }
}
