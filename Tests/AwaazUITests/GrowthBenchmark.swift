import AVFAudio
import AppKit
import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
@preconcurrency import CoreML
import Darwin
import Foundation
import GRDB
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazInsert
@testable import AwaazParakeet
@testable import AwaazStore

nonisolated private enum Said {
    static let words = [
        "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell", "marlow",
        "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch", "we",
        "could", "also", "paint", "a", "small", "kettle", "near", "window",
    ]

    static func word(_ index: Int) -> String {
        words[(index * 7 + index / 28) % words.count]
    }
}

nonisolated private final class GrowthEncoder: WindowEncoding {
    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        let encoded = try MLMultiArray(shape: [1, 1, 84], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 84
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

nonisolated private final class GrowthDecoder: WindowDecoding {
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        [0, 3].map {
            let frame = globalFrameOffset + frameRange.lowerBound + $0
            return UnifiedRnntDecoder.Emission(
                token: (frame * 5 + frame / 9) % Said.words.count, frame: frame, prob: 1)
        }
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        let empty = try! MLMultiArray(shape: [1], dataType: .float32)
        return UnifiedRnntDecoder.Snapshot(token: 0, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {}
    func reset() throws {}
}

private actor GrowthWhole: WholeTakeHearing {
    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let seconds = Double(samples.count) / 16_000
        let starts = Array(stride(from: 0.1, to: max(seconds - 0.4, 0.2), by: 0.4))
        let timings = starts.enumerated().map { index, start in
            TokenTiming(
                token: " " + Said.word(index), tokenId: 0, startTime: start, endTime: start + 0.2,
                confidence: 1)
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: timings.map(\.token).joined(), tokenTimings: timings)
    }
}

nonisolated private final class GrowthCapture: AudioCapturing {
    enum Next: Sendable {
        case speech(seconds: Double)
        case quiet
        case failing
        case paced(seconds: Double, speed: Double)
    }

    private struct State {
        var next = Next.speech(seconds: 3)
        var open: AsyncStream<CapturedBuffer>.Continuation?
        var feeding: Task<Void, Never>?
        var delivered = 0
    }

    private let state = Mutex(State())
    private let speech = ToneCapture.tone(seconds: 3)
    private let quiet = ToneCapture.tone(seconds: 3, amplitude: 0)
    private let short: [CapturedBuffer] = (0..<400).compactMap { index in
        let samples = (0..<320).map { frame in
            (index % 40 > 34 ? 0.0005 : 0.2) * sin(Float(index * 320 + frame) * 0.0785)
        }
        return FileFeed.buffer(of: samples[...], at: index * 320)
    }

    func set(_ next: Next) { state.withLock { $0.next = next } }
    var delivered: Double { Double(state.withLock { $0.delivered }) / 50 }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        let next = state.withLock { $0.next }
        if case .failing = next { throw CaptureError.engineFailed("made to fail") }
        let (stream, open) = AsyncStream<CapturedBuffer>.makeStream()
        state.withLock {
            $0.open = open
            $0.delivered = 0
        }
        switch next {
        case .speech(let seconds):
            for buffer in speech.prefix(Int(seconds * 10)) { open.yield(buffer) }
        case .quiet:
            for buffer in quiet { open.yield(buffer) }
        case .failing: break
        case .paced(let seconds, let speed):
            let feeding = Task.detached { [self] in
                let began = ContinuousClock.now
                for index in 0..<Int(seconds * 50) {
                    if index % 25 == 0 {
                        try? await Task.sleep(
                            until: began + .seconds(Double(index) / 50 / speed), clock: .continuous)
                    }
                    guard !Task.isCancelled else { return }
                    open.yield(short[index % short.count])
                    state.withLock { $0.delivered += 1 }
                }
            }
            state.withLock { $0.feeding = feeding }
        }
        return stream
    }

    func stop() async -> CaptureSummary? {
        let open = state.withLock { state in
            defer { state.open = nil }
            state.feeding?.cancel()
            state.feeding = nil
            return state.open
        }
        open?.finish()
        return open == nil ? nil : CaptureSummary(device: ToneCapture.device)
    }
}

nonisolated private final class GrowthField: WatchableField, FieldWatchSystem, @unchecked Sendable {
    private let text = Mutex("")
    private let loop = Mutex<CFRunLoop?>(nil)
    var handler: ((FieldEvent) -> Void)?
    let pid: pid_t = 42

    func attach() -> GrowthField {
        loop.withLock { $0 = CFRunLoopGetCurrent() }
        return self
    }

    var current: String { text.withLock { $0 } }

    func change(_ edit: (inout String) -> Void) {
        text.withLock { edit(&$0) }
        tell()
    }

    func tell() {
        guard let loop = loop.withLock({ $0 }) else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in
            handler?(.valueChanged(self))
        }
        CFRunLoopWakeUp(loop)
    }

    func isSame(as other: any WatchableField) -> Bool { other === self }
    func characterCount() throws(FieldReadError) -> Int { current.utf16.count }
    func string(in range: Range<Int>) throws(FieldReadError) -> String {
        let units = Array(current.utf16)
        guard range.upperBound <= units.count else { throw .failed }
        return String(decoding: units[range], as: UTF16.self)
    }
    func value() throws(FieldReadError) -> String { current }
    func selection() -> Range<Int>? {
        let end = current.utf16.count
        return end..<end
    }
    func isSecure() -> Bool { false }
    func isComposing() -> Bool { false }
    func isFocused() -> Bool { true }
    func classNames() -> [String] { [] }

    func focusedField() -> (any WatchableField)? { self }
    func frontmostPID() -> pid_t? { pid }
    func observe(_ field: any WatchableField) -> Bool { true }
    func unobserve(_ field: any WatchableField) {}
}

nonisolated private final class GrowthInput: InputClock {
    var now: Double { ProcessInfo.processInfo.systemUptime }
    func lastInput() -> Double { now }
    func keyDownCount() -> UInt32 { 0 }
    func watchKeys(_ watched: Bool) {}
}

nonisolated private final class GrowthPasteboard: PasteboardWriting, KeyEventPosting {
    private let state = Mutex(
        (contents: PasteboardContents(items: []), changes: 0, pastes: 0, at: ContinuousClock.now))
    let field: GrowthField

    init(field: GrowthField) { self.field = field }

    var changeCount: Int { state.withLock { $0.changes } }
    var pastes: Int { state.withLock { $0.pastes } }
    var pastedAt: ContinuousClock.Instant { state.withLock { $0.at } }
    func contents() -> PasteboardContents { state.withLock { $0.contents } }

    func write(_ contents: PasteboardContents) throws -> Int {
        state.withLock {
            $0.contents = contents
            $0.changes += 1
            return $0.changes
        }
    }

    func post(_ stroke: KeyStroke) throws {
        guard stroke == .commandV else { return }
        let text = state.withLock { state -> String in
            state.pastes += 1
            state.at = .now
            return state.contents.items.first?[PasteboardContents.stringType].map {
                String(decoding: $0, as: UTF8.self)
            } ?? ""
        }
        field.change { $0 += text }
    }
}

nonisolated private struct GrowthOutside: FocusReading, AccessibilityReading, PasteboardReading,
    OtherAudioMuting, LandingFinding
{
    let field: GrowthField

    func snapshot() -> FocusSnapshot? {
        FocusSnapshot(
            pid: 42, role: "AXTextArea", isEditable: true, isSecure: false,
            caret: field.current.utf16.count)
    }
    func surroundings() -> CaretSurroundings? { nil }
    func classNames() -> [String]? { [] }
    func frontmostApp() -> FrontmostApp? {
        FrontmostApp(bundleID: "com.example.editor", name: "Editor", pid: 42)
    }
    func windowTitle(pid: pid_t) -> String? { "Untitled" }
    func focusedText() -> FocusedText { FocusedText() }
    func windowText(pid: pid_t) -> String {
        "Quarterly garden plan Marlow Zorvane Quiltik review list"
    }
    var changeCount: Int { 1 }
    func string() -> String? { nil }
    func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute? {
        .speakers
    }
    func unmute() {}
    func prepare() {}
    func field(at point: CGPoint, in pid: pid_t) -> LandingField? { nil }
    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? { nil }
    func focusedPrint() -> BoxPrint? { BoxPrint(role: "AXTextArea", label: "Message") }
    func site(in pid: pid_t) -> String? { nil }
    func focus(_ field: LandingField) -> Bool { false }
    func focusChanges(in pid: pid_t) -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func clickFocusedField(at point: CGPoint) -> Bool { false }
}

nonisolated private struct Usage {
    var cpu = 0.0
    var main = 0.0
    var foot = 0.0
    var blocks = 0
    var bytes = 0.0
    var threads = 0
    var files = 0
    var written = 0.0

    static func disk() -> Double {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Double(info.ri_diskio_byteswritten) / 1024
    }

    static func footprint() -> Double {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Double(info.ri_phys_footprint) / 1_048_576
    }

    @MainActor static func now() -> Usage {
        var usage = Usage()
        var times = rusage()
        getrusage(RUSAGE_SELF, &times)
        usage.cpu =
            Double(times.ru_utime.tv_sec + times.ru_stime.tv_sec) * 1000
            + Double(times.ru_utime.tv_usec + times.ru_stime.tv_usec) / 1000
        usage.main = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
        usage.foot = footprint()
        usage.written = disk()
        var heap = malloc_statistics_t()
        malloc_zone_statistics(nil, &heap)
        usage.blocks = Int(heap.blocks_in_use)
        usage.bytes = Double(heap.size_in_use) / 1_048_576
        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        if proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &task, size) == size {
            usage.threads = Int(task.pti_threadnum)
        }
        usage.files = (0..<4096).count { fcntl(Int32($0), F_GETFD) != -1 }
        return usage
    }
}

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct GrowthBenchmark {
    nonisolated private static let clock = ContinuousClock()

    @MainActor
    private final class Rig {
        let capture = GrowthCapture()
        let field: GrowthField
        let pasteboard: GrowthPasteboard
        let key = PostedHotkey(hotkey: .modifierKeys([.rightControl]))
        let preview = PreviewModel()
        let history = HistoryModel()
        let vocabulary = VocabularyModel()
        let store: TakeStore
        let recognizer: UnifiedRecognizer
        let coordinator: TakeCoordinator
        var stored = 0
        var storedAt = ContinuousClock.now
        var virtual = 0.0

        init(folder: URL) async throws {
            let field = GrowthField()
            self.field = field
            pasteboard = GrowthPasteboard(field: field)
            store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
            let heads = ["Zor", "Quil", "Bram", "Tev", "Ost", "Wex", "Fen", "Jub", "Kel", "Nim"]
            let tails = ["vane", "tik", "loma", "rith", "dax", "mere", "polis", "gard", "wyn"]
            for index in 0..<300 {
                try store.addWord(
                    heads[index % 10] + tails[index / 10 % 9] + ["", "ra", "bo", "li"][index / 90])
            }
            vocabulary.store = store
            let models = folder.appending(path: "models")
            try FileManager.default.createDirectory(
                at: models.appending(
                    path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
                withIntermediateDirectories: true)
            let vocab = models.appending(path: "vocab.json")
            let pieces = Dictionary(
                uniqueKeysWithValues: Said.words.enumerated().map { ("\($0)", "\u{2581}\($1)") })
            try JSONEncoder().encode(pieces).write(to: vocab)
            recognizer = UnifiedRecognizer(
                modelsDirectory: models,
                loadLive: { @concurrent _, latency in
                    try LiveUnifiedEngine(
                        config: latency.config, encoder: GrowthEncoder(),
                        decoder: GrowthDecoder(), vocab: vocab)
                }, loadWhole: { @concurrent _ in GrowthWhole() })
            await recognizer.setRollingPass(true)
            await recognizer.warmUp()
            let outside = GrowthOutside(field: field)
            var parts = TakeCoordinator.Parts()
            parts.capture = capture
            parts.recognizer = recognizer
            parts.focus = outside
            parts.accessibility = outside
            parts.pasteboard = outside
            parts.otherAudio = outside
            parts.landing = outside
            let pasteboard = pasteboard
            parts.paster = {
                Paster(
                    events: pasteboard, pasteboard: pasteboard, restoreDelay: .milliseconds(1),
                    writes: $0)
            }
            parts.watcher = { _, onResult in
                FieldWatcher(
                    system: { field.attach() }, clock: GrowthInput(),
                    interval: FieldWatcher.pollInterval, onResult: onResult)
            }
            parts.defaults = TestDefaults()
            parts.rawShortcutHeld = { false }
            parts.frontApp = {
                FrontApp(pid: 42, bundleID: "com.example.editor", name: "Editor")
            }
            let key = key
            parts.hotkey = { _, _ in key }
            preview.announce = { _ in }
            coordinator = TakeCoordinator(
                preview: preview, history: history, vocabulary: vocabulary,
                settings: Settings(
                    hotkey: .modifierKeys([.rightControl]), locale: Locale(identifier: "en_US"),
                    saveAudio: true, learnFromFixes: true),
                parts: parts)
            history.store = store
            coordinator.store = store
            coordinator.stored = { [weak self] _ in
                self?.stored += 1
                self?.storedAt = .now
            }
            coordinator.startHotkey()
        }

        func press() {
            virtual += 10
            key.press(at: virtual)
        }

        func release() { key.release(at: virtual + 3) }

        func until(_ what: String, _ limit: Double = 60, _ done: () -> Bool) async -> Bool {
            let end = clock.now + .seconds(limit)
            while !done() {
                if clock.now > end {
                    print("BENCH growth: gave up waiting for \(what), \(coordinator.takePhases)")
                    return false
                }
                try? await Task.sleep(for: .microseconds(200))
            }
            return true
        }

        func rest() async {
            _ = await until("rest") { !coordinator.hasTakeInFlight }
        }

        func quiet() async {
            await rest()
            await coordinator.learning.weighed()
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    private static func ms(_ duration: Duration) -> Double { duration / .milliseconds(1) }

    private static func shown(_ value: Double, _ digits: Int = 2) -> String {
        String(format: "%.\(digits)f", value)
    }

    private static func middle(_ times: [Double]) -> String {
        guard !times.isEmpty else { return "none" }
        let sorted = times.sorted()
        return "\(shown(sorted[sorted.count / 2])) (p95 \(shown(sorted[sorted.count * 95 / 100])))"
    }

    private static func withRig(_ body: (Rig) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-growth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rig = try await Rig(folder: folder)
        try await body(rig)
        await rig.quiet()
        rig.coordinator.stopHotkey()
        rig.coordinator.learning.stop()
    }

    private static func heap() -> [String: (count: Int, bytes: Int)] {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sudo")
        process.arguments = ["-n", "/usr/bin/heap", "\(getpid())"]
        let file = FileManager.default.temporaryDirectory.appending(
            path: "heap-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let output = try? FileHandle(forWritingTo: file) else { return [:] }
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return [:] }
        process.waitUntilExit()
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var found: [String: (count: Int, bytes: Int)] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 4, let count = Int(parts[0]), let bytes = Int(parts[1]),
                Double(parts[2]) != nil
            else { continue }
            let name = parts[3...].joined(separator: " ")
            found[name, default: (0, 0)].count += count
            found[name, default: (0, 0)].bytes += bytes
        }
        if found.isEmpty { print("BENCH heap gave nothing: \(text.prefix(300))") }
        return found
    }

    private static func compare(
        _ name: String, _ before: [String: (count: Int, bytes: Int)],
        _ after: [String: (count: Int, bytes: Int)]
    ) {
        let grown = after.map { key, value in
            (
                key, value.count - (before[key]?.count ?? 0),
                value.bytes - (before[key]?.bytes ?? 0)
            )
        }.filter { $0.1 > 20 || $0.2 > 20_000 }.sorted { $0.2 > $1.2 }
        for (key, count, bytes) in grown.prefix(25) {
            print("BENCH heap \(name): +\(count) blocks, +\(bytes) bytes, \(key)")
        }
        if grown.isEmpty { print("BENCH heap \(name): nothing grew") }
    }

    @Test func thousandsOfTakes() async throws {
        try await Self.withRig { rig in
            var before = Usage.now()
            var early: [String: (count: Int, bytes: Int)] = [:]
            var press: [Double] = []
            var paste: [Double] = []
            var store: [Double] = []
            var pasted = 0
            for index in 1...1000 {
                switch index % 25 {
                case 7: rig.capture.set(.failing)
                case 17: rig.capture.set(.quiet)
                default: rig.capture.set(.speech(seconds: 3))
                }
                let kind = index % 25
                let pastes = rig.pasteboard.pastes
                let storedBefore = rig.stored
                let pressed = Self.clock.now
                rig.press()
                if kind == 7 {
                    _ = await rig.until("failure") {
                        if case .error = rig.preview.phase { true } else { false }
                    }
                    rig.release()
                    await rig.rest()
                    continue
                }
                _ = await rig.until("listening") {
                    kind == 17
                        ? rig.preview.phase == .armed && rig.coordinator.hasTakeInFlight
                        : !rig.preview.text.isEmpty && rig.preview.phase == .listening
                }
                press.append(Self.ms(Self.clock.now - pressed))
                if index % 10 == 3 {
                    rig.key.key(PostedHotkey.escapeKeyCode, at: rig.virtual + 1)
                    rig.release()
                    await rig.rest()
                    continue
                }
                let released = Self.clock.now
                rig.release()
                if kind == 17 {
                    await rig.rest()
                    continue
                }
                if index % 10 == 6 {
                    _ = await rig.until("the release read") {
                        rig.preview.phase != .listening
                    }
                    continue
                }
                _ = await rig.until("paste") { rig.pasteboard.pastes > pastes }
                paste.append(Self.ms(rig.pasteboard.pastedAt - released))
                pasted += 1
                _ = await rig.until("stored") { rig.stored > storedBefore }
                await rig.rest()
                store.append(Self.ms(rig.storedAt - rig.pasteboard.pastedAt))
                rig.field.tell()
                if index % 50 == 1 {
                    try await Task.sleep(for: .milliseconds(20))
                    rig.field.change { $0 = $0.replacing("kettle", with: "kettles") }
                    try await Task.sleep(for: .milliseconds(20))
                }
                if index % 5 == 0 { rig.field.change { $0 = "" } }
                guard index % 100 == 0 else { continue }
                let spent = Usage.now()
                await rig.quiet()
                let now = Usage.now()
                print(
                    "BENCH growth takes \(index) | per take: main \(Self.shown((spent.main - before.main) / 100)) ms, process \(Self.shown((spent.cpu - before.cpu) / 100)) ms | press to words \(Self.middle(press)) ms | release to paste \(Self.middle(paste)) ms | paste to stored \(Self.middle(store)) ms | footprint \(Self.shown(now.foot, 1)) MB, heap \(Self.shown(now.bytes)) MB in \(now.blocks) blocks, threads \(now.threads), files \(now.files), stored \(rig.stored), written per take \(Self.shown((spent.written - before.written) / 100, 0)) KB"
                )
                press = []
                paste = []
                store = []
                if index == 300 { early = Self.heap() }
                if index == 1000 {
                    Self.compare("take 300 to \(index)", early, Self.heap())
                }
                try await rig.store.queue.write { db in
                    try db.execute(sql: "UPDATE takes SET startedAt = startedAt - 86400")
                }
                rig.history.reload()
                before = Usage.now()
            }
            print("BENCH growth pasted \(pasted), stored \(rig.stored)")
            var waited = 0
            for seconds in [20, 70, 330, 660] {
                try await Task.sleep(for: .seconds(seconds - waited))
                waited = seconds
                let now = Usage.now()
                let kept = Self.heap().filter {
                    $0.key.hasPrefix("Task stack") || $0.key.hasPrefix("dispatch_source_t")
                }.map { "\($0.value.count) \($0.key.prefix(18))" }.joined(separator: ", ")
                print(
                    "BENCH idle \(seconds) s after 1000 takes | \(kept) | footprint \(Self.shown(now.foot, 1)) MB, heap \(Self.shown(now.bytes)) MB in \(now.blocks) blocks"
                )
            }
        }
    }

    private static func sampling(_ name: String, _ seconds: Int) -> Process? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sudo")
        process.arguments = [
            "-n", "/usr/bin/sample", "\(getpid())", "\(seconds)", "1", "-mayDie", "-file",
            FileManager.default.currentDirectoryPath + "/sample-\(name).txt",
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) == nil ? nil : process
    }

    private static func long(
        _ rig: Rig, minutes: Double, speed: Double, name: String, sampled: Bool
    ) async throws {
        rig.capture.set(.paced(seconds: minutes * 60 + 0.5, speed: speed))
        let start = Usage.now()
        var last = start
        let pastes = rig.pasteboard.pastes
        let stored = rig.stored
        rig.press()
        for minute in 1...Int(minutes) {
            while rig.capture.delivered < Double(minute) * 60 {
                try await Task.sleep(for: .milliseconds(25))
            }
            let now = Usage.now()
            print(
                "BENCH \(name), minute \(minute) | main \(shown(now.main - last.main, 0)) ms, process \(shown(now.cpu - last.cpu, 0)) ms for this minute of audio | \(rig.preview.text.words.count) words shown, footprint +\(shown(now.foot - start.foot, 1)) MB, heap +\(shown(now.bytes - start.bytes, 1)) MB"
            )
            last = now
        }
        var words = -1
        while words != rig.preview.text.words.count {
            words = rig.preview.text.words.count
            try await Task.sleep(for: .seconds(1))
        }
        let sampler = sampled ? sampling(name, 4) : nil
        if sampled { try await Task.sleep(for: .seconds(2)) }
        let mark = Usage.now()
        let released = clock.now
        rig.release()
        _ = await rig.until("paste", 120) { rig.pasteboard.pastes > pastes }
        _ = await rig.until("stored", 120) { rig.stored > stored }
        await rig.rest()
        let after = Usage.now()
        print(
            "BENCH \(name), release\(sampled ? " (sampled)" : "") | \(words) words | to paste \(shown(ms(rig.pasteboard.pastedAt - released), 1)) ms, to stored \(shown(ms(rig.storedAt - released), 1)) ms | main \(shown(after.main - mark.main, 1)) ms, process \(shown(after.cpu - mark.cpu, 1)) ms | footprint before the take \(shown(start.foot, 1)), at release \(shown(mark.foot, 1)), after \(shown(after.foot, 1)) MB"
        )
        sampler?.waitUntilExit()
    }

    @Test func aLongTakeAsItGrows() async throws {
        try await Self.withRig { rig in
            for _ in 0..<3 {
                let stored = rig.stored
                rig.press()
                _ = await rig.until("words") { !rig.preview.text.isEmpty }
                rig.release()
                _ = await rig.until("stored") { rig.stored > stored }
                await rig.rest()
            }
            for minutes in [1.0, 5, 10] {
                try await Self.long(
                    rig, minutes: minutes, speed: 10, name: "slow \(Int(minutes)) min",
                    sampled: false)
                var waited = 0
                for seconds in minutes == 10 ? [1, 5, 15, 30, 60] : [1, 5, 15] {
                    try await Task.sleep(for: .seconds(seconds - waited))
                    waited = seconds
                    let now = Usage.now()
                    print(
                        "BENCH kept \(seconds) s after a \(Int(minutes)) min take: footprint \(Self.shown(now.foot, 1)) MB, heap \(Self.shown(now.bytes, 1)) MB"
                    )
                }
            }
            let freed = malloc_zone_pressure_relief(nil, 0)
            print(
                "BENCH kept after asking malloc to let go of \(freed) bytes: footprint \(Self.shown(Usage.footprint(), 1)) MB"
            )
            try await Self.long(
                rig, minutes: 10, speed: 20, name: "sampled-10-min", sampled: true)
        }
    }
}
