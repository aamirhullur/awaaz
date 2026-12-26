import AwaazCore
import AwaazTestSupport
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
nonisolated struct StoreWriteBenchmark {
    typealias Kit = StoreWriteKit

    static let size =
        Int(ProcessInfo.processInfo.environment["AWAAZ_BENCH_TAKES"] ?? "") ?? 1_000

    @Test func facts() throws {
        DiskMeter.install()
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-store-facts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try StoreWriteFacts.defaults(in: folder)
        for setting in Kit.Setting.all where !setting.reader {
            StoreWriteFacts.report("deletion, \(setting.name)") {
                try StoreWriteFacts.deletion(setting, in: folder)
            }
            StoreWriteFacts.report("cut off, \(setting.name)") {
                try StoreWriteFacts.cutOff(setting, in: folder)
            }
            StoreWriteFacts.report("two connections, \(setting.name)") {
                try StoreWriteFacts.together(setting, in: folder)
            }
        }
    }

    @Test func writes() async throws {
        DiskMeter.install()
        let volume = try await StoreVolume()
        do { try await measure(on: volume) } catch {
            Kit.say("FAILED \(error)")
            await volume.remove()
            throw error
        }
        await volume.remove()
    }

    private func measure(on volume: StoreVolume) async throws {
        let size = Self.size
        let mount = volume.mount
        var pages: [Int: Kit.Seeded] = [:]
        for page in size == 40_000 ? [4096, 8192, 16384] : [4096] {
            let seed = mount.appending(path: "seed\(page)")
            let pragmas = page == 4096 ? [] : ["PRAGMA cipher_page_size = \(page)"]
            let start = DiskMeter.now()
            pages[page] = try Kit.seed(size, in: seed, pragmas: pragmas)
            Kit.say(
                "\(size) | file | \(Kit.megabytes(seed)) MB, page \(page), seeded in \(Int(Kit.since(start))) ms"
            )
        }
        let settings = Kit.Setting.all.filter {
            pages[$0.page] != nil && (size == 40_000 || !$0.onlyMiddle)
        }

        for setting in settings where !setting.reader {
            try kinds(setting, pages[setting.page]!, mount)
        }
        for setting in settings where !setting.reader {
            try hour(setting, pages[setting.page]!, mount)
        }

        for setting in settings where !setting.reader {
            try Kit.copy(pages[setting.page]!.folder, to: mount.appending(path: setting.place))
        }
        let loads: [(String, String?)] = [("idle disk", nil), ("busy disk", Kit.diskLoad)]
        for (load, script) in loads {
            try await Kit.whileBusy(mount, script) {
                var found: [String: Kit.Probe] = [:]
                for round in 0..<3 {
                    for step in settings.indices {
                        let setting = settings[(step + round) % settings.count]
                        let seeded = pages[setting.page]!
                        let folder = mount.appending(path: setting.place)
                        let store = try Kit.open(folder, setting, seeded)
                        let probe = try Kit.probe(store, setting, folder, seeded, seconds: 3)
                        try store.close()
                        found[setting.name, default: Kit.Probe()].add(probe)
                    }
                }
                for setting in settings {
                    found[setting.name]!.show("\(size) | \(load), warm | \(setting.name)")
                }
            }
        }

        var cold: [String: Cold] = [:]
        for round in 0..<4 {
            for step in settings.indices {
                let setting = settings[(step + round) % settings.count]
                let seeded = pages[setting.page]!
                let folder = mount.appending(path: setting.place)
                try await volume.goCold()
                var all = cold[setting.name] ?? Cold()
                var start = DiskMeter.now()
                let store = try Kit.open(folder, setting, seeded)
                all.open.append(Kit.since(start))
                start = DiskMeter.now()
                _ = try store.takes(limit: 200)
                all.page.append(Kit.since(start))
                start = DiskMeter.now()
                try store.save(Kit.take(at: .now, index: round), audioData: Kit.audio)
                all.save.append(Kit.since(start))
                all.probe.add(try Kit.probe(store, setting, folder, seeded, seconds: 2))
                try store.close()
                cold[setting.name] = all
            }
        }
        for setting in settings {
            let name = "\(size) | idle disk, cold | \(setting.name)"
            let all = cold[setting.name]!
            Kit.show("\(name) | open", all.open)
            Kit.show("\(name) | first page of takes", all.page)
            Kit.show("\(name) | first save", all.save)
            all.probe.show(name)
        }
    }

    nonisolated struct Cold {
        var open: [Double] = []
        var page: [Double] = []
        var save: [Double] = []
        var probe = Kit.Probe()
    }

    private func kinds(_ setting: Kit.Setting, _ seeded: Kit.Seeded, _ mount: URL) throws {
        let folder = mount.appending(path: "kinds")
        try Kit.copy(seeded.folder, to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        var opens: [Double] = []
        for _ in 0..<5 {
            let start = DiskMeter.now()
            let opened = try Kit.open(folder, setting, seeded)
            opens.append(Kit.since(start))
            try opened.close()
        }
        let store = try Kit.open(folder, setting, seeded)
        let name = "\(Self.size) | kinds | \(setting.name)"
        Kit.show("\(name) | open, warm", opens)
        func each(_ kind: String, _ count: Int, _ body: (Int) throws -> Void) throws {
            try Kit.settle(folder, setting, seeded)
            _ = DiskMeter.take()
            let before = Kit.usage()
            var times: [Double] = []
            for index in 0..<count {
                let start = DiskMeter.now()
                try body(index)
                times.append(Kit.since(start))
            }
            let after = Kit.usage()
            let tally = DiskMeter.take()
            Kit.show("\(name) | \(kind)", times)
            Kit.cost("\(name) | \(kind)", tally, count, after.written - before.written)
            if setting.isWAL {
                try Kit.settle(folder, setting, seeded)
                Kit.cost("\(name) | \(kind), its checkpoint", DiskMeter.take(), count, 0)
            }
        }
        let ids = seeded.takes
        let receipt = try #require(Kit.take(at: .now, index: 3).receipt)
        try each("take saved, 60 KB audio", 60) {
            try store.save(Kit.take(at: .now, index: $0), audioData: Kit.audio)
        }
        try each("take saved, no audio", 60) {
            try store.save(Kit.take(at: .now, index: $0), audioData: nil)
        }
        try each("receipt updated", 60) { try store.update(id: ids[$0], receipt: receipt) }
        try each("rule firing counted", 60) { _ in try store.recordFirings(spoken: ["heard 1"]) }
        try each("fixes expired, none due", 30) { _ in
            _ = try store.expirePendingFixes(before: .distantPast)
        }
        try each("prune, none due", 10) { _ in
            _ = try store.deleteTakes(startedBefore: .distantPast)
        }
        try each("dictionary word added", 60) { try store.addWord("Fresh\($0)") }
        try each("replacement set", 60) {
            try store.setReplacement(Replacement(spoken: "fresh \($0)", written: "Fresh \($0)"))
        }
        var call = try Kit.Call(seeded, stored: store)
        try each("call line", 60) { _ in try call.append(to: store) }
        call.labelAll()
        try call.keep(in: store)
        try each("line, then its label, as the app writes them", 60) { _ in
            try call.append(to: store)
            call.labelAll()
            try call.keep(in: store)
        }
        try each("CANDIDATE line and its label, one transaction", 60) { _ in
            try call.appendAndKeep(in: store)
        }
        try each("speaker labels, one line moves", 60) { _ in
            call.move()
            try call.keep(in: store)
        }
        try each("speaker labels, a voice renamed", 20) { _ in
            call.rename()
            try call.keep(in: store)
        }
        try each("speaking mark added", 30) {
            try store.addSpeakingMarks(
                [SpeakingMark(name: "Wendle 1", start: Double($0), end: Double($0) + 1)],
                to: seeded.meetings[0])
        }
        try each("take deleted", 60) { try store.delete(id: ids[100 + $0]) }
        try each("meeting of 600 lines deleted", 3) {
            try store.deleteMeeting(id: seeded.meetings[1 + $0])
        }
        let cutoff = seeded.now.addingTimeInterval(-Double(ids.count - 500) * Kit.spacing)
        try each("prune of 500 takes", 1) { _ in _ = try store.deleteTakes(startedBefore: cutoff) }
        try each("Delete All", 1) { _ in
            try store.deleteAllTakes()
            try store.clearPendingFixes()
            _ = try store.deleteAllMeetings()
        }
        Kit.say("\(name) | file after Delete All | \(Kit.megabytes(folder)) MB")
        try store.close()
    }

    private func hour(_ setting: Kit.Setting, _ seeded: Kit.Seeded, _ mount: URL) throws {
        let folder = mount.appending(path: "hour")
        for merged in [false, true] {
            try Kit.copy(seeded.folder, to: folder)
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = try Kit.open(folder, setting, seeded)
            var call = try Kit.Call(seeded, stored: store)
            _ = DiskMeter.take()
            let before = Kit.usage()
            var times: [Double] = []
            for _ in 0..<1_000 {
                let start = DiskMeter.now()
                if merged {
                    try call.appendAndKeep(in: store)
                } else {
                    try call.append(to: store)
                    call.labelAll()
                    try call.keep(in: store)
                }
                times.append(Kit.since(start))
            }
            let after = Kit.usage()
            let how = merged ? "CANDIDATE one transaction a line" : "as the app writes"
            let name = "\(Self.size) | call of 1,000 lines, \(how) | \(setting.name)"
            Kit.show(name, times)
            Kit.cost(name, DiskMeter.take(), 1_000, after.written - before.written)
            let cpu = Double(after.cpu - before.cpu) / 1e6 / 1_000
            Kit.say("\(name) | processor \(String(format: "%.2f", cpu)) ms a line")
            try store.close()
        }
    }
}

nonisolated enum StoreWriteKit {
    static let spacing: TimeInterval = 900
    static let audio = Data(repeating: 7, count: 60_000)

    nonisolated struct Setting: Sendable {
        let name: String
        var pragmas: [String]
        var reader = false
        var page = 4096
        var onlyMiddle = false
        var isWAL: Bool { pragmas.contains("PRAGMA journal_mode = WAL") }
        var place: String {
            "work " + (reader ? String(name.dropLast(", reader".count)) : name)
        }

        private static func journal(_ mode: String, _ sync: String) -> [String] {
            ["PRAGMA journal_mode = \(mode)", "PRAGMA synchronous = \(sync)"]
        }

        static let all: [Setting] = [
            Setting(name: "today", pragmas: journal("DELETE", "FULL")),
            Setting(name: "truncate", pragmas: journal("TRUNCATE", "FULL")),
            Setting(name: "persist", pragmas: journal("PERSIST", "FULL")),
            Setting(name: "WAL full", pragmas: journal("WAL", "FULL")),
            Setting(name: "WAL normal", pragmas: journal("WAL", "NORMAL")),
            Setting(name: "WAL full, reader", pragmas: journal("WAL", "FULL"), reader: true),
            Setting(name: "WAL normal, reader", pragmas: journal("WAL", "NORMAL"), reader: true),
            Setting(
                name: "today, 16 MB cache",
                pragmas: journal("DELETE", "FULL") + ["PRAGMA cache_size = -16384"]),
            Setting(
                name: "today, fullfsync",
                pragmas: journal("DELETE", "FULL") + ["PRAGMA fullfsync = ON"], onlyMiddle: true),
            Setting(
                name: "WAL full, fullfsync",
                pragmas: journal("WAL", "FULL") + [
                    "PRAGMA fullfsync = ON", "PRAGMA checkpoint_fullfsync = ON",
                ], onlyMiddle: true),
            Setting(
                name: "today, page 8192",
                pragmas: ["PRAGMA cipher_page_size = 8192"] + journal("DELETE", "FULL"),
                page: 8192, onlyMiddle: true),
            Setting(
                name: "today, page 16384",
                pragmas: ["PRAGMA cipher_page_size = 16384"] + journal("DELETE", "FULL"),
                page: 16384, onlyMiddle: true),
        ]
    }

    nonisolated struct Seeded: Sendable {
        let folder: URL
        let key: DataKey
        let now: Date
        let takes: [UUID]
        let meetings: [UUID]
    }

    static func say(_ line: String) {
        FileHandle.standardOutput.write(Data("BENCH \(line)\n".utf8))
    }

    static func since(_ start: UInt64) -> Double { Double(DiskMeter.now() - start) / 1e6 }

    static func show(_ name: String, _ times: [Double]) {
        guard !times.isEmpty else { return }
        let sorted = times.sorted()
        let numbers = String(
            format: "median %.2f | p99 %.2f | worst %.2f ms | n %d", sorted[sorted.count / 2],
            sorted[sorted.count * 99 / 100], sorted[sorted.count - 1], sorted.count)
        say("\(name) | \(numbers)")
    }

    static func cost(_ name: String, _ tally: DiskMeter.Tally, _ count: Int, _ physical: Int) {
        func number(_ value: Int) -> String {
            String(format: "%.1f", Double(value) / Double(count))
        }
        func kilobytes(_ value: Int) -> String {
            String(format: "%.1f", Double(value) / Double(count) / 1000)
        }
        func time(_ value: UInt64) -> String {
            String(format: "%.2f", Double(value) / Double(count) / 1e6)
        }
        let database = tally[.database]
        let journal = tally[.journal]
        let wal = tally[.wal]
        let parts = [
            "journals \(number(tally.newJournals))", "db writes \(number(database.writes))",
            "db KB \(kilobytes(database.bytes))", "journal writes \(number(journal.writes))",
            "journal KB \(kilobytes(journal.bytes))", "wal writes \(number(wal.writes))",
            "wal KB \(kilobytes(wal.bytes))", "syncs \(number(tally.syncs))",
            "folder syncs \(number(tally.newJournals))", "reads \(number(tally.reads))",
            "sync ms \(time(tally.syncTime))", "write ms \(time(tally.writeTime))",
            "open and remove ms \(time(tally.fileTime))", "read ms \(time(tally.readTime))",
            "disk KB \(kilobytes(physical))",
        ]
        say("\(name) | COST each: \(parts.joined(separator: ", "))")
    }

    static func usage() -> (written: Int, cpu: UInt64) {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = info.ri_user_time + info.ri_system_time
        return (
            Int(info.ri_diskio_byteswritten), ticks * UInt64(base.numer) / UInt64(base.denom)
        )
    }

    static func file(_ folder: URL, _ suffix: String = "") -> String {
        folder.appending(path: TakeStore.databaseName).path(percentEncoded: false) + suffix
    }

    static func megabytes(_ folder: URL) -> Int { length(file(folder)) / 1_000_000 }

    static func length(_ path: String) -> Int {
        var info = stat()
        return stat(path, &info) == 0 ? Int(info.st_size) : -1
    }

    static func copy(_ from: URL, to folder: URL) throws {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard copyfile(file(from), file(folder), nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    static func open(_ folder: URL, _ setting: Setting, _ seeded: Seeded) throws -> TakeStore {
        StoreTrial.pragmas.withLock { $0 = setting.pragmas }
        return try TakeStore(
            directory: folder, custody: InMemoryKeyCustody(key: seeded.key), sweepsAudio: false)
    }

    static func settle(_ folder: URL, _ setting: Setting, _ seeded: Seeded) throws {
        guard setting.isWAL else { return }
        try outside(folder, seeded.key) { db in _ = try db.checkpoint(.truncate) }
    }

    static func outside(
        _ folder: URL, _ key: DataKey, _ body: (Database) throws -> Void
    ) throws {
        let database = try DatabaseQueue(
            path: file(folder), configuration: TakeStore.configuration(key: key))
        defer { try? database.close() }
        try database.writeWithoutTransaction(body)
    }

    static let diskLoad =
        "while [ -e \"$1/busy\" ]; do dd if=/dev/zero of=\"$1/load\" bs=1m count=256 2>/dev/null; sync; dd if=\"$1/load\" of=/dev/null bs=1m 2>/dev/null; done"

    static func whileBusy(
        _ folder: URL, _ load: String?, _ body: () async throws -> Void
    ) async throws {
        guard let load else { return try await body() }
        let busy = folder.appending(path: "busy")
        try Data().write(to: busy)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", load, "sh", folder.path(percentEncoded: false)]
        try process.run()
        defer { try? FileManager.default.removeItem(at: busy) }
        try await Task.sleep(for: .seconds(2))
        try await body()
        try FileManager.default.removeItem(at: busy)
        try await Task.sleep(for: .seconds(5))
    }

    nonisolated struct Probe: Sendable {
        var reads: [Double] = []
        var pages: [Double] = []
        var lines: [Double] = []
        var labels: [Double] = []
        var saves: [Double] = []

        mutating func add(_ other: Probe) {
            reads += other.reads
            pages += other.pages
            lines += other.lines
            labels += other.labels
            saves += other.saves
        }

        func show(_ name: String) {
            StoreWriteKit.show("\(name) | read of one take, while writing", reads)
            StoreWriteKit.show("\(name) | page of 200 takes, while writing", pages)
            let slow = [16.0, 50, 100].map { limit in
                "over \(Int(limit)) ms \(reads.count { $0 > limit })"
            }
            StoreWriteKit.say(
                "\(name) | reads of one take | \(slow.joined(separator: ", ")) of \(reads.count)")
            StoreWriteKit.show("\(name) | call line", lines)
            StoreWriteKit.show("\(name) | speaker labels", labels)
            StoreWriteKit.show("\(name) | take saved", saves)
        }
    }

    static func probe(
        _ store: TakeStore, _ setting: Setting, _ folder: URL, _ seeded: Seeded, seconds: Double
    ) throws -> Probe {
        let started = try Call(seeded, stored: store)
        let reads = setting.reader ? try open(folder, setting, seeded) : store
        let ends = DiskMeter.now() + UInt64(seconds * 1e9)
        let written = Mutex(Probe())
        let failure = Mutex<String?>(nil)
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            defer { done.signal() }
            var call = started
            var probe = Probe()
            do {
                while DiskMeter.now() < ends {
                    var start = DiskMeter.now()
                    try call.append(to: store)
                    probe.lines.append(since(start))
                    usleep(20_000)
                    call.labelAll()
                    start = DiskMeter.now()
                    try call.keep(in: store)
                    probe.labels.append(since(start))
                    usleep(20_000)
                    start = DiskMeter.now()
                    try store.save(take(at: .now, index: probe.saves.count), audioData: audio)
                    probe.saves.append(since(start))
                    usleep(20_000)
                }
            } catch {
                let said = "\(error)"
                failure.withLock { $0 = said }
            }
            let result = probe
            written.withLock { $0 = result }
        }
        var probe = Probe()
        var turn = 0
        while DiskMeter.now() < ends {
            turn += 1
            let start = DiskMeter.now()
            if turn % 20 == 0 {
                _ = try reads.takes(limit: 200)
                probe.pages.append(since(start))
            } else {
                _ = try reads.take(id: seeded.takes[(turn &* 7919) % seeded.takes.count])
                probe.reads.append(since(start))
            }
            usleep(1_000)
        }
        done.wait()
        if setting.reader { try reads.close() }
        if let failed = failure.withLock({ $0 }) { say("PROBE FAILED \(setting.name): \(failed)") }
        probe.add(written.withLock { $0 })
        return probe
    }

    nonisolated struct Call: Sendable {
        let meeting: UUID
        var speakers: [MeetingSpeakerRecord]
        var lines: [Int64: UUID] = [:]
        var fresh: [Int64] = []
        var reading = 1
        var at: Double

        init(_ seeded: Seeded, stored store: TakeStore) throws {
            meeting = seeded.meetings[0]
            let now = try #require(try store.meeting(id: meeting))
            speakers = now.speakers
            for line in now.lines { lines[line.id] = line.speakerID }
            at = (now.lines.last?.end ?? 0) + 1
            reading = Int(DiskMeter.now() / 1000)
        }

        private var text: String { StoreWriteKit.text(Int(at)) }
        private var words: [MeetingWord] { StoreWriteKit.meetingWords(Int(at), at: at) }

        mutating func append(to store: TakeStore) throws {
            fresh.append(
                try store.appendLine(
                    to: meeting, track: .call, start: at, end: at + 4, heard: text, text: text,
                    words: words))
            at += 5
        }

        mutating func labelAll() {
            for id in fresh { lines[id] = speakers[Int(id) % speakers.count].id }
            fresh = []
        }

        mutating func move() {
            guard let (id, speaker) = lines.first else { return }
            lines[id] = speakers.first { $0.id != speaker }?.id
        }

        mutating func rename() { speakers[0].name = "Wendle \(reading)" }

        mutating func keep(in store: TakeStore) throws {
            reading += 1
            try store.keepLiveSpeakers(
                of: meeting, reading: reading, speakers: speakers, lines: lines)
        }

        mutating func appendAndKeep(in store: TakeStore) throws {
            let data = try MeetingLineRow.data(words)
            let said = text
            let start = at
            let id = meeting
            let voices = speakers
            let known = lines
            lines = try store.queue.write { db in
                _ = try MeetingRow.exists(db, key: id.uuidString)
                try db.execute(
                    sql: StoreWriteKit.insertLine,
                    arguments: [
                        id.uuidString, "call", nil, start, start + 4, said, said, data,
                    ])
                let line = db.lastInsertedRowID
                var next = known
                next[line] = voices[Int(line) % voices.count].id
                try TakeStore.writeSpeakers(of: id, speakers: voices, lines: next, db)
                return next
            }
            at += 5
        }
    }
}

nonisolated enum StoreWriteFacts {
    typealias Kit = StoreWriteKit

    static func report(_ name: String, _ body: () throws -> String) {
        do { Kit.say("FACT \(name) | \(try body())") } catch {
            Kit.say("FACT \(name) | FAILED \(error)")
        }
    }

    static func defaults(in folder: URL) throws {
        let key = DataKey.random()
        let home = folder.appending(path: "defaults")
        let store = try open(home, key, [])
        try store.save(Kit.take(at: .now, index: 1), audioData: nil)
        for name in [
            "journal_mode", "synchronous", "page_size", "cipher_page_size", "cache_size",
            "secure_delete", "fullfsync", "checkpoint_fullfsync", "auto_vacuum", "mmap_size",
            "wal_autocheckpoint", "journal_size_limit", "locking_mode", "temp_store",
            "busy_timeout", "cipher_version",
        ] {
            let value = try store.queue.read { db in
                try Row.fetchOne(db, sql: "PRAGMA \(name)").map { "\($0)" } ?? "none"
            }
            Kit.say("FACT today's \(name) | \(value)")
        }
        try store.close()
    }

    static func open(_ home: URL, _ key: DataKey, _ pragmas: [String]) throws -> TakeStore {
        StoreTrial.pragmas.withLock { $0 = pragmas }
        return try TakeStore(
            directory: home, custody: InMemoryKeyCustody(key: key), sweepsAudio: false)
    }

    static func plain(_ setting: Kit.Setting) -> [String] {
        setting.page == 4096 ? [] : [setting.pragmas[0]]
    }

    static func folder(_ name: String, in folder: URL) throws -> URL {
        let made = folder.appending(path: "\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return made
    }

    static func files(_ home: URL) -> String {
        ["", "-journal", "-wal", "-shm"].compactMap { suffix in
            var info = stat()
            guard stat(Kit.file(home, suffix), &info) == 0 else { return nil }
            let mode = String(info.st_mode & 0o777, radix: 8)
            return "\(suffix.isEmpty ? "database" : suffix) \(info.st_size) bytes mode \(mode)"
        }.joined(separator: ", ")
    }

    static func look(
        for id: UUID, database: Data, wal: Data?, _ setting: Kit.Setting, _ key: DataKey,
        in parent: URL
    ) -> String {
        do {
            let home = try folder("look", in: parent)
            try database.write(to: URL(filePath: Kit.file(home)))
            try wal?.write(to: URL(filePath: Kit.file(home, "-wal")))
            let store = try open(home, key, plain(setting))
            defer { try? store.close() }
            return try store.take(id: id) == nil ? "gone" : "STILL READABLE"
        } catch { return "not readable: \(error)" }
    }

    static func deletion(_ setting: Kit.Setting, in parent: URL) throws -> String {
        let key = DataKey.random()
        let home = try folder("deletion", in: parent)
        let store = try open(home, key, setting.pragmas)
        func bytes(_ suffix: String = "") throws -> Data {
            try Data(contentsOf: URL(filePath: Kit.file(home, suffix)))
        }
        func checkpoint(_ mode: Database.CheckpointMode) throws {
            guard setting.isWAL else { return }
            try Kit.outside(home, key) { db in _ = try db.checkpoint(mode) }
        }
        for index in 0..<50 { try store.save(Kit.take(at: .now, index: index), audioData: nil) }
        try checkpoint(.truncate)
        let earlier = try bytes()
        let secret = Kit.take(at: .now, index: 7)
        try store.save(secret, audioData: nil)
        let framesOfSave = setting.isWAL ? try bytes("-wal").count : 0
        try checkpoint(.passive)
        try store.delete(id: secret.id)
        var lines = ["after the delete: \(files(home))"]
        lines.append(
            "the database file alone: "
                + look(
                    for: secret.id, database: try bytes(), wal: nil, setting, key, in: parent))
        if setting.isWAL {
            try checkpoint(.passive)
            lines.append("after a passive checkpoint: \(files(home))")
            lines.append(
                "the database file alone: "
                    + look(
                        for: secret.id, database: try bytes(), wal: nil, setting, key, in: parent))
            lines.append(
                "the save's old -wal frames over the older database: "
                    + look(
                        for: secret.id, database: earlier,
                        wal: Data(try bytes("-wal").prefix(framesOfSave)), setting, key, in: parent)
            )
            try checkpoint(.truncate)
            lines.append("after a truncating checkpoint: \(files(home))")
        }
        try store.close()
        lines.append("after close: \(files(home))")
        return lines.joined(separator: "; ")
    }

    static func cutOff(_ setting: Kit.Setting, in parent: URL) throws -> String {
        let key = DataKey.random()
        let home = try folder("cut", in: parent)
        let store = try open(home, key, setting.pragmas)
        var ids: [UUID] = []
        for index in 0..<40 {
            let take = Kit.take(at: .now, index: index)
            try store.save(take, audioData: nil)
            ids.append(take.id)
        }
        let live = files(home)
        let copied = try folder("copied", in: parent)
        for suffix in ["", "-journal", "-wal"] where Kit.length(Kit.file(home, suffix)) >= 0 {
            try FileManager.default.copyItem(
                atPath: Kit.file(home, suffix), toPath: Kit.file(copied, suffix))
        }
        let alone = try folder("alone", in: parent)
        try FileManager.default.copyItem(atPath: Kit.file(home), toPath: Kit.file(alone))
        func count(_ place: URL) -> String {
            do {
                let today = try open(place, key, plain(setting))
                defer { try? today.close() }
                let found = try ids.filter { try today.take(id: $0) != nil }.count
                let mode = try today.queue.read { db in
                    try String.fetchOne(db, sql: "PRAGMA journal_mode") ?? ""
                }
                try today.save(Kit.take(at: .now, index: 1), audioData: nil)
                return "\(found) of \(ids.count) takes, journal_mode \(mode), a save works"
            } catch { return "failed: \(error)" }
        }
        let whole = count(copied)
        let single = count(alone)
        try store.close()
        return
            "live files: \(live); copied as they stand and opened by today's build: \(whole); the database file alone, as a clone takes it: \(single)"
    }

    static func together(_ setting: Kit.Setting, in parent: URL) throws -> String {
        let key = DataKey.random()
        let home = try folder("together", in: parent)
        let store = try open(home, key, setting.pragmas)
        for index in 0..<500 { try store.save(Kit.take(at: .now, index: index), audioData: nil) }
        let other = try open(home, key, setting.pragmas)
        let stop = Mutex(false)
        let ended = DispatchSemaphore(value: 0)
        let refused = Mutex(0)
        let made = Mutex(0)
        Thread.detachNewThread {
            while !stop.withLock({ $0 }) {
                let worked = (try? other.takes(limit: 500)) != nil
                made.withLock { $0 += 1 }
                if !worked { refused.withLock { $0 += 1 } }
                usleep(5_000)
            }
            ended.signal()
        }
        var failed = 0
        var said = ""
        for index in 0..<300 {
            do {
                try store.save(Kit.take(at: .now, index: index), audioData: nil)
            } catch {
                failed += 1
                said = String("\(error)".prefix(60))
            }
        }
        stop.withLock { $0 = true }
        ended.wait()
        let reads = made.withLock { $0 }
        let lost = refused.withLock { $0 }
        try other.close()
        try store.close()
        return
            "saves refused \(failed) of 300 \(said), reads on the other connection refused \(lost) of \(reads)"
    }
}
