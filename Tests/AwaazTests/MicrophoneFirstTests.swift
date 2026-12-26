import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

nonisolated final class PressLog: Sendable {
    nonisolated enum Step: Equatable {
        case gaveWay
        case muted
        case otherAudioBack
        case asked(preRoll: Bool)
        case stopped
        case readBegan
        case readEnded
    }

    private let held = Mutex<[Step]>([])

    var steps: [Step] { held.withLock { $0 } }
    var asks: Int { steps.count(where: MicrophoneFirstTests.isAsked) }
    var stops: Int { steps.count { $0 == .stopped } }

    func note(_ step: Step) {
        held.withLock { $0.append(step) }
    }

    func firstIndex(_ matches: (Step) -> Bool) -> Int? {
        steps.firstIndex(where: matches)
    }
}

nonisolated final class LoggedCapture: AudioCapturing {
    private let fake = FakeCapture()
    private let log: PressLog
    private let refuses: Bool
    private let dies: Bool
    private let running = Mutex(false)
    private let ended = Mutex<CaptureError?>(nil)
    let asked = DispatchSemaphore(value: 0)
    let stopping = Gate(open: true)

    init(log: PressLog, refuses: Bool, dies: Bool) {
        self.log = log
        self.refuses = refuses
        self.dies = dies
    }

    var isRunning: Bool { running.withLock { $0 } }
    var overlaps: Int { fake.overlaps }
    var failure: CaptureError? { ended.withLock { $0 } }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: .now, preRoll: true)
    }

    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        log.note(.asked(preRoll: preRoll))
        defer { asked.signal() }
        if refuses { throw CaptureError.engineFailed("no input device") }
        let stream = try await fake.start(device: device)
        running.withLock { $0 = true }
        if dies {
            ended.withLock { $0 = .deviceGone(FakeCapture.builtIn) }
            _ = await fake.stop()
        }
        return stream
    }

    func stop() async -> CaptureSummary? {
        await Blocking.run { self.stopping.hold() }
        let summary = await fake.stop()
        running.withLock { $0 = false }
        log.note(.stopped)
        return summary
    }
}

nonisolated struct LoggedOtherAudio: OtherAudioMuting {
    let log: PressLog
    let playing: OutputRoute?

    func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute? {
        if playing != nil { log.note(.muted) }
        return playing
    }

    func unmute() { log.note(.otherAudioBack) }

    func prepare() {}
}

nonisolated final class HeldRead: AccessibilityReading {
    private let log: PressLog
    private let until: DispatchSemaphore
    private let holds = Mutex(false)
    private static let gaveUp = Mutex(false)
    private let work = Mutex<(@Sendable () -> Void)?>(nil)

    init(log: PressLog, until: DispatchSemaphore) {
        self.log = log
        self.until = until
    }

    func hold(meanwhile: (@Sendable () -> Void)? = nil) {
        holds.withLock { $0 = true }
        work.withLock { $0 = meanwhile }
    }

    func frontmostApp() -> FrontmostApp? {
        log.note(.readBegan)
        let held = holds.withLock { holds in
            defer { holds = false }
            return holds
        }
        if held, Self.gaveUp.withLock({ $0 }) || !until.waitForRealWork() {
            Self.gaveUp.withLock { $0 = true }
            Issue.record("the read at the press ended before the microphone was asked for")
        }
        if held {
            work.withLock { work in
                defer { work = nil }
                return work
            }?()
        }
        log.note(.readEnded)
        return FrontmostApp(bundleID: "com.example.notes", name: "Notes", pid: 42)
    }

    func windowTitle(pid: pid_t) -> String? { "Garden plan" }

    func focusedText() -> FocusedText {
        FocusedText(selection: "make it shorter", value: "make it shorter")
    }
}

// ADR 0003 D224
@MainActor
@Suite(.serialized) struct MicrophoneFirstTests {
    final class Panel {
        var isOpen = false
    }

    struct Rig {
        let coordinator: TakeCoordinator
        let preview: PreviewModel
        let log: PressLog
        let capture: LoggedCapture
        let read: HeldRead
        let recognizer: FakeRecognizer
        let store: TakeStore
        let pastes: PasteLog
        let panel: Panel

        var isAtRest: Bool {
            !coordinator.hasTakeInFlight && !capture.isRunning && capture.overlaps == 0
        }

        func storedTakes() -> Int { (try? store.takes(limit: 10).count) ?? -1 }
    }

    func withRig(
        playing: OutputRoute? = nil, refuses: Bool = false, dies: Bool = false,
        real: NumberedCapture? = nil, focus: any FocusReading = FakeFocus(),
        recognizer: FakeRecognizer = FakeRecognizer(takes: ["hello there", "and again"]),
        _ body: (Rig) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-microphone-first-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let leftovers: Leftovers
        do {
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let log = PressLog()
            let capture = LoggedCapture(log: log, refuses: refuses, dies: dies)
            defer { capture.stopping.release() }
            let read = HeldRead(log: log, until: real?.started ?? capture.asked)
            let pastes = PasteLog()
            let panel = Panel()
            var parts = TakeCoordinator.Parts()
            parts.quietLanding()
            parts.capture = real ?? capture
            parts.recognizer = recognizer
            parts.otherAudio = LoggedOtherAudio(log: log, playing: playing)
            parts.focus = focus
            parts.accessibility = read
            parts.pasteboard = QuietPasteboard()
            parts.paster = {
                Paster(
                    events: pastes, pasteboard: pastes, restoreDelay: .milliseconds(1), writes: $0)
            }
            parts.rawShortcutHeld = { false }
            parts.pressGivesWay = { panel.isOpen }
            let clock = TestClock()
            defer { clock.stop() }
            // ADR 0013 D410
            let preview = PreviewModel(clock: clock)
            preview.announce = { _ in }
            let coordinator = TakeCoordinator(
                preview: preview, history: HistoryModel(), vocabulary: VocabularyModel(),
                settings: Settings(
                    mutesOtherAudio: true, locale: Locale(identifier: "en_US"),
                    saveAudio: real != nil,
                    learnFromFixes: false),
                parts: parts)
            coordinator.store = store
            coordinator.dictating = { edge in
                if case .began = edge { log.note(.gaveWay) }
            }
            leftovers = Leftovers(coordinator, store)
            try await body(
                Rig(
                    coordinator: coordinator, preview: preview, log: log, capture: capture,
                    read: read, recognizer: recognizer, store: store, pastes: pastes, panel: panel))
            #expect(await eventually { !coordinator.hasTakeInFlight })
        }
        // ADR 0013 D430
        #expect(await eventually { leftovers.gone }, "outlived the test: \(leftovers)")
    }

    nonisolated static func isAsked(_ step: PressLog.Step) -> Bool {
        if case .asked = step { true } else { false }
    }

    @Test func theMicrophoneIsAskedForWhileTheAppInFrontIsStillRead() async throws {
        try await withRig { rig in
            rig.read.hold()
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            let asked = try #require(rig.log.firstIndex(Self.isAsked))
            let ended = try #require(rig.log.firstIndex { $0 == .readEnded })
            #expect(asked < ended)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.storedTakes() == 1 })
            let stored = try #require(try rig.store.takes(limit: 1).first)
            #expect(stored.mode == .rewrite(selection: "make it shorter"))
            #expect(stored.appBundleID == "com.example.notes")
            #expect(stored.windowTitle == "Garden plan")
            #expect(rig.log.asks == 1)
            #expect(await eventually { rig.isAtRest })
        }
    }

    // ADR 0003 D10
    @Test(arguments: [OutputRoute.speakers, .headphones])
    func otherAudioIsMutedBeforeTheMicrophoneOpens(route: OutputRoute) async throws {
        try await withRig(playing: route) { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            let muted = try #require(rig.log.firstIndex { $0 == .muted })
            let asked = try #require(rig.log.firstIndex(Self.isAsked))
            #expect(muted < asked)
            // ADR 0003 D11
            #expect(rig.log.steps[asked] == .asked(preRoll: route == .headphones))
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.log.steps.contains(.otherAudioBack) })
            #expect(rig.log.steps.count { $0 == .otherAudioBack } == 1)
        }
    }

    // ADR 0003 D13
    @Test func aSecondTakeWaitsForTheFirstToLetGoOfTheMicrophone() async throws {
        try await withRig { rig in
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.capture.stopping.close()
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { rig.capture.stopping.isHolding })
            rig.coordinator.hotkeyEvent(.down)
            #expect(rig.log.asks == 1)
            rig.capture.stopping.release()
            #expect(await eventually { rig.log.asks == 2 })
            let stopped = try #require(rig.log.firstIndex { $0 == .stopped })
            let again = try #require(rig.log.steps.lastIndex(where: Self.isAsked))
            #expect(stopped < again)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.isAtRest })
        }
    }

    @Test(arguments: [HotkeyEvent.escape, .abandon])
    func aTakeCancelledWhileThePressWasReadLeavesNoMicrophone(event: HotkeyEvent) async throws {
        try await withRig(playing: .speakers) { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            rig.coordinator.hotkeyEvent(event)
            #expect(await eventually { rig.log.steps.contains(.otherAudioBack) })
            #expect(await eventually { rig.isAtRest })
            #expect(rig.log.asks == 1)
            #expect(rig.log.stops == 1)
            #expect(rig.storedTakes() == 0)
        }
    }

    @Test func aTakeReleasedWhileThePressWasReadEndsAsUsual() async throws {
        try await withRig { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await eventually { rig.isAtRest })
            #expect(rig.log.asks == 1)
            #expect(rig.log.stops == 1)
        }
    }

    @Test func aTapThatTurnsIntoALockLeavesOneMicrophone() async throws {
        try await withRig { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            rig.coordinator.hotkeyEvent(.lock)
            #expect(await eventually { rig.log.asks == 2 && rig.capture.isRunning })
            #expect(rig.log.stops == 1)
            #expect(rig.capture.overlaps == 0)
            #expect(rig.coordinator.takePhases.count == 1)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.log.stops == 2)
        }
    }

    @Test func aMicrophoneThatFailsWhileThePressIsReadFailsTheTake() async throws {
        try await withRig(refuses: true) { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            #expect(rig.coordinator.takePhases == ["armed"])
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            guard case .error = rig.preview.phase else {
                Issue.record("the pill shows \(rig.preview.phase), not the failure")
                return
            }
            #expect(rig.storedTakes() == 0)
        }
    }

    @Test func aTakeTheRecognizerRefusesLeavesNoMicrophone() async throws {
        try await withRig(recognizer: FakeRecognizer(takes: ["hello"], refusals: 1)) { rig in
            rig.read.hold()
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await eventually { rig.isAtRest })
            #expect(rig.log.stops == 1)
        }
    }

    @Test func aRefusedPressNeverAsksForTheMicrophone() async throws {
        try await withRig { rig in
            rig.coordinator.isPaused = true
            rig.coordinator.hotkeyEvent(.down)
            rig.coordinator.hotkeyEvent(.lock)
            #expect(!rig.coordinator.hasTakeInFlight)
            #expect(rig.log.steps.isEmpty)
            rig.coordinator.isPaused = false
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.down)
            #expect(rig.coordinator.takePhases.count == 1)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.isAtRest })
            #expect(rig.log.asks == 1)
        }
    }

    // ADR 0006 D46
    @Test func thePanelGivesWayBeforeTheMicrophoneAndNothingIsReadAtThePress() async throws {
        try await withRig { rig in
            rig.panel.isOpen = true
            rig.coordinator.hotkeyEvent(.down)
            #expect(!rig.log.steps.contains(.readBegan))
            #expect(await eventually { rig.log.asks == 1 })
            let gaveWay = try #require(rig.log.firstIndex { $0 == .gaveWay })
            let asked = try #require(rig.log.firstIndex(Self.isAsked))
            #expect(gaveWay < asked)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { rig.isAtRest })
        }
    }

    @Test func aPasswordFieldStillGetsNothing() async throws {
        try await withRig(focus: SecureFocus()) { rig in
            rig.read.hold()
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed >= fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(rig.pastes.strokes == 0)
            let stored = try rig.store.takes(limit: 10)
            #expect(stored.allSatisfy { $0.mode == .dictate && $0.receipt == nil })
            #expect(await eventually { rig.isAtRest })
        }
    }
}
