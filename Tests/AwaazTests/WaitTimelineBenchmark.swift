import AVFAudio
import AVFoundation
import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazSpeech
import AwaazStore
import AwaazTestSupport
import AwaazWriting
@preconcurrency import CoreML
import Darwin
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazAudio
@testable import AwaazParakeet

nonisolated final class WaitMarks: Sendable {
    typealias Instant = ContinuousClock.Instant
    private let events = Mutex<[(name: String, at: Instant)]>([])

    func clear() { events.withLock { $0 = [] } }

    @discardableResult func note(_ name: String) -> Instant {
        let now = ContinuousClock.now
        events.withLock { $0.append((name, now)) }
        return now
    }

    func has(_ name: String) -> Bool { events.withLock { $0.contains { $0.name == name } } }

    func ms(_ name: String, since start: String, last: Bool = false) -> Double? {
        events.withLock { events in
            guard let from = events.last(where: { $0.name == start })?.at else { return nil }
            let after = events.filter { $0.name == name && $0.at >= from }
            guard let at = (last ? after.last : after.first)?.at else { return nil }
            return (at - from) / .milliseconds(1)
        }
    }
}

nonisolated final class BenchStop: Sendable {
    private let state = Mutex(false)
    var isSet: Bool { state.withLock { $0 } }
    func set() { state.withLock { $0 = true } }
}

nonisolated final class SpokenScript: Sendable {
    struct Plan: Sendable {
        var pressed: UInt64
        var audio: [Float]
        var fast: Double
        var speed: Double
    }

    private let plan = Mutex<Plan?>(nil)

    func set(_ new: Plan?) { plan.withLock { $0 = new } }

    static func wall(of virtual: Double, fast: Double, speed: Double) -> Double {
        virtual < fast ? virtual / speed : fast / speed + virtual - fast
    }

    func chunk(at host: UInt64) -> (samples: [Float], step: Double) {
        var samples = (0..<320).map { _ in Float.random(in: -0.0004...0.0004) }
        let step = plan.withLock { plan -> Double in
            guard let plan, host >= plan.pressed else { return 0.02 }
            let wall = AVAudioTime.seconds(forHostTime: host - plan.pressed)
            let turn = plan.fast / plan.speed
            let virtual = wall < turn ? wall * plan.speed : plan.fast + wall - turn
            let first = Int(virtual * 16_000)
            for index in 0..<320 where first + index < plan.audio.count {
                samples[index] += plan.audio[first + index]
            }
            return wall < turn ? 0.02 / plan.speed : 0.02
        }
        return (samples, step)
    }
}

nonisolated final class ScriptedMicrophone: CaptureSource {
    let script: SpokenScript
    let marks: WaitMarks
    let opens: useconds_t
    let stops: useconds_t
    private let running = Mutex(false)
    private let done = DispatchSemaphore(value: 0)

    init(script: SpokenScript, marks: WaitMarks, opens: useconds_t, stops: useconds_t) {
        self.script = script
        self.marks = marks
        self.opens = opens
        self.stops = stops
    }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        usleep(opens)
        running.withLock { $0 = true }
        let thread = Thread { [self] in
            var at = mach_absolute_time()
            while running.withLock({ $0 }) {
                let (samples, step) = script.chunk(at: at)
                let next = at + AVAudioTime.hostTime(forSeconds: step)
                mach_wait_until(next)
                guard running.withLock({ $0 }) else { break }
                if let buffer = Self.buffer(samples, at: at) { sink(buffer) }
                at = next
            }
            done.signal()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        marks.note("hardware stopping")
        let was = running.withLock { running in
            defer { running = false }
            return running
        }
        guard was else { return }
        done.wait()
        usleep(stops)
        marks.note("hardware stopped")
    }

    static func buffer(_ samples: [Float], at host: UInt64) -> CapturedBuffer? {
        guard
            let pcm = AVAudioPCMBuffer(
                pcmFormat: CaptureStream.format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = pcm.floatChannelData?[0]
        else { return nil }
        pcm.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        return CapturedBuffer(
            buffer: pcm, time: AVAudioTime(hostTime: host), level: AudioLevel(measuring: pcm))
    }
}

nonisolated final class MarkedCapture: AudioCapturing {
    let inner: MicrophoneCapture
    let device: AudioDevice
    let ready: Bool
    let marks: WaitMarks

    init(inner: MicrophoneCapture, device: AudioDevice, ready: Bool, marks: WaitMarks) {
        self.inner = inner
        self.device = device
        self.ready = ready
        self.marks = marks
    }

    var failure: CaptureError? { get async { inner.failure } }

    func start(device _: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await inner.start(device: device)
    }

    func start(
        device _: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        marks.note("microphone asked")
        defer { marks.note("microphone running") }
        return try await inner.start(device: device, pressed: pressed, preRoll: preRoll)
    }

    func keepReady(on _: AudioDevice?) async {
        await inner.keepReady(on: ready ? device : nil)
    }

    func stop() async -> CaptureSummary? {
        marks.note("stop asked")
        defer { marks.note("capture ended") }
        return await inner.stop()
    }
}

nonisolated final class MarkedRecognizer: SpeechRecognizing, PieceHearing {
    let inner: UnifiedRecognizer
    let marks: WaitMarks

    init(_ inner: UnifiedRecognizer, marks: WaitMarks) {
        self.inner = inner
        self.marks = marks
    }

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        let updates = try await inner.start(locale: locale, vocabulary: vocabulary)
        marks.note("recognizer started")
        let marks = marks
        let (out, shown) = AsyncThrowingStream<TranscriptUpdate, any Error>.makeStream()
        Task {
            do {
                for try await update in updates {
                    if !(update.committed + update.volatile).isEmpty { marks.note("words") }
                    shown.yield(update)
                }
                shown.finish()
            } catch { shown.finish(throwing: error) }
        }
        return out
    }

    func feed(_ buffer: CapturedBuffer) async {
        marks.note("audio")
        await inner.feed(buffer)
    }

    func released() async {
        marks.note("head start asked")
        await inner.released()
    }

    func finish() async throws -> String {
        marks.note("finish asked")
        defer { marks.note("text heard") }
        return try await inner.finish()
    }

    func untilPutAway() async { await inner.untilPutAway() }
    func cancel() async { await inner.cancel() }
    var lastFinishWords: [HeardWord]? { get async { await inner.lastFinishWords } }
    func hear(piece samples: [Float]) async throws -> HeardPiece {
        try await inner.hear(piece: samples)
    }
    func piecesReady() async -> Bool { await inner.piecesReady() }
}

nonisolated struct TimedEncoder: WindowEncoding {
    let cost: Duration

    func prediction(from input: any MLFeatureProvider) async throws -> any MLFeatureProvider {
        let encoded = try MLMultiArray(shape: [1, 1, 84], dataType: .float32)
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = 84
        try? await Task.sleep(for: cost)
        return try MLDictionaryFeatureProvider(dictionary: [
            "encoder": MLFeatureValue(multiArray: encoded),
            "encoder_length": MLFeatureValue(multiArray: length),
        ])
    }
}

nonisolated final class TimedDecoder: WindowDecoding {
    func decode(
        encoded: MLMultiArray, frameRange: Range<Int>, globalFrameOffset: Int
    ) throws -> [UnifiedRnntDecoder.Emission] {
        [0, 3].map {
            UnifiedRnntDecoder.Emission(
                token: 0, frame: globalFrameOffset + frameRange.lowerBound + $0, prob: 1)
        }
    }

    func snapshot() -> UnifiedRnntDecoder.Snapshot {
        let empty = try! MLMultiArray(shape: [1], dataType: .float32)
        return UnifiedRnntDecoder.Snapshot(token: 0, h: empty, c: empty)
    }

    func restore(_ snapshot: UnifiedRnntDecoder.Snapshot) {}
    func reset() throws {}
}

actor TimedWhole: WholeTakeHearing {
    let cost: Duration
    let marks: WaitMarks

    init(cost: Duration, marks: WaitMarks) {
        self.cost = cost
        self.marks = marks
    }

    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        marks.note("pass began")
        try? await Task.sleep(for: cost)
        marks.note("pass ended")
        let seconds = Double(samples.count) / 16_000
        let timings = stride(from: 0.1, to: max(seconds - 0.4, 0.2), by: 0.4).map {
            TokenTiming(token: " word", tokenId: 0, startTime: $0, endTime: $0 + 0.2, confidence: 1)
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(
            text: timings.map(\.token).joined(), tokenTimings: timings)
    }
}

nonisolated struct SlowField: FocusReading {
    let cost: useconds_t
    let marks: WaitMarks
    var field: FocusSnapshot? = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    func snapshot() -> FocusSnapshot? {
        marks.note("field asked")
        if pthread_main_np() == 0 { usleep(cost) }
        return field
    }

    func surroundings() -> CaretSurroundings? {
        if pthread_main_np() == 0 { usleep(cost) }
        return nil
    }

    func classNames() -> [String]? { [] }
}

nonisolated struct MarkedKeys: KeyEventPosting {
    let marks: WaitMarks
    @MainActor func post(_ stroke: KeyStroke) throws {
        if stroke == .commandV { marks.note("paste") }
    }
}

nonisolated struct TimedCutter: WordCutting {
    let cost: Duration
    let marks: WaitMarks
    var isInstalled: Bool { true }
    func prepare() async {}
    func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText {
        marks.note("cut asked")
        try? await Task.sleep(until: min(deadline, ContinuousClock.now + cost), clock: .continuous)
        marks.note("cut answered")
        return .cut(text)
    }
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct WaitTimelineBenchmark {
    struct Case {
        var name: String
        var seconds = 1.5
        var voiceEnds = -0.4
        var volume: Float = 0.2
        var rounds = 5
        var ready = false
        var bluetooth = false
        var early = false
        var cutter: Duration?
        var fieldCost: useconds_t = 0
        var raw = false
        var selection: String?
        var words = 0
        var busy = false
        var speed = 1.0
        var clip: [Float]?
        var live: Duration = .milliseconds(30)
    }

    nonisolated static let whole: Duration = .milliseconds(190)
    static let headset = AudioDevice(
        id: 4, uid: "headset", name: "Headset", isDefault: false, transport: .bluetooth)

    static func voice(_ seconds: Double, volume: Float) -> [Float] {
        (0..<max(0, Int(seconds * 16_000))).map { index in
            let time = Float(index) / 16_000
            return volume * (0.7 + 0.3 * sin(time * 20)) * sin(time * 1256)
        }
    }

    static func models() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-waits-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        try Data(#"{"0": "\u2581alpha"}"#.utf8).write(to: folder.appending(path: "vocab.json"))
        return folder
    }

    static func timed(_ folder: URL, live: Duration, marks: WaitMarks) -> UnifiedRecognizer {
        UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: TimedEncoder(cost: live),
                    decoder: TimedDecoder(), vocab: folder.appending(path: "vocab.json"))
            }, loadWhole: { @concurrent _ in TimedWhole(cost: whole, marks: marks) })
    }

    struct Rig {
        let coordinator: TakeCoordinator
        let key: PostedHotkey
        let script: SpokenScript
        let marks: WaitMarks
        let carry: FakeCarryEvents
    }

    func withRig(
        _ test: Case, real: UnifiedRecognizer? = nil, landing: FakeLanding? = nil,
        _ body: (Rig) async throws -> Void
    ) async throws {
        let marks = WaitMarks()
        let script = SpokenScript()
        let folder = try Self.models()
        let directory = folder.appending(path: "store")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = real ?? Self.timed(folder, live: test.live, marks: marks)
        await engine.setRollingPass(true)
        await engine.warmUp()
        await engine.setEarlyPass(test.early)
        let recognizer = MarkedRecognizer(engine, marks: marks)
        let device = test.bluetooth ? Self.headset : FakeCapture.builtIn
        let builtIn = FakeCapture.builtIn
        let microphone = MicrophoneCapture(
            open: { opened throws(CaptureError) in
                ScriptedMicrophone(
                    script: script, marks: marks,
                    opens: opened.transport == .bluetooth ? 400_000 : 30_000, stops: 15_000)
            },
            bridge: { $0.transport == .bluetooth ? builtIn : nil },
            authorization: { .authorized }, tail: MicrophoneCapture.tail(for:))
        let capture = MarkedCapture(
            inner: microphone, device: device, ready: test.ready, marks: marks)
        await capture.keepReady(on: device)
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        for index in 0..<test.words { try store.addWord("Zor\(index)vane") }
        let key = PostedHotkey(hotkey: HotkeyTakeTests.hotkey)
        let carry = FakeCarryEvents()
        let pastes = PasteLog()
        var parts = TakeCoordinator.Parts()
        parts.quietLanding()
        parts.carryEvents = { carry }
        parts.capture = capture
        parts.recognizer = recognizer
        parts.pieces = recognizer
        parts.otherAudio = FakeOtherAudio(playing: nil)
        var field = SlowField(cost: test.fieldCost, marks: marks)
        if let landing {
            field.field = nil
            parts.landing = landing
            parts.frontApp = { FrontApp(pid: 42, bundleID: "com.example.notes", name: "Notes") }
            parts.pointer = { CGPoint(x: 10, y: 10) }
            parts.ownWindowCovers = { _ in false }
        }
        parts.focus = field
        let accessibility = MovableAccessibility()
        accessibility.text = FocusedText(selection: test.selection)
        parts.accessibility = accessibility
        parts.pasteboard = QuietPasteboard()
        parts.paster = { Paster(events: MarkedKeys(marks: marks), pasteboard: pastes, writes: $0) }
        let raw = test.raw
        parts.rawShortcutHeld = { raw }
        parts.hotkey = { _, _ in key }
        if let cost = test.cutter { parts.cutter = TimedCutter(cost: cost, marks: marks) }
        let preview = PreviewModel()
        preview.announce = { _ in }
        let vocabulary = VocabularyModel()
        vocabulary.store = store
        let coordinator = TakeCoordinator(
            preview: preview, history: HistoryModel(), vocabulary: vocabulary,
            settings: AwaazCore.Settings(
                hotkey: HotkeyTakeTests.hotkey, keepsMicrophoneReadyAfterTakes: test.ready,
                locale: Locale(identifier: "en_US"), learnFromFixes: false),
            parts: parts)
        coordinator.store = store
        coordinator.startHotkey()
        defer { coordinator.stopHotkey() }
        try await body(
            Rig(coordinator: coordinator, key: key, script: script, marks: marks, carry: carry))
        await microphone.keepReady(on: nil)
    }

    static func hold(_ rig: Rig, _ test: Case) async throws {
        let audio =
            test.clip ?? voice(test.seconds + test.voiceEnds, volume: test.volume)
        let fast = test.speed > 1 ? test.seconds - 3 : 0
        rig.marks.clear()
        let pressed = rig.marks.note("press")
        rig.script.set(
            .init(
                pressed: mach_absolute_time(), audio: audio, fast: fast,
                speed: test.speed))
        rig.key.press(at: ProcessInfo.processInfo.systemUptime)
        let wall = SpokenScript.wall(of: test.seconds, fast: fast, speed: test.speed)
        try await Task.sleep(until: pressed + .seconds(wall), clock: .continuous)
        rig.marks.note("release")
        rig.key.release(at: ProcessInfo.processInfo.systemUptime)
    }

    static func rest(_ rig: Rig, until name: String = "paste") async throws {
        let started = ContinuousClock.now
        while ContinuousClock.now - started < .seconds(10),
            !rig.marks.has(name) || rig.coordinator.hasTakeInFlight
        {
            try await Task.sleep(for: .milliseconds(2))
        }
        try await Task.sleep(for: .milliseconds(350))
    }

    static let steps = [
        "head start asked", "stop asked", "hardware stopping", "hardware stopped",
        "capture ended", "finish asked", "pass ended", "text heard", "cut asked", "cut answered",
        "field asked", "paste",
    ]

    static func middle(_ values: [Double]) -> String {
        let sorted = values.sorted()
        return sorted.isEmpty ? "-" : String(format: "%.1f", sorted[sorted.count / 2])
    }

    static func say(_ name: String, _ takes: [[String: Double]]) {
        let pastes = takes.compactMap { $0["paste"] }
        let worst = String(format: "%.1f", pastes.max() ?? -1)
        var line = "BENCH \(name): release to paste median \(middle(pastes)) worst \(worst)"
        line += " n \(pastes.count)/\(takes.count) |"
        for step in steps {
            let values: [Double] = takes.compactMap { $0[step] }
            line += " \(step) \(middle(values)),"
        }
        line += " after the press:"
        for step in pressSteps {
            let values: [Double] = takes.compactMap { $0["press " + step] }
            line += " \(step) \(middle(values)),"
        }
        print(line)
    }

    static let pressSteps = [
        "microphone asked", "microphone running", "audio", "recognizer started", "words",
    ]

    func run(_ test: Case, real: UnifiedRecognizer? = nil) async throws {
        try await withRig(test, real: real) { rig in
            var takes: [[String: Double]] = []
            let stop = BenchStop()
            if test.busy {
                for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 2) {
                    Thread.detachNewThread {
                        var value = 1.0
                        while !stop.isSet {
                            for _ in 0..<100_000 { value = (value * 1.0000001).squareRoot() + 1 }
                        }
                        if value < 0 { print(value) }
                    }
                }
            }
            defer { stop.set() }
            for _ in 0..<test.rounds {
                try await Self.hold(rig, test)
                try await Self.rest(rig)
                var take: [String: Double] = [:]
                for step in Self.steps {
                    take[step] = rig.marks.ms(step, since: "release", last: step == "pass ended")
                }
                for step in Self.pressSteps {
                    take["press " + step] = rig.marks.ms(step, since: "press")
                }
                takes.append(take)
            }
            Self.say(test.name, takes)
        }
    }

    @Test func releaseToPaste() async throws {
        for early in [false, true] {
            let label = early ? "early pass" : "today"
            for test in [
                Case(name: "one word 0.7 s, voice ended 400 ms before", seconds: 0.7),
                Case(name: "1.5 s, voice ended 400 ms before"),
                Case(name: "1.5 s, voice ended 250 ms before", voiceEnds: -0.25),
                Case(name: "1.5 s, voice ended 100 ms before", voiceEnds: -0.1),
                Case(name: "1.5 s, voice ended 150 ms after", voiceEnds: 0.15),
                Case(name: "1.5 s, ready microphone, 400 ms before", ready: true),
                Case(name: "10 s, 400 ms before", seconds: 10, rounds: 2),
                Case(name: "60 s, 400 ms before", seconds: 60, rounds: 2, speed: 8),
                Case(
                    name: "10 min, 400 ms before", seconds: 600, rounds: 1, speed: 20,
                    live: .milliseconds(8)),
                Case(name: "1.5 s, bluetooth, 400 ms before", bluetooth: true),
                Case(name: "1.5 s, busy machine, 400 ms before", busy: true),
            ] {
                var test = test
                test.early = early
                test.name = "\(label), \(test.name)"
                try await run(test)
            }
        }
        for test in [
            Case(name: "quiet voice -43 dBFS, 400 ms before", volume: 0.0125),
            Case(name: "raw mode, 400 ms before", raw: true),
            Case(name: "rewrite mode, 400 ms before", selection: "a chosen line"),
            Case(name: "cutter 20 ms", cutter: .milliseconds(20)),
            Case(name: "cutter past its budget", cutter: .milliseconds(500)),
            Case(name: "field answers in 100 ms", fieldCost: 100_000),
            Case(name: "300 dictionary words", words: 300),
            Case(name: "2000 dictionary words", words: 2000),
        ] {
            try await run(test)
        }
    }

    @Test func aBoxThatRefusesTheFocus() async throws {
        let landing = FakeLanding()
        landing.pointed = LandingField(
            pid: 42, print: BoxPrint(role: "AXTextArea", placeholder: "Reply"))
        try await withRig(Case(name: "refused"), landing: landing) { rig in
            var waits: [Double] = []
            for _ in 0..<3 {
                try await Self.hold(rig, Case(name: "refused"))
                let started = ContinuousClock.now
                while ContinuousClock.now - started < .seconds(5), !rig.carry.isListening {
                    try await Task.sleep(for: .milliseconds(1))
                }
                rig.marks.note("carry")
                let field = rig.marks.ms("field asked", since: "release") ?? -1
                let carry = rig.marks.ms("carry", since: "release") ?? -1
                waits.append(carry - field)
                rig.carry.escape()
                try await Task.sleep(for: .milliseconds(500))
            }
            print(
                "BENCH box refuses the focus: field read to carry median \(Self.middle(waits)) ms, focus requests \(landing.focusRequests)"
            )
        }
    }

    @Test func aSecondTakeAtOnce() async throws {
        for (label, test) in [
            ("cold", Case(name: "")), ("ready", Case(name: "", ready: true)),
            ("bluetooth", Case(name: "", bluetooth: true)),
        ] {
            for gap in [30, 150] {
                try await withRig(test) { rig in
                    var opened: [Double] = []
                    var first: [Double] = []
                    var pasted: [Double] = []
                    for _ in 0..<3 {
                        var speaking = test
                        speaking.voiceEnds = -0.1
                        try await Self.hold(rig, speaking)
                        try await Task.sleep(for: .milliseconds(gap))
                        rig.marks.note("second press")
                        rig.script.set(
                            .init(
                                pressed: mach_absolute_time(),
                                audio: Self.voice(1, volume: 0.2), fast: 0, speed: 1))
                        rig.key.press(at: ProcessInfo.processInfo.systemUptime)
                        try await Task.sleep(for: .milliseconds(1400))
                        opened.append(
                            rig.marks.ms("microphone running", since: "second press") ?? -1)
                        first.append(rig.marks.ms("paste", since: "release") ?? -1)
                        rig.marks.note("second release")
                        rig.key.release(at: ProcessInfo.processInfo.systemUptime)
                        try await Self.rest(rig)
                        pasted.append(rig.marks.ms("paste", since: "second release") ?? -1)
                    }
                    print(
                        "BENCH second press \(gap) ms after a release, \(label): microphone running \(Self.middle(opened)) ms after the second press, worst \(opened.max() ?? -1), first paste \(Self.middle(first)), second paste \(Self.middle(pasted))"
                    )
                }
            }
        }
    }

    static func clips(in samples: [Float]) -> [[Float]] {
        let frames = stride(from: 0, to: samples.count - 320, by: 320).map { start in
            samples[start..<(start + 320)].contains { $0.magnitude > 0.01 }
        }
        var gaps: [Range<Int>] = []
        var began: Int?
        for (index, loud) in frames.enumerated() {
            if loud {
                if let from = began, index - from >= 13 { gaps.append(from..<index) }
                began = nil
            } else if began == nil {
                began = index
            }
        }
        var clips: [[Float]] = []
        var start = 0
        for gap in gaps where gap.lowerBound - start > 75 {
            clips.append(Array(samples[(start * 320)..<(gap.lowerBound * 320)]))
            start = gap.upperBound
        }
        return clips
    }

    nonisolated static func hear(
        _ recognizer: UnifiedRecognizer, _ speech: [Float], trailing: Double, early: Bool
    ) async throws -> (text: String, passes: Int, dropped: Int, waited: Double) {
        await recognizer.setEarlyPass(early)
        let updates = try await recognizer.start(
            locale: Locale(identifier: "en_US"), vocabulary: [])
        let shown = Task.detached { for try await _ in updates {} }
        var noise = SystemRandomNumberGenerator()
        let all = speech + [Float](repeating: 0, count: Int(trailing * 16_000))
        let heard = all.map { $0 + Float.random(in: -0.0004...0.0004, using: &noise) }
        for start in stride(from: 0, to: heard.count, by: 320) {
            let slice = Array(heard[start..<min(start + 320, heard.count)])
            guard let buffer = ScriptedMicrophone.buffer(slice, at: 0) else { continue }
            await recognizer.feed(buffer)
        }
        await recognizer.released()
        let asked = ContinuousClock.now
        let text = try await recognizer.finish()
        let waited = (ContinuousClock.now - asked) / .milliseconds(1)
        await recognizer.untilPutAway()
        try? await shown.value
        return (
            text, await recognizer.earlyPasses, await recognizer.earlyDropped, waited
        )
    }

    @Test func theRealModel() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let model = environment["AWAAZ_BENCH_MODEL"],
            let folder = environment["AWAAZ_BENCH_SPEECH"]
        else {
            print("BENCH no model given")
            return
        }
        let recognizer = UnifiedRecognizer(modelsDirectory: URL(filePath: model))
        await recognizer.setRollingPass(true)
        await recognizer.warmUp()
        let files = try FileManager.default.contentsOfDirectory(
            at: URL(filePath: folder), includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "wav" }.sorted { $0.path() < $1.path() }
        var timed: [[Float]] = []
        for trailing in [0.4] {
            var count = 0
            var same = 0
            var words = 0
            var seconds = 0.0
            var passes = 0
            var dropped = 0
            var different: [String] = []
            for file in files {
                let speech = try FileFeed.samples(of: file)
                guard speech.count > 160_000 else { continue }
                var takes = Array(Self.clips(in: speech).prefix(8))
                if trailing == 0.4, let clip = takes.first(where: { $0.count > 40_000 }) {
                    timed.append(clip)
                }
                takes.append(Array(speech[..<min(speech.count, 45 * 16_000)]))
                for take in takes {
                    let now = try await Self.hear(
                        recognizer, take, trailing: trailing, early: false)
                    let early = try await Self.hear(
                        recognizer, take, trailing: trailing, early: true)
                    count += 1
                    words += now.text.split(separator: " ").count
                    seconds += Double(take.count) / 16_000
                    passes += early.passes
                    dropped += early.dropped
                    if now.text == early.text {
                        same += 1
                    } else {
                        different.append("[\(now.text)] / [\(early.text)]")
                    }
                }
            }
            print(
                "BENCH real words, \(trailing) s quiet at the end: \(same) of \(count) takes the same text, \(words) words, \(Int(seconds)) s of speech, \(passes) early passes, \(dropped) dropped"
            )
            for line in different.prefix(12) { print("BENCH differs: \(line)") }
        }
        for early in [false, true] {
            for (index, clip) in timed.prefix(3).enumerated() {
                let long = Double(clip.count) / 16_000
                var test = Case(
                    name:
                        "real model, \(early ? "early pass" : "today"), clip \(index) of \(String(format: "%.1f", long)) s, 400 ms before",
                    seconds: long + 0.4, rounds: 4)
                test.early = early
                test.clip = clip
                try await run(test, real: recognizer)
            }
        }
    }
}
