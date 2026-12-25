import AwaazCore
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import AwaazStore

final class PeakHeap: Sendable {
    private let state = Mutex((most: 0.0, live: 0.0, stop: false))
    private let base: Double
    private let start: Double

    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Double(info.phys_footprint) / 1e6
    }

    static func heap() -> Double {
        var stats = malloc_statistics_t()
        malloc_zone_statistics(nil, &stats)
        return Double(stats.size_in_use) / 1e6
    }

    init() {
        malloc_zone_pressure_relief(nil, 0)
        base = Self.footprint()
        start = Self.heap()
        Thread.detachNewThread { [weak self] in
            while let self, self.sample() { usleep(2000) }
        }
    }

    private func sample() -> Bool {
        let now = Self.footprint()
        let heap = Self.heap()
        return state.withLock {
            $0.most = max($0.most, now)
            $0.live = max($0.live, heap)
            return !$0.stop
        }
    }

    func end() -> String {
        _ = sample()
        return state.withLock {
            $0.stop = true
            return String(
                format: "heap +%.1f MB footprint +%.1f MB", $0.live - start, $0.most - base)
        }
    }
}

struct OldExport {
    let store: TakeStore

    func exportAll(to folder: URL) throws -> URL {
        let (ids, meetings, pending) = try snapshot()
        var records: [TakeRecord] = []
        records.reserveCapacity(ids.count)
        for id in ids {
            guard let record = try store.take(id: id) else { continue }
            records.append(record)
        }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = folder.appending(path: ".awaaz-export-\(UUID().uuidString)")
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        for record in records where record.audioPath != nil {
            try store.audio(for: record.id).write(
                to: staging.appending(path: "\(record.id.uuidString).m4a"), options: .atomic)
        }
        try Exporter.encoder.encode(records).write(
            to: staging.appending(path: "takes.json"), options: .atomic)
        try Exporter.encoder.encode(try store.vocabulary()).write(
            to: staging.appending(path: "dictionary.json"), options: .atomic)
        let fixes = Exporter.Fixes(
            replacements: try store.replacementRecords(), pending: pending,
            outcomes: try outcomes(ids))
        try Exporter.encoder.encode(fixes).write(
            to: staging.appending(path: "fixes.json"), options: .atomic)
        try Exporter.encoder.encode(meetings).write(
            to: staging.appending(path: "meetings.json"), options: .atomic)
        let target = folder.appending(path: "old")
        try files.moveItem(at: staging, to: target)
        return target
    }

    func outcomes(_ ids: [UUID]) throws -> [FixOutcome] {
        guard !ids.isEmpty else { return [] }
        return try store.queue.read { db in
            let marks = Array(repeating: "?", count: ids.count).joined(separator: ", ")
            return try Row.fetchAll(
                db,
                sql: "SELECT * FROM fix_outcomes WHERE takeID IN (\(marks)) ORDER BY at, id",
                arguments: StatementArguments(ids.map(\.uuidString))
            ).compactMap { row in
                guard let takeID = UUID(uuidString: row["takeID"]),
                    let kind = FixOutcome.Kind(rawValue: row["kind"])
                else { return nil }
                return FixOutcome(
                    takeID: takeID, kind: kind, pasted: row["pasted"], typed: row["typed"],
                    spoken: row["spoken"], written: row["written"], range: nil,
                    reverts: row["reverts"], noticed: row["noticed"],
                    at: Date(timeIntervalSinceReferenceDate: row["at"]))
            }
        }
    }

    func snapshot() throws -> ([UUID], [StoredMeeting], [PendingFix]) {
        let read = try store.queue.read { db in
            let ids = try String.fetchAll(
                db, sql: "SELECT id FROM takes ORDER BY startedAt DESC, createdAt DESC")
            let meetings = try MeetingRow.fetchAll(
                db, sql: "SELECT * FROM meetings ORDER BY startedAt DESC, id DESC"
            ).map { try $0.record() }
            let speakers = try MeetingSpeakerRow.fetchAll(
                db, sql: "SELECT * FROM meeting_speakers ORDER BY label")
            let lines = try MeetingLineRow.fetchAll(
                db, sql: "SELECT * FROM meeting_lines ORDER BY startSeconds, id")
            return (ids, meetings, speakers, lines, try TakeStore.pendingFixes(db))
        }
        let speakers = Dictionary(grouping: read.2, by: \.meetingID)
        let lines = Dictionary(grouping: read.3, by: \.meetingID)
        let meetings = try read.1.map { meeting in
            StoredMeeting(
                meeting: meeting,
                speakers: try (speakers[meeting.id.uuidString] ?? []).map { try $0.record() },
                lines: try (lines[meeting.id.uuidString] ?? []).map { try $0.record() },
                names: [], marks: [], bookmarks: [])
        }
        return (read.0.compactMap(UUID.init(uuidString:)), meetings, read.4)
    }
}

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct ExportBenchmark {
    static let clock = ContinuousClock()

    static func say(_ line: String) {
        print("BENCH \(line)")
        fflush(stdout)
    }

    static func ms(_ duration: Duration) -> String {
        String(format: "%.1f ms", duration / .milliseconds(1))
    }

    static func spread(_ all: [Duration]) -> String {
        guard !all.isEmpty else { return "none" }
        let sorted = all.sorted()
        return
            "median \(ms(sorted[sorted.count / 2])) worst \(ms(sorted[sorted.count - 1])) n=\(sorted.count)"
    }

    static func hour(_ number: Int) -> StoredMeeting {
        let speakers = (1...4).map { MeetingSpeakerRecord(label: $0) }
        let said = "we said ten made up words on this single line"
        let lines = (0..<900).map { index in
            let start = Double(index) * 4
            return MeetingLineRecord(
                id: Int64(number * 900 + index + 1), track: .call,
                speakerID: speakers[index % 4].id, start: start, end: start + 3.5, heard: said,
                text: said,
                words: said.split(separator: " ").enumerated().map { place, word in
                    MeetingWord(
                        text: String(word), start: start + Double(place) * 0.35,
                        end: start + Double(place) * 0.35 + 0.3)
                })
        }
        return StoredMeeting(
            meeting: MeetingRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: Double(number) * 86_400),
                title: "Standup", appBundleID: "com.example.call", appName: "Call", state: .ready,
                locale: "en-US"),
            speakers: speakers, lines: lines, names: [], marks: [])
    }

    static func take(_ index: Int) -> TakeRecord {
        let said = "plim the vorrel and grask it twice before a munted sollow reaches every tarn"
        let text = String(repeating: said + " ", count: 1 + index % 4) + "\(index)"
        return TakeRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: Double(index) * 600),
            durationMs: 9000, rawText: text, finalText: text, mode: .dictate,
            appBundleID: "com.example.notes", appName: "Notes", windowTitle: "Untitled",
            receipt: Receipt(
                appName: "Notes", bundleID: "com.example.notes", text: text,
                insertedAt: Date(timeIntervalSinceReferenceDate: Double(index) * 600)),
            levels: [UInt8](repeating: 90, count: 112), microphone: "Desk Microphone",
            microphoneTransport: "usb",
            words: text.split(separator: " ").enumerated().map { place, word in
                HeardWord(
                    text: String(word), start: Double(place) * 0.4,
                    end: Double(place) * 0.4 + 0.24, confidence: 0.987)
            })
    }

    static func seedTakes(_ count: Int, in store: TakeStore) throws {
        for index in stride(from: 0, to: min(count, 5000), by: 10) {
            try store.save(take(index), audioData: Data(repeating: 7, count: 100_000))
        }
        try store.queue.write { db in
            for index in 0..<count where index % 10 != 0 || index >= 5000 {
                let record = take(index)
                try TakeRow(record, createdAt: record.startedAt).insert(db)
                if index % 20 == 1 {
                    try db.execute(
                        sql: """
                            INSERT INTO fix_outcomes (takeID, kind, pasted, typed, at)
                            VALUES (?, 'learned', 'plim', 'Plym', ?)
                            """, arguments: [record.id.uuidString, Double(index)])
                }
            }
        }
    }

    static func withFolder(_ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    static func during(
        _ tag: String, _ store: TakeStore, _ export: @escaping @Sendable () throws -> Void
    ) throws {
        let began = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let ended = Ended()
        Thread.detachNewThread {
            began.signal()
            do { try export() } catch { ended.set("\(error)".prefix(60).description) }
            ended.finish()
            finished.signal()
        }
        began.wait()
        usleep(2000)
        var reads: [Duration] = []
        var saves: [Duration] = []
        var index = 1_000_000
        while !ended.isOver {
            reads.append(try clock.measure { _ = try store.takes(limit: 1) })
            let fresh = take(index)
            let audio = Data(repeating: 9, count: 100_000)
            saves.append(try clock.measure { try store.save(fresh, audioData: audio) })
            index += 1
            usleep(5000)
        }
        finished.wait()
        say(
            "\(tag) while exporting: read \(spread(reads)); save \(spread(saves)); export \(ended.failure ?? "ended well")"
        )
    }

    nonisolated final class Ended: Sendable {
        private let state = Mutex((over: false, failure: String?.none))
        var isOver: Bool { state.withLock { $0.over } }
        var failure: String? { state.withLock { $0.failure } }
        func set(_ failure: String) { state.withLock { $0.failure = failure } }
        func finish() { state.withLock { $0.over = true } }
    }

    static func size(_ url: URL) -> Double {
        let path = url.path(percentEncoded: false)
        let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int
        return Double(size ?? 0) / 1e6
    }

    static func compare(_ tag: String, _ store: TakeStore, in folder: URL, old: Bool) throws {
        let database = size(store.directory.appending(path: TakeStore.databaseName))
        var clones: [Duration] = []
        for _ in 0..<10 { clones.append(try clock.measure { _ = try store.moment() }) }
        say("\(tag) database \(database) MB, moment \(spread(clones))")

        let streamed = folder.appending(path: "new")
        var target = streamed
        let peak = PeakHeap()
        let took = try clock.measure {
            try autoreleasepool { target = try Exporter(store: store).exportAll(to: streamed) }
        }
        say(
            "\(tag) NEW peak \(peak.end()) in \(ms(took)), takes.json \(size(target.appending(path: "takes.json"))) MB, meetings.json \(size(target.appending(path: "meetings.json"))) MB"
        )
        if old {
            let whole = folder.appending(path: "whole")
            let peak = PeakHeap()
            var failure: String?
            let took = clock.measure {
                autoreleasepool {
                    do { _ = try OldExport(store: store).exportAll(to: whole) } catch {
                        failure = "\(error)".prefix(80).description
                    }
                }
            }
            say(
                "\(tag) OLD peak \(peak.end()) in \(ms(took)), \(failure.map { "FAILED \($0)" } ?? "ended well")"
            )
            if failure == nil {
                for name in ["takes.json", "meetings.json", "dictionary.json", "fixes.json"] {
                    let same = FileManager.default.contentsEqual(
                        atPath: target.appending(path: name).path(percentEncoded: false),
                        andPath: whole.appending(path: "old").appending(path: name)
                            .path(percentEncoded: false))
                    #expect(same, "\(tag) \(name)")
                    say("\(tag) \(name) same bytes: \(same)")
                }
            }
            try FileManager.default.removeItem(at: whole)
        }
        try FileManager.default.removeItem(at: streamed)

        try during("\(tag) NEW", store) {
            _ = try Exporter(store: store).exportAll(to: streamed)
        }
        if old {
            try during("\(tag) OLD", store) {
                _ = try OldExport(store: store).exportAll(to: folder.appending(path: "whole"))
            }
        }
    }

    static func closing(_ tag: String, _ store: TakeStore, in folder: URL) throws {
        let ended = Ended()
        let finished = DispatchSemaphore(value: 0)
        let out = folder.appending(path: "closed")
        Thread.detachNewThread {
            do { _ = try Exporter(store: store).exportAll(to: out) } catch {
                ended.set("\(error)")
            }
            finished.signal()
        }
        usleep(300_000)
        let took = try clock.measure { try store.close() }
        finished.wait()
        let left = try FileManager.default.contentsOfDirectory(
            atPath: out.path(percentEncoded: false))
        say(
            "\(tag) close during an export \(ms(took)), export \(ended.failure ?? "ended well"), left \(left.count) items"
        )
    }

    @Test(arguments: [25, 200, 500]) func meetings(hours: Int) throws {
        try Self.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            for number in 0..<hours { try store.restore(Self.hour(number)) }
            try Self.compare("\(hours) h", store, in: folder, old: hours < 500)
            try Self.closing("\(hours) h", store, in: folder)
        }
    }

    @Test(arguments: [5_000, 30_000, 100_000]) func takes(count: Int) throws {
        try Self.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            try Self.seedTakes(count, in: store)
            let some = try store.takes(limit: 200).map(\.id)
            var now: [Duration] = []
            var before: [Duration] = []
            for _ in 0..<50 {
                now.append(try Self.clock.measure { _ = try store.fixOutcomes(takes: some) })
                before.append(
                    try Self.clock.measure { _ = try OldExport(store: store).outcomes(some) })
            }
            Self.say(
                "\(count) takes, fixes of 200 takes: NEW \(Self.spread(now)); OLD \(Self.spread(before))"
            )
            try Self.compare("\(count) takes", store, in: folder, old: true)
            try Self.closing("\(count) takes", store, in: folder)
        }
    }

    static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments)")
    }

    static func withVolume(_ megabytes: Int, in folder: URL, _ body: (URL) throws -> Void) throws {
        let image = folder.appending(path: "\(megabytes).dmg").path(percentEncoded: false)
        let mount = folder.appending(path: "volume-\(megabytes)")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let at = mount.path(percentEncoded: false)
        try run(
            "/usr/bin/hdiutil",
            ["create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", "bench", image])
        try run("/usr/bin/hdiutil", ["attach", image, "-nobrowse", "-mountpoint", at])
        defer { try? run("/usr/bin/hdiutil", ["detach", "-force", at]) }
        try body(mount)
    }

    @Test func aFullDiskAndAVolumeThatCannotClone() throws {
        try Self.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            for number in 0..<20 { try store.restore(Self.hour(number)) }
            let whole = try Exporter(store: store).exportAll(to: folder.appending(path: "whole"))
            let needs = Self.size(whole.appending(path: "meetings.json"))
            try Self.withVolume(8, in: folder) { volume in
                let out = volume.appending(path: "out")
                var failure = "none"
                do { _ = try Exporter(store: store).exportAll(to: out) } catch {
                    failure = "\(error)".prefix(200).description
                }
                let left = try FileManager.default.contentsOfDirectory(
                    atPath: out.path(percentEncoded: false))
                #expect(failure != "none" && left.isEmpty)
                Self.say(
                    "full disk: 8 MB volume, \(needs) MB export, error \(failure), left \(left)")
            }
            try Self.withVolume(200, in: folder) { volume in
                let custody = InMemoryKeyCustody()
                let there = try TakeStore(
                    directory: volume.appending(path: "store"), custody: custody)
                for number in 0..<20 { try there.restore(Self.hour(number)) }
                let code = clonefile(
                    volume.appending(path: "store/awaaz.sqlite").path(percentEncoded: false),
                    volume.appending(path: "clone").path(percentEncoded: false), 0)
                let refused = errno
                let took = try Self.clock.measure { _ = try there.moment() }
                let target = try Exporter(store: there).exportAll(
                    to: folder.appending(path: "from-hfs"))
                let meetings = try Exporter.decoder.decode(
                    [StoredMeeting].self,
                    from: Data(contentsOf: target.appending(path: "meetings.json")))
                #expect(code == -1 && meetings.count == 20)
                Self.say(
                    "no clone: clonefile \(code) errno \(refused) (ENOTSUP \(ENOTSUP)), moment \(Self.ms(took)), \(meetings.count) meetings exported"
                )
                try there.close()
            }
        }
    }

    @Test func zOldAtFiveHundredHours() throws {
        try Self.withFolder { folder in
            let store = try TakeStore(
                directory: folder.appending(path: "store"), custody: InMemoryKeyCustody())
            for number in 0..<500 { try store.restore(Self.hour(number)) }
            try Self.during("500 h OLD", store) {
                _ = try OldExport(store: store).exportAll(to: folder.appending(path: "a"))
            }
            let peak = PeakHeap()
            let took = try Self.clock.measure {
                _ = try OldExport(store: store).exportAll(to: folder.appending(path: "b"))
            }
            Self.say("500 h OLD peak \(peak.end()) in \(Self.ms(took))")
        }
    }
}
