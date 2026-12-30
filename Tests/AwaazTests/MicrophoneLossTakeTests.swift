import AVFoundation
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazAudio

// ADR 0013 D100
nonisolated final class HostTime: Sendable {
    private let ticks: Mutex<UInt64>

    init(seconds: Double) {
        ticks = Mutex(AVAudioTime.hostTime(forSeconds: seconds))
    }

    var now: UInt64 { ticks.withLock { $0 } }

    func pass(_ seconds: Double) {
        ticks.withLock { $0 += AVAudioTime.hostTime(forSeconds: seconds) }
    }
}

// ADR 0003 D70
nonisolated final class PluggedMicrophone: CaptureSource {
    private nonisolated struct State {
        var sink: (@Sendable (CapturedBuffer) -> Void)?
        var ended: (@Sendable (DeviceInput.Ending) -> Void)?
        var starts = 0
    }

    let device: AudioDevice
    private let time: HostTime
    private let state = Mutex(State())
    // ADR 0003 D232
    private let stopGate: DispatchSemaphore?

    init(_ device: AudioDevice, time: HostTime, holdsStop: Bool = false) {
        self.device = device
        self.time = time
        stopGate = holdsStop ? DispatchSemaphore(value: 0) : nil
    }

    var isRunning: Bool { state.withLock { $0.sink != nil } }
    var starts: Int { state.withLock { $0.starts } }

    func start(
        into sink: @escaping @Sendable (CapturedBuffer) -> Void,
        ended: @escaping @Sendable (DeviceInput.Ending) -> Void
    ) throws(CaptureError) {
        state.withLock {
            $0.sink = sink
            $0.ended = ended
            $0.starts += 1
        }
    }

    func stop() {
        stopGate?.wait()
        state.withLock { $0.sink = nil }
    }

    func releaseStops(_ count: Int) {
        for _ in 0..<count { stopGate?.signal() }
    }

    func speak(seconds: Double = 1) {
        for tone in ToneCapture.tone(seconds: seconds) {
            let heard = CapturedBuffer(
                buffer: tone.buffer, time: AVAudioTime(hostTime: time.now), level: tone.level)
            state.withLock { $0.sink }?(heard)
            time.pass(0.1)
        }
    }

    func leave() {
        state.withLock { $0.ended }?(.gone)
    }

    // ADR 0003 D234
    func changeRate() {
        state.withLock { $0.ended }?(.formatChanged)
    }
}

// ADR 0003 D225
nonisolated final class PluggedCapture: AudioCapturing {
    private let real: MicrophoneCapture
    private let first: AudioDevice?

    init(
        _ microphones: [PluggedMicrophone], tail: ReleaseTail, stopLimit: DispatchTimeInterval,
        clock: TestClock, time: HostTime
    ) {
        first = microphones.first?.device
        real = MicrophoneCapture(
            open: { device throws(CaptureError) in
                guard let found = microphones.first(where: { $0.device == device }) else {
                    throw .deviceGone(device)
                }
                return found
            },
            bridge: { _ in nil }, authorization: { .authorized },
            next: { _, left in microphones.map(\.device).first { !left.contains($0.uid) } },
            tail: { _ in tail }, stopLimit: stopLimit, clock: clock, hostTime: { time.now })
    }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await real.start(device: first)
    }

    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await real.start(device: first, pressed: pressed, preRoll: preRoll)
    }

    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool, priority: [String],
        changed: @escaping @Sendable (CaptureChange) -> Void
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await real.start(
            device: first, pressed: pressed, preRoll: preRoll, priority: priority,
            changed: changed)
    }

    func stop() async -> CaptureSummary? {
        await real.stop()
    }
}

nonisolated struct NothingFocused: FocusReading {
    func snapshot(locatingCaret: Bool) -> FocusSnapshot? { nil }
    func surroundings() -> CaretSurroundings? { nil }
    func classNames() -> [String]? { nil }
}

// ADR 0001 D81
@MainActor @Suite struct MicrophoneLossTakeTests {
    static let inserted = PreviewPhase.error("The microphone went away. Your words are inserted.")
    // ADR 0001 D82
    static let insertedInPart = PreviewPhase.error(
        "The microphone went away. What was heard is inserted.")
    static let missed = PreviewPhase.error("Some words were not heard. The rest is inserted.")
    static let copied = PreviewPhase.error("The microphone went away. Your words are copied.")

    final class Dictations {
        var began = 0
        var ended = 0
    }

    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let key: PostedHotkey
        let desk: PluggedMicrophone
        let laptop: PluggedMicrophone
        let recognizer: FakeRecognizer
        let otherAudio: FakeOtherAudio
        let store: TakeStore
        let pastes: PasteLog
        let dictations: Dictations
        // ADR 0013 D100
        let clock: TestClock
        let time: HostTime

        func stored() -> [TakeRecord] { (try? store.takes(limit: 10)) ?? [] }
    }

    func withRig(
        laptopPlugged: Bool = false, tail: ReleaseTail = .fixed(.zero),
        focus: any FocusReading = FakeFocus(), stopsHang: Bool = false,
        finishHangs: Bool = false, says: [String] = ["hello there", "and again"],
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-microphone-loss-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try FileManager.default.createDirectory(
                at: StoreOpener.scratchDirectory(in: store.directory),
                withIntermediateDirectories: true)
            let captureClock = TestClock()
            defer { captureClock.stop() }
            let time = HostTime(seconds: 1000)
            let desk = PluggedMicrophone(
                AudioDevice(
                    id: 21, uid: "desk", name: "Desk Microphone", isDefault: true, transport: .usb),
                time: time, holdsStop: stopsHang)
            let laptop = PluggedMicrophone(
                AudioDevice(
                    id: 3, uid: "laptop", name: "Laptop Microphone", isDefault: false,
                    transport: .builtIn), time: time)
            let recognizer = FakeRecognizer(takes: says, finishHangs: finishHangs)
            let otherAudio = FakeOtherAudio()
            let pastes = PasteLog()
            let key = PostedHotkey(hotkey: HotkeyTakeTests.hotkey)
            let clock = TestClock()
            defer { clock.stop() }
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.capture = PluggedCapture(
                laptopPlugged ? [desk, laptop] : [desk], tail: tail,
                stopLimit: stopsHang ? MicrophoneCapture.stopLimit : .seconds(60),
                clock: captureClock, time: time)
            parts.recognizer = recognizer
            parts.otherAudio = otherAudio
            parts.focus = focus
            parts.accessibility = FakeAccessibility()
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            parts.hotkey = { _, _ in key }
            parts.clock = clock
            // ADR 0013 D410
            let preview = PreviewModel(clock: clock)
            preview.announce = { _ in }
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(), vocabulary: VocabularyModel(),
                settings: Settings(
                    hotkey: HotkeyTakeTests.hotkey, mutesOtherAudio: true,
                    locale: Locale(identifier: "en_US"), saveAudio: true, learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            let dictations = Dictations()
            coordinator.dictating = { edge in
                switch edge {
                case .began: dictations.began += 1
                case .ended: dictations.ended += 1
                }
            }
            leftovers = Leftovers(coordinator, store)
            coordinator.startHotkey()
            defer { coordinator.stopHotkey() }
            try await body(
                Rig(
                    coordinator: coordinator, preview: preview, key: key, desk: desk,
                    laptop: laptop, recognizer: recognizer, otherAudio: otherAudio, store: store,
                    pastes: pastes, dictations: dictations, clock: captureClock, time: time))
            // ADR 0013 D234
            #expect(await eventually { !coordinator.hasTakeInFlight })
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    private func press(_ rig: Rig) async throws {
        let starts = rig.desk.starts
        rig.coordinator.hotkeyEvent(.down)
        try #require(await eventually { rig.desk.starts == starts + 1 && rig.desk.isRunning })
    }

    private func recording(of take: TakeRecord, in rig: Rig) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-microphone-loss-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try rig.store.audio(for: take.id).write(to: url)
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let data = try #require(buffer.floatChannelData?[0])
        return Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
    }

    @Test func theOnlyMicrophoneLeavingStillPastesAndSavesWhatWasSaid() async throws {
        try await withRig { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.inserted })
            let take = try #require(rig.stored().first)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.pastes.texts.last?.lowercased().contains("hello there") == true)
            #expect(abs(take.durationMs - 1000) < 50)
            #expect(take.microphone == "Desk Microphone")
            #expect(try recording(of: take, in: rig).count > 14_000)
            #expect(rig.otherAudio.mutes == 1)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(rig.stored().count == 1)
        }
    }

    @Test func aTakeCarriesOnWithTheNextMicrophoneAsOneTake() async throws {
        try await withRig(laptopPlugged: true) { rig in
            try await press(rig)
            rig.desk.speak()
            try #require(await eventually { rig.recognizer.fed > 5 })
            let fed = rig.recognizer.fed
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            #expect(await eventually { rig.preview.deviceName == "Laptop Microphone" })
            #expect(await eventually { rig.preview.phase == .listening })
            #expect(rig.otherAudio.unmutes == 0)
            rig.laptop.speak()
            #expect(await eventually { rig.recognizer.fed > fed + 5 })
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { rig.stored().count == 1 })
            #expect(rig.preview.phase == .inserted)
            #expect(rig.recognizer.sessionsStarted == 1)
            #expect(rig.recognizer.violations.isEmpty)
            let take = try #require(rig.stored().first)
            #expect(abs(take.durationMs - 2000) < 50)
            let heard = try recording(of: take, in: rig)
            #expect(heard.count > 30_000)
            #expect(heard.suffix(8_000).contains { $0 > 0.1 })
            #expect(rig.pastes.strokes == 1)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
        }
    }

    @Test func aLossJustAfterTheReleaseKeepsTheTake() async throws {
        try await withRig(tail: .fixed(.milliseconds(450))) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.coordinator.hotkeyEvent(.up)
            rig.desk.leave()
            try #require(await eventually { !rig.desk.isRunning })
            try #require(await rig.clock.run { rig.stored().count == 1 })
            #expect(rig.preview.phase == .inserted)
            #expect(rig.pastes.strokes == 1)
            #expect(rig.stored().first?.microphone == "Desk Microphone")
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
        }
    }

    @Test func aTakeThatHeardNothingEndsInTheError() async throws {
        try await withRig { rig in
            try await press(rig)
            rig.desk.leave()
            #expect(
                await eventually {
                    rig.preview.phase
                        == .error("Microphone unavailable. Check the microphone in Settings.")
                })
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(rig.stored().isEmpty)
            #expect(rig.pastes.strokes == 0)
        }
    }

    // ADR 0004 D24
    @Test func aHandsFreeTakeEndsItsLockAndTheNextTakeWorks() async throws {
        try await withRig { rig in
            rig.key.tap(at: 0)
            rig.key.tap(at: 0.1)
            try #require(
                await eventually {
                    rig.dictations.began == 2 && rig.dictations.ended == 1 && rig.desk.isRunning
                })
            #expect(rig.preview.isLocked)
            #expect(rig.key.watchesKeys)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.inserted })
            #expect(!rig.key.watchesKeys)
            #expect(await eventually { rig.otherAudio.unmutes == 2 })
            let starts = rig.desk.starts
            rig.key.press(at: 700)
            try #require(await eventually { rig.desk.starts == starts + 1 && rig.desk.isRunning })
            #expect(!rig.preview.isLocked)
            rig.desk.speak()
            rig.key.release(at: 702)
            try #require(await eventually { rig.stored().count == 2 })
            #expect(rig.preview.phase == .inserted)
            #expect(rig.pastes.strokes == 2)
            #expect(await eventually { rig.otherAudio.unmutes == 3 })
            #expect(rig.otherAudio.mutes == 3)
        }
    }

    // ADR 0004 D24
    @Test func aHandsFreeTakeStaysLockedOnTheNextMicrophone() async throws {
        try await withRig(laptopPlugged: true) { rig in
            rig.key.tap(at: 0)
            rig.key.tap(at: 0.1)
            try #require(
                await eventually {
                    rig.dictations.began == 2 && rig.dictations.ended == 1 && rig.desk.isRunning
                })
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            #expect(await eventually { rig.preview.deviceName == "Laptop Microphone" })
            #expect(rig.preview.isLocked)
            #expect(rig.key.watchesKeys)
            rig.laptop.speak()
            rig.key.tap(at: 700)
            try #require(await eventually { rig.stored().count == 1 })
            #expect(rig.preview.phase == .inserted)
            #expect(await eventually { !rig.key.watchesKeys })
            #expect(abs((rig.stored().first?.durationMs ?? 0) - 2000) < 50)
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0003 D232
    @Test func aDeadMicrophoneThatNeverStopsLosesNothing() async throws {
        try await withRig(stopsHang: true) { rig in
            defer { rig.desk.releaseStops(2) }
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.inserted })
            let take = try #require(rig.stored().first)
            #expect(try recording(of: take, in: rig).count > 14_000)
            #expect(rig.pastes.texts.last?.lowercased().contains("hello there") == true)
            rig.coordinator.hotkeyEvent(.up)
            try await press(rig)
            rig.desk.speak()
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { rig.stored().count == 2 })
            #expect(rig.pastes.strokes == 2)
            #expect(await eventually { rig.otherAudio.unmutes == 2 })
        }
    }

    // ADR 0004 D88
    @Test(arguments: [PostedHotkey.escapeKeyCode, PostedHotkey.otherKeyCode])
    func aKeyTypedAfterTheTakeEndedByItselfDoesNotCancelIt(keyCode: Int64) async throws {
        try await withRig(finishHangs: true) { rig in
            defer { rig.recognizer.endSlowFinishes() }
            rig.key.press(at: 0)
            try #require(await eventually { rig.desk.isRunning })
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.recognizer.finishesWaiting == 1 })
            rig.key.key(keyCode, at: 2)
            rig.key.release(at: 3)
            try #require(await eventually { rig.key.appReadEveryPress })
            #expect(!rig.key.watchesKeys)
            rig.recognizer.endSlowFinishes()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.inserted })
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0001 D81
    @Test(arguments: [PostedHotkey.escapeKeyCode, PostedHotkey.otherKeyCode])
    func aKeyTypedAfterALossDoesNotCancelATakeThatWaitsForTheRecognizer(
        keyCode: Int64
    ) async throws {
        try await withRig(finishHangs: true) { rig in
            defer { rig.recognizer.endSlowFinishes() }
            rig.key.press(at: 0)
            try #require(await eventually { rig.desk.isRunning })
            rig.desk.speak()
            rig.key.release(at: 2)
            try #require(await eventually { rig.recognizer.finishesWaiting == 1 })
            rig.key.press(at: 10)
            try #require(await eventually { rig.desk.starts == 2 && rig.desk.isRunning })
            rig.desk.speak()
            rig.desk.leave()
            #expect(await eventually { rig.preview.phase == .finalizing })
            rig.key.key(keyCode, at: 12)
            rig.key.release(at: 13)
            try #require(await eventually { rig.key.appReadEveryPress })
            #expect(rig.recognizer.sessionsStarted == 1)
            rig.recognizer.endSlowFinishes()
            try #require(await eventually { rig.stored().count == 2 })
            #expect(await eventually { rig.preview.phase == Self.inserted })
            #expect(rig.pastes.strokes == 2)
        }
    }

    // ADR 0003 D234
    @Test func aNextMicrophoneThatStaysSilentEndsTheTakeAndThePillSaysSo() async throws {
        try await withRig(laptopPlugged: true) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.preview.deviceName == "Laptop Microphone" })
            rig.time.pass(4)
            #expect(await rig.clock.run(budget: .seconds(30)) { !rig.laptop.isRunning })
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.insertedInPart })
            #expect(rig.pastes.strokes == 1)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
        }
    }

    // ADR 0001 D82
    @Test func aReleaseWithNoMicrophoneHearingSaysThatWordsWereMissed() async throws {
        try await withRig(laptopPlugged: true) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            rig.time.pass(2)
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { rig.stored().count == 1 })
            #expect(rig.preview.phase == Self.missed)
            #expect(rig.pastes.strokes == 1)
        }
    }

    @Test func aGapBeforeTheLastMicrophoneLeavesIsStillTold() async throws {
        try await withRig(laptopPlugged: true) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.preview.deviceName == "Laptop Microphone" })
            rig.time.pass(2)
            rig.laptop.speak()
            rig.laptop.leave()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.insertedInPart })
            #expect(rig.pastes.strokes == 1)
        }
    }

    // ADR 0003 D234
    @Test(arguments: [
        (0.6, "Nothing heard"), (3.0, "The microphone fell silent. Nothing was heard."),
    ])
    func aRateChangeWithNothingSaidDoesNotSayTheMicrophoneWentAway(
        silence: Double, caption: String
    ) async throws {
        try await withRig(says: [""]) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.changeRate()
            try #require(await eventually { rig.desk.starts == 2 && rig.desk.isRunning })
            rig.time.pass(silence)
            rig.desk.speak()
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(rig.preview.phase.caption(rawMode: false) == caption)
            #expect(rig.stored().isEmpty)
        }
    }

    @Test func missedWordsWithNoTextFieldAreToldAndTheRestIsCopied() async throws {
        try await withRig(laptopPlugged: true, focus: NothingFocused()) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            rig.time.pass(2)
            rig.coordinator.hotkeyEvent(.up)
            try #require(await eventually { rig.stored().count == 1 })
            #expect(
                rig.preview.phase == .error("Some words were not heard. The rest is copied."))
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.last?.lowercased().contains("hello there") == true)
        }
    }

    // ADR 0001 D83
    @Test func escapeOnTheNextMicrophoneSavesWhatBothHeard() async throws {
        try await withRig(laptopPlugged: true) { rig in
            rig.key.press(at: 0)
            try #require(await eventually { rig.desk.isRunning })
            rig.desk.speak()
            try #require(await eventually { rig.recognizer.fed > 5 })
            let fed = rig.recognizer.fed
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            rig.laptop.speak()
            try #require(await eventually { rig.recognizer.fed > fed + 5 })
            rig.key.key(PostedHotkey.escapeKeyCode, at: 3)
            rig.key.release(at: 4)
            try #require(await eventually { rig.stored().count == 1 })
            let take = try #require(rig.stored().first)
            #expect(take.cancelled)
            #expect(take.rawText == "hello there")
            #expect(abs(take.durationMs - 2000) < 50)
            #expect(try recording(of: take, in: rig).count > 30_000)
            #expect(rig.pastes.texts.isEmpty)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
        }
    }

    // ADR 0001 D83
    @Test func escapeWhileNoMicrophoneHearsSavesTheWordsBefore() async throws {
        try await withRig(laptopPlugged: true) { rig in
            rig.key.press(at: 0)
            try #require(await eventually { rig.desk.isRunning })
            rig.desk.speak()
            try #require(await eventually { rig.recognizer.fed > 5 })
            rig.desk.leave()
            try #require(await eventually { rig.laptop.isRunning })
            rig.time.pass(2)
            rig.key.key(PostedHotkey.escapeKeyCode, at: 3)
            rig.key.release(at: 4)
            try #require(await eventually { rig.stored().count == 1 })
            let take = try #require(rig.stored().first)
            #expect(take.cancelled)
            #expect(take.rawText == "hello there")
            #expect(try recording(of: take, in: rig).count > 14_000)
            #expect(rig.preview.phase == .idle)
            #expect(rig.pastes.texts.isEmpty)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
            #expect(await eventually { !rig.laptop.isRunning })
        }
    }

    // ADR 0001 D83
    @Test func aLossJustAfterEscapeStillSavesTheTake() async throws {
        try await withRig(tail: .fixed(.milliseconds(450))) { rig in
            rig.key.press(at: 0)
            try #require(await eventually { rig.desk.isRunning })
            rig.desk.speak()
            try #require(await eventually { rig.recognizer.fed > 5 })
            rig.key.key(PostedHotkey.escapeKeyCode, at: 2)
            try #require(await eventually { rig.preview.phase == .idle })
            rig.desk.leave()
            try #require(await eventually { !rig.desk.isRunning })
            rig.key.release(at: 3)
            try #require(await rig.clock.run { rig.stored().count == 1 })
            let take = try #require(rig.stored().first)
            #expect(take.cancelled)
            #expect(take.rawText == "hello there")
            #expect(try recording(of: take, in: rig).count > 14_000)
            #expect(rig.preview.phase == .idle)
            #expect(rig.pastes.texts.isEmpty)
            #expect(await eventually { rig.otherAudio.unmutes == 1 })
        }
    }

    @Test func aTakeWithNoTextFieldIsCopiedAndSaysWhy() async throws {
        try await withRig(focus: NothingFocused()) { rig in
            try await press(rig)
            rig.desk.speak()
            rig.desk.leave()
            try #require(await eventually { rig.stored().count == 1 })
            #expect(await eventually { rig.preview.phase == Self.copied })
            #expect(rig.pastes.strokes == 0)
            #expect(rig.pastes.texts.last?.lowercased().contains("hello there") == true)
        }
    }
}
