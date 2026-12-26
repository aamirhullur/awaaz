import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import AwaazWriting
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazStore

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
nonisolated struct StartupStoreBenchmark {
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
        try Self.seed(takes, in: directory, custody: custody)
        try await Self.usable("warm", takes, directory, custody, rounds: 5)
        try await Self.usable(
            "cold", takes, directory, custody, rounds: 3, prepare: { try await volume.goCold() })
        if takes == 40_000 {
            try await Self.usable(
                "every mode wrong", takes, directory, custody, rounds: 2,
                prepare: { try Self.loosen(directory) }, kept: { try Self.expectLocked(directory) })
            try await Self.usable(
                "5,000 leftovers", takes, directory, custody, rounds: 2,
                prepare: { try Self.leave(5_000, in: directory) },
                kept: { try Self.expect(takes, in: directory) })
        }
        guard takes > 5_000 else { return }
        try await Self.takesAtLaunch(takes, directory, custody, on: volume)
        try await Self.trace("warm", takes, directory, custody, rounds: 20)
        let onDisk = volume.folder.appending(path: "store")
        let diskCustody = InMemoryKeyCustody(key: DataKey.random())
        try Self.seed(takes, in: onDisk, custody: diskCustody)
        try await Self.trace("warm on the runner's disk", takes, onDisk, diskCustody, rounds: 20)
        try await Self.trace(
            "cold", takes, directory, custody, rounds: takes == 40_000 ? 5 : 3,
            prepare: { try await volume.goCold() })
        #expect(try Self.count(directory) == takes)
    }

    private static func takesAtLaunch(
        _ takes: Int, _ directory: URL, _ custody: InMemoryKeyCustody, on volume: BenchVolume
    ) async throws {
        for (name, before) in [("before", true), ("after", false)] {
            for _ in 1...3 {
                try await volume.goCold()
                try await takeAtLaunch(name, takes, directory, custody, before: before)
            }
        }
    }

    static func say(_ line: String) {
        FileHandle.standardOutput.write(Data("BENCH \(line)\n".utf8))
    }

    static let diskLoad =
        "while [ -e \"$1/busy\" ]; do dd if=/dev/zero of=\"$1/load\" bs=1m count=256 2>/dev/null; sync; dd if=\"$1/load\" of=/dev/null bs=1m 2>/dev/null; done"

    static func processorLoad(_ count: Int) -> String {
        "for n in $(seq \(count)); do (while [ -e \"$1/busy\" ]; do i=0; while [ $i -lt 20000 ]; do i=$((i+1)); done; done) & done; wait"
    }

    static func whileBusy(
        _ folder: URL, _ load: String, _ body: () async throws -> Void
    ) async throws {
        let busy = folder.appending(path: "busy")
        try Data().write(to: busy)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", load, "sh", folder.path(percentEncoded: false)]
        try process.run()
        defer { try? FileManager.default.removeItem(at: busy) }
        try await Task.sleep(for: .seconds(2))
        try await body()
        #expect(process.isRunning)
    }

    enum Kind: String, CaseIterable {
        case idle = "no housekeeping"
        case plain = "walk never pauses"
        case pausing = "walk pauses"
        case bulk = "bulk walk"
        case bulkPausing = "bulk walk pauses"
    }

    static func trace(
        _ name: String, _ size: Int, _ directory: URL, _ custody: InMemoryKeyCustody, rounds: Int,
        prepare: () async throws -> Void = {}
    ) async throws {
        var results: [Kind: [Traced]] = [:]
        var length = Duration.seconds(1)
        for round in 0..<rounds {
            let kinds = Kind.allCases
            for step in kinds.indices {
                let kind = kinds[(step + round) % kinds.count]
                try await prepare()
                StoreTrace.trial =
                    switch kind {
                    case .plain: .plain
                    case .bulk: .bulk
                    case .bulkPausing: .bulkPausing
                    default: .pausing
                    }
                let store = try TakeStore(directory: directory, custody: custody)
                let wait = length
                StoreTrace.start()
                let start = clock.now
                let probe = try await probe(store, saves: true) {
                    if kind == .idle {
                        try? await Task.sleep(for: wait)
                    } else {
                        _ = await store.startHousekeeping().value
                    }
                }
                let log = StoreTrace.stop()
                if kind == .pausing { length = .milliseconds(Int(probe.took)) }
                results[kind, default: []].append(
                    Traced(
                        start: start, walked: log.walked, took: probe.took,
                        spans: log.spans, saves: log.saves))
                try store.close()
            }
        }
        for kind in Kind.allCases {
            results[kind].map { report("\(name), \(kind.rawValue)", size, $0) }
        }
    }

    struct Traced {
        let start: ContinuousClock.Instant
        let walked: ContinuousClock.Instant?
        let took: Double
        let spans: [StoreTrace.Span]
        let saves: [StoreTrace.Save]
    }

    static func report(_ name: String, _ size: Int, _ rounds: [Traced]) {
        show("\(name): took", size, rounds.map(\.took))
        var waits: [Double] = []
        var totals: [Double] = []
        var blamed = ["save": 0, "housekeeping": 0, "read's own disk": 0]
        for round in rounds {
            let holds = round.spans.filter { !isRead($0) }
            for read in round.spans where isRead(read) {
                waits.append(milliseconds(read.got - read.asked))
                let total = milliseconds(read.ended - read.asked)
                totals.append(total)
                guard total > 16 else { continue }
                guard milliseconds(read.got - read.asked) > total / 2 else {
                    blamed["read's own disk", default: 0] += 1
                    continue
                }
                let longest = holds.max { overlap($0, read) < overlap($1, read) }
                let isSave = longest?.qos == QOS_CLASS_USER_INITIATED.rawValue
                blamed[isSave ? "save" : "housekeeping", default: 0] += 1
            }
        }
        show("\(name): main read", size, totals)
        show("\(name): main read waits for the lock", size, waits)
        say("\(size) | \(name): reads over 16 ms, by cause | \(blamed)")
        let kept = rounds.flatMap(\.spans).filter {
            !$0.isMain && $0.qos == QOS_CLASS_UTILITY.rawValue
        }
        show(
            "\(name): housekeeping holds the lock", size,
            kept.map { milliseconds($0.ended - $0.got) })
        let saves = rounds.flatMap(\.saves).sorted { $0.ended - $0.asked > $1.ended - $1.asked }
        show("\(name): save", size, saves.map { milliseconds($0.ended - $0.asked) })
        show("\(name): save waits to begin", size, saves.map { milliseconds($0.began - $0.asked) })
        show("\(name): save inserts", size, saves.map { milliseconds($0.inserted - $0.began) })
        show("\(name): save writes audio", size, saves.map { milliseconds($0.wrote - $0.inserted) })
        show("\(name): save commits", size, saves.map { milliseconds($0.ended - $0.wrote) })
        let slowRounds = rounds.count { round in
            round.saves.contains { milliseconds($0.ended - $0.asked) > 50 }
        }
        let slow = saves.count { milliseconds($0.ended - $0.asked) > 50 }
        say(
            "\(size) | \(name): saves over 50 ms | \(slow) of \(saves.count), in \(slowRounds) of \(rounds.count) rounds"
        )
        let firsts = rounds.compactMap { $0.saves.min { $0.asked < $1.asked } }
        show("\(name): first save", size, firsts.map { milliseconds($0.ended - $0.asked) })
        for save in saves.prefix(8) {
            let round = rounds.first { $0.saves.contains { $0.asked == save.asked } }
            let at = round.map { milliseconds(save.asked - $0.start) } ?? -1
            let phase = round.flatMap(\.walked).map { save.asked < $0 ? "walk" : "sweep" } ?? "none"
            let parts = [
                save.began - save.asked, save.inserted - save.began, save.wrote - save.inserted,
                save.ended - save.wrote,
            ].map { String(format: "%.1f", milliseconds($0)) }
            say(
                "\(size) | \(name): slowest save, begin/insert/audio/commit | \(parts) at \(Int(at)) ms, \(phase)"
            )
        }
    }

    static func isRead(_ span: StoreTrace.Span) -> Bool {
        span.isMain
    }

    static func overlap(_ hold: StoreTrace.Span, _ read: StoreTrace.Span) -> Duration {
        max(.zero, min(hold.ended, read.got) - max(hold.got, read.asked))
    }

    static func usable(
        _ name: String, _ size: Int, _ directory: URL, _ custody: InMemoryKeyCustody, rounds: Int,
        prepare: () async throws -> Void = {}, kept: () throws -> Void = {}
    ) async throws {
        var before: [Double] = []
        var after: [Double] = []
        var alone: [Double] = []
        StoreTrace.trial = .bulk
        for _ in 0..<rounds {
            try await prepare()
            var start = clock.now
            let whole = try TakeStore(directory: directory, custody: custody)
            oldLock(directory)
            _ = try oldSweep(whole)
            before.append(milliseconds(clock.now - start))
            try whole.close()
            try kept()
            try await prepare()
            start = clock.now
            let opened = try TakeStore(directory: directory, custody: custody)
            after.append(milliseconds(clock.now - start))
            start = clock.now
            _ = await opened.startHousekeeping().value
            alone.append(milliseconds(clock.now - start))
            try opened.close()
            try kept()
        }
        show("\(name): usable, before", size, before)
        show("\(name): usable, after", size, after)
        show("\(name): housekeeping, nothing else running", size, alone)
    }

    nonisolated struct Probe {
        var reads: [Double]
        var saves: [Double]
        var took: Double
    }

    nonisolated final class Done: Sendable {
        let value = Mutex(false)
        var isSet: Bool { value.withLock { $0 } }
    }

    @MainActor static func probe(
        _ store: TakeStore, saves: Bool = true, during work: @escaping @Sendable () async -> Void
    ) async throws -> Probe {
        let start = clock.now
        let done = Done()
        let working = Task.detached {
            await work()
            done.value.withLock { $0 = true }
            return milliseconds(clock.now - start)
        }
        let saving = Task.detached {
            var times: [Double] = []
            var ids: [UUID] = []
            while saves, !done.isSet {
                let record = TakeRecord(
                    startedAt: .now, durationMs: 900, rawText: "probe", finalText: "Probe.",
                    mode: .dictate, appBundleID: nil, appName: nil)
                let time = try await Blocking.run(on: .global(qos: .userInitiated)) {
                    try timed { try store.save(record, audioData: Data(count: 20_000)) }
                }
                times.append(time)
                ids.append(record.id)
                try await Task.sleep(for: .milliseconds(20))
            }
            return (times, ids)
        }
        var reads: [Double] = []
        repeat {
            reads.append(try timed { _ = try store.take(id: UUID()) })
            try await Task.sleep(for: .milliseconds(1))
        } while !done.isSet
        let (saves, ids) = try await saving.value
        let took = await working.value
        StoreTrace.pause()
        for id in ids {
            #expect(try store.audio(for: id).count == 20_000)
            try store.delete(id: id)
        }
        return Probe(reads: reads, saves: saves, took: took)
    }

    @MainActor static func takeAtLaunch(
        _ name: String, _ size: Int, _ directory: URL, _ custody: InMemoryKeyCustody, before: Bool
    ) async throws {
        let recognizer = FakeRecognizer(takes: ["said right after launch"])
        let pastes = PasteLog()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.capture = FakeCapture()
        parts.recognizer = recognizer
        parts.otherAudio = FakeOtherAudio(playing: nil)
        parts.focus = FakeFocus()
        parts.accessibility = FakeAccessibility()
        parts.pasteboard = QuietPasteboard()
        parts.paster = {
            Paster(events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
        }
        parts.rawShortcutHeld = { false }
        parts.cutter = nil
        let coordinator = TakeCoordinator(
            preview: PreviewModel(), history: HistoryModel(), vocabulary: VocabularyModel(),
            settings: Settings(
                mutesOtherAudio: false, locale: Locale(identifier: "en_US"), saveAudio: false,
                learnFromFixes: false, usesScreenWords: false),
            parts: parts)
        let launch = clock.now
        let began = Date.now
        let opening = Task {
            let store = try await Blocking.run(on: .global(qos: .userInitiated)) {
                let store = try TakeStore(directory: directory, custody: custody)
                if before {
                    oldLock(directory)
                    _ = try oldSweep(store)
                }
                return store
            }
            let opened = milliseconds(clock.now - launch)
            coordinator.store = store
            return (store, opened, before ? nil : store.startHousekeeping())
        }
        coordinator.hotkeyEvent(.down)
        await recognizer.waitUntilFed(10)
        try await Task.sleep(until: launch + .seconds(1), clock: .continuous)
        coordinator.hotkeyEvent(.up)
        _ = await eventually { !coordinator.hasTakeInFlight }
        let ended = milliseconds(clock.now - launch)
        let (store, opened, housekeeping) = try await opening.value
        let saved = try store.takes(since: began)
        say(
            "\(size) | take at a cold launch, \(name) | store open at \(Int(opened)) ms, take ended at \(Int(ended)) ms, pasted \(pastes.texts.count), saved \(saved.count)"
        )
        for take in saved { try store.delete(id: take.id) }
        _ = await housekeeping?.value
        try store.close()
    }

    @discardableResult static func oldLock(_ directory: URL) -> Int {
        var changed = 0
        if oldLock(directory.path(percentEncoded: false)) { changed += 1 }
        let items = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil, options: [],
            errorHandler: { _, _ in true })
        while let url = items?.nextObject() as? URL {
            if oldLock(url.path(percentEncoded: false)) { changed += 1 }
        }
        return changed
    }

    private static func oldLock(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let type = info.st_mode & S_IFMT
        guard type == S_IFDIR || type == S_IFREG else { return false }
        let wanted = type == S_IFDIR ? FolderLock.directoryMode : FolderLock.fileMode
        guard info.st_mode & 0o7777 != wanted else { return false }
        return chmod(path, wanted) == 0
    }

    static func oldSweep(_ store: TakeStore) throws -> Int {
        var removed = 0
        try store.queue.inTransaction(.immediate) { db in
            let claimed = Set(
                try String.fetchAll(
                    db, sql: "SELECT audioPath FROM takes WHERE audioPath IS NOT NULL"))
            for file in try files(store.directory)
            where !claimed.contains("\(TakeStore.takesDirectoryName)/\(file.lastPathComponent)") {
                if unlink(file.path(percentEncoded: false)) == 0 { removed += 1 }
            }
            return .commit
        }
        return removed
    }

    static func files(_ directory: URL) throws -> [URL] {
        let folder = directory.appending(path: TakeStore.takesDirectoryName)
        return try FileManager.default.contentsOfDirectory(
            atPath: folder.path(percentEncoded: false)
        ).filter { $0.hasSuffix(".m4a.enc") }.map { folder.appending(path: $0) }
    }

    static func expect(_ count: Int, in directory: URL) throws {
        let found = try files(directory).count
        #expect(found == count)
    }

    static func count(_ directory: URL) throws -> Int { try files(directory).count }

    static func loosen(_ directory: URL) throws {
        for file in try files(directory) {
            #expect(chmod(file.path(percentEncoded: false), 0o644) == 0)
        }
    }

    static func expectLocked(_ directory: URL) throws {
        let loose = try files(directory).count { file in
            var info = stat()
            return lstat(file.path(percentEncoded: false), &info) != 0
                || info.st_mode & 0o7777 != 0o600
        }
        #expect(loose == 0)
    }

    static func leave(_ count: Int, in directory: URL) throws {
        let sealed = Data(repeating: 9, count: 1024)
        for _ in 0..<count {
            try TakeStore.writeOwnerOnly(
                sealed, to: directory.appending(path: TakeStore.audioPath(for: UUID())))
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

    static func timed(_ body: () throws -> Void) rethrows -> Double {
        milliseconds(try clock.measure(body))
    }

    static func milliseconds(_ time: Duration) -> Double {
        Double(time.components.seconds) * 1000 + Double(time.components.attoseconds) / 1e15
    }

    static func show(_ name: String, _ size: Int, _ times: [Double]) {
        guard !times.isEmpty else { return }
        let sorted = times.sorted()
        func text(_ value: Double) -> String { String(format: "%.2f", value) }
        say(
            "\(size) | \(name) | median \(text(sorted[sorted.count / 2])) ms | p99 \(text(sorted[sorted.count * 99 / 100])) ms | worst \(text(sorted[sorted.count - 1])) ms | n \(sorted.count)"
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
        for attempt in 1...10 {
            do {
                try await Self.run(
                    "/usr/bin/hdiutil", ["detach", "-force", mount.path(percentEncoded: false)])
                break
            } catch {
                if !isMounted { break }
                guard attempt < 10 else { throw error }
                try await Task.sleep(for: .seconds(1))
            }
        }
        try await Self.run("/usr/bin/sudo", ["-n", "/usr/sbin/purge"])
        try await attach()
    }

    private var isMounted: Bool {
        var inner = stat()
        var outer = stat()
        return stat(mount.path(percentEncoded: false), &inner) == 0
            && stat(folder.path(percentEncoded: false), &outer) == 0 && inner.st_dev != outer.st_dev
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
