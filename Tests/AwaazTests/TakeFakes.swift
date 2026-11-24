import AVFAudio
import ApplicationServices
import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazSpeech
import AwaazTestSupport
import AwaazWriting
import Foundation
import Synchronization

@testable import Awaaz

// ADR 0013 D239
func eventually(timeout: Duration = .seconds(30), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

// ADR 0013 D240
final class FakeCapture: AudioCapturing {
    private struct State {
        var continuation: AsyncStream<CapturedBuffer>.Continuation?
        var overlaps = 0
        var preRolls: [Bool] = []
    }

    static let builtIn = AudioDevice(
        id: 3, uid: "builtin", name: "MacBook Pro Microphone", isDefault: true,
        transport: .builtIn)

    private let state = Mutex(State())
    private let seconds: Double
    private let amplitude: Float
    private let device: AudioDevice
    private let bridged: Duration?

    // ADR 0013 D241
    init(
        seconds: Double = 1, amplitude: Float = 0.3, device: AudioDevice = FakeCapture.builtIn,
        bridged: Duration? = nil
    ) {
        self.seconds = seconds
        self.amplitude = amplitude
        self.device = device
        self.bridged = bridged
    }

    var overlaps: Int { state.withLock { $0.overlaps } }
    var preRolls: [Bool] { state.withLock { $0.preRolls } }

    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        state.withLock { $0.preRolls.append(preRoll) }
        return try await start(device: device)
    }

    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        let (stream, continuation) = AsyncStream<CapturedBuffer>.makeStream()
        let running = state.withLock { state -> Bool in
            guard state.continuation == nil else {
                state.overlaps += 1
                return true
            }
            state.continuation = continuation
            return false
        }
        if running { throw CaptureError.alreadyRunning }
        for buffer in ToneCapture.tone(seconds: seconds, amplitude: amplitude) {
            continuation.yield(buffer)
        }
        return stream
    }

    func stop() async -> CaptureSummary? {
        let running = state.withLock { state -> Bool in
            defer { state.continuation = nil }
            state.continuation?.finish()
            return state.continuation != nil
        }
        return running ? CaptureSummary(device: device, bridged: bridged) : nil
    }
}

// ADR 0013 D242
final class FakeRecognizer: SpeechRecognizing {
    private struct State {
        var output: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation?
        var text = ""
        var started = 0
        // ADR 0002 D138
        var refused = 0
        var fed = 0
        var format: AVAudioFormat?
        var cancelled = false
        var violations: [String] = []
        var slowFinishesEnded = false
        var cancelling = false
    }

    private let state = Mutex(State())
    private let takes: [String]
    // ADR 0002 D139
    private let finishDelay: Duration
    // ADR 0002 D140
    private let fallback: Bool
    // ADR 0013 D243
    private let publishesAtFinish: Bool
    // ADR 0002 D141
    private let refusals: Int
    private let slowFinishes: Int
    // ADR 0013 D244
    private let cancelDelay: Duration

    init(live: String) {
        takes = [live]
        finishDelay = .zero
        fallback = false
        publishesAtFinish = false
        refusals = 0
        slowFinishes = .max
        cancelDelay = .zero
    }

    init(
        takes: [String], finishDelay: Duration = .zero, fallback: Bool = false,
        publishesAtFinish: Bool = false, refusals: Int = 0, slowFinishes: Int = .max,
        cancelDelay: Duration = .zero
    ) {
        self.takes = takes
        self.finishDelay = finishDelay
        self.fallback = fallback
        self.publishesAtFinish = publishesAtFinish
        self.refusals = refusals
        self.slowFinishes = slowFinishes
        self.cancelDelay = cancelDelay
    }

    // ADR 0013 D245
    static let finishedEnding = " and the last words the live engine heard after the release"

    var lastFinishUsedFallback: Bool {
        get async {
            if publishesAtFinish { try? await Task.sleep(for: .milliseconds(20)) }
            return fallback
        }
    }

    var fed: Int { state.withLock { $0.fed } }
    var violations: [String] { state.withLock { $0.violations } }

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        let (updates, output) = AsyncThrowingStream<TranscriptUpdate, any Error>.makeStream()
        let text = try state.withLock { state -> String in
            guard state.output == nil else {
                state.violations.append("started while a session was open")
                throw RecognitionError.alreadyRunning
            }
            if state.refused < refusals {
                state.refused += 1
                // ADR 0002 D142
                state.cancelled = true
                throw RecognitionError.modelsPreparing
            }
            state.text = takes[min(state.started, takes.count - 1)]
            state.started += 1
            state.output = output
            state.format = nil
            state.cancelled = false
            return state.text
        }
        output.yield(TranscriptUpdate(committed: text, volatile: ""))
        return updates
    }

    func feed(_ buffer: CapturedBuffer) async {
        state.withLock { state in
            state.fed += 1
            guard state.output != nil else {
                if !state.cancelled { state.violations.append("fed outside a session") }
                return
            }
            if let format = state.format, format != buffer.buffer.format {
                state.violations.append("format changed mid-session")
            }
            state.format = state.format ?? buffer.buffer.format
        }
    }

    func finish() async throws -> String {
        // ADR 0002 D143
        let (own, text, take) = state.withLock { ($0.output, $0.text, $0.started) }
        if finishDelay > .zero, take <= slowFinishes {
            let until = ContinuousClock.now + finishDelay
            while ContinuousClock.now < until, !Task.isCancelled,
                !state.withLock({ $0.slowFinishesEnded || $0.cancelling })
            {
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        if cancelDelay > .zero, state.withLock({ $0.cancelling }) {
            throw CancellationError()
        }
        let ending = publishesAtFinish ? Self.finishedEnding : ""
        return state.withLock {
            let finished = text + ending
            guard let own, let output = $0.output, own == output else { return finished }
            if !ending.isEmpty {
                output.yield(TranscriptUpdate(committed: finished, volatile: ""))
            }
            output.finish()
            $0.output = nil
            return finished
        }
    }

    func cancel() async {
        if cancelDelay > .zero {
            let open = state.withLock { state in
                state.cancelling = state.output != nil
                return state.cancelling
            }
            if open { try? await Task.sleep(for: cancelDelay) }
        }
        state.withLock {
            $0.cancelling = false
            $0.output?.finish()
            $0.output = nil
            $0.cancelled = true
        }
    }

    // ADR 0013 D246
    func endSlowFinishes() {
        state.withLock { $0.slowFinishesEnded = true }
    }
}

nonisolated final class Asks: Sendable {
    private let counts = Mutex((all: 0, onMain: 0))

    var all: Int { counts.withLock { $0.all } }

    var onMain: Int { counts.withLock { $0.onMain } }

    func note() {
        let onMain = pthread_main_np() != 0
        counts.withLock { counts in
            counts.all += 1
            if onMain { counts.onMain += 1 }
        }
    }

    func clear() {
        counts.withLock { $0 = (0, 0) }
    }
}

nonisolated final class Gate: Sendable {
    private let state: Mutex<(holding: Bool, open: Bool)>
    private let opened = DispatchSemaphore(value: 0)

    init(open: Bool = false) {
        state = Mutex((false, open))
    }

    var isHolding: Bool { state.withLock { $0.holding } }

    func hold() {
        let open = state.withLock { state in
            state.holding = true
            return state.open
        }
        if !open { opened.wait() }
    }

    func release() {
        state.withLock { $0.open = true }
        opened.signal()
    }

    func close() {
        state.withLock { $0 = (false, false) }
    }
}

final class MovableAccessibility: AccessibilityReading, @unchecked Sendable {
    private let state = Mutex(
        (front: FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42), ownAsks: 0))

    var front: FrontmostApp {
        get { state.withLock { $0.front } }
        set { state.withLock { $0.front = newValue } }
    }

    var ownAsksOffMain: Int { state.withLock { $0.ownAsks } }

    func frontmostApp() -> FrontmostApp? { front }

    func windowTitle(pid: pid_t) -> String? {
        noteAsk(of: pid)
        return "Untitled"
    }

    func focusedText() -> FocusedText {
        noteAsk(of: front.pid)
        return FocusedText()
    }

    func windowText(pid: pid_t) -> String {
        noteAsk(of: pid)
        return ""
    }

    private func noteAsk(of pid: pid_t) {
        guard pid == getpid(), pthread_main_np() == 0 else { return }
        state.withLock { $0.ownAsks += 1 }
    }
}

struct FakeFocus: FocusReading {
    static let field = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    var around: CaretSurroundings?
    let asks = Asks()
    let gate = Gate(open: true)

    func snapshot() -> FocusSnapshot? {
        asks.note()
        if pthread_main_np() == 0 { gate.hold() }
        return Self.field
    }

    func surroundings() -> CaretSurroundings? {
        asks.note()
        return around
    }
}

struct FakeAccessibility: AccessibilityReading {
    var screen = ""

    func windowText(pid: pid_t) -> String { screen }

    func frontmostApp() -> FrontmostApp? {
        FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42)
    }

    func windowTitle(pid: pid_t) -> String? { "Untitled" }

    func focusedText() -> FocusedText { FocusedText() }
}

struct QuietPasteboard: PasteboardReading {
    var changeCount: Int { 1 }
    func string() -> String? { nil }
}

final class PasteLog: PasteboardWriting, KeyEventPosting {
    private struct State {
        var contents = PasteboardContents(items: [])
        var changeCount = 0
        var texts: [String] = []
        var strokes = 0
        var rejectsNextWrite = false
    }

    private let state = Mutex(State())

    // ADR 0005 D204
    func rejectNextWrite() {
        state.withLock { $0.rejectsNextWrite = true }
    }

    var texts: [String] { state.withLock { $0.texts } }
    var strokes: Int { state.withLock { $0.strokes } }

    var changeCount: Int { state.withLock { $0.changeCount } }

    func contents() -> PasteboardContents { state.withLock { $0.contents } }

    func write(_ contents: PasteboardContents) throws -> Int {
        try state.withLock { state in
            if state.rejectsNextWrite {
                state.rejectsNextWrite = false
                state.contents = PasteboardContents(items: [])
                state.changeCount += 1
                throw PasteFailure.pasteboardRejected(itemCount: contents.items.count)
            }
            state.contents = contents
            state.changeCount += 1
            if let data = contents.items.first?[PasteboardContents.stringType] {
                state.texts.append(String(decoding: data, as: UTF8.self))
            }
            return state.changeCount
        }
    }

    func post(_ stroke: KeyStroke) throws {
        state.withLock { $0.strokes += 1 }
    }
}

// ADR 0013 D247
final class FakeWatcher: FieldWatching {
    private struct State {
        var watched: [(receipt: Receipt, take: UUID)] = []
        var takeWillStarts = 0
        var ownWrites = 0
        var stopped = false
        var onResult: (@MainActor @Sendable (FieldWatchResult) -> Void)?
    }

    private let state = Mutex(State())

    var watched: [(receipt: Receipt, take: UUID)] { state.withLock { $0.watched } }
    var takeWillStarts: Int { state.withLock { $0.takeWillStarts } }
    var ownWrites: Int { state.withLock { $0.ownWrites } }
    var stopped: Bool { state.withLock { $0.stopped } }

    func attach(_ onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void) -> Self {
        state.withLock { $0.onResult = onResult }
        return self
    }

    @MainActor func deliver(_ result: FieldWatchResult) {
        state.withLock { $0.onResult }?(result)
    }

    func watch(_ receipt: Receipt, take: UUID) {
        state.withLock { $0.watched.append((receipt, take)) }
    }

    func takeWillStart() {
        state.withLock { $0.takeWillStarts += 1 }
    }

    func awaazWillWrite(pid: pid_t?) {
        state.withLock { $0.ownWrites += 1 }
    }

    func stop() {
        state.withLock { $0.stopped = true }
    }
}

final class FakeFieldEditor: FieldEditing {
    private struct State {
        var value: String
        var selection: Range<Int>?
        var showsSelection = true
        var watching: AsyncStream<Range<Int>?>.Continuation?
        var element = FakeFieldEditor.element
        var movesFocusAfterDeletion = false
    }

    private static let element = FieldElement(AXUIElementCreateApplication(1))
    private static let elsewhere = FieldElement(AXUIElementCreateApplication(2))

    private let state: Mutex<State>
    let asks = Asks()

    init(value: String = "") {
        state = Mutex(State(value: value))
    }

    var value: String {
        get { state.withLock { $0.value } }
        set { state.withLock { $0.value = newValue } }
    }

    func frontmostBundleID() -> String? { "com.apple.Notes" }

    var showsSelection: Bool {
        get { state.withLock { $0.showsSelection } }
        set { state.withLock { $0.showsSelection = newValue } }
    }

    var isWatched: Bool { state.withLock { $0.watching != nil } }

    var movesFocusAfterDeletion: Bool {
        get { state.withLock { $0.movesFocusAfterDeletion } }
        set { state.withLock { $0.movesFocusAfterDeletion = newValue } }
    }

    func moveFocus() {
        state.withLock { $0.element = Self.elsewhere }
    }

    func focusedField() -> EditableField? {
        asks.note()
        return state.withLock { state in
            EditableField(
                isEditable: true, isSecure: false, isSelectedTextSettable: true,
                value: state.value, element: state.element,
                selection: state.showsSelection ? state.selection : nil)
        }
    }

    func select(_ range: Range<Int>, in field: FieldElement) -> Bool {
        asks.note()
        state.withLock { $0.selection = range }
        return true
    }

    func selections(of field: FieldElement) -> AsyncStream<Range<Int>?> {
        asks.note()
        let (selections, changed) = AsyncStream<Range<Int>?>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        state.withLock { state in
            state.watching = changed
            changed.yield(state.showsSelection ? state.selection : nil)
        }
        return selections
    }

    func replaceSelection(with text: String, in field: FieldElement) -> Bool {
        asks.note()
        return state.withLock { state in
            guard let range = state.selection else { return false }
            var units = Array(state.value.utf16)
            units.replaceSubrange(range, with: Array(text.utf16))
            state.value = String(decoding: units, as: UTF16.self)
            state.selection = nil
            if state.movesFocusAfterDeletion { state.element = Self.elsewhere }
            return true
        }
    }
}

struct KnowingSpellChecker: SpellChecking {
    func guesses(forMisspelled word: String) -> [String]? { nil }
    // ADR 0013 D248
    func knows(_ word: String) -> Bool { false }
}

final class FakeOtherAudio: OtherAudioMuting {
    private struct State {
        var audible: Bool
        var mutes = 0
        var unmutes = 0
        var prepared = 0
        var exceptions: [Set<String>] = []
    }

    private let state: Mutex<State>

    init(audible: Bool = true) {
        state = Mutex(State(audible: audible))
    }

    var mutes: Int { state.withLock { $0.mutes } }
    var unmutes: Int { state.withLock { $0.unmutes } }
    var prepared: Int { state.withLock { $0.prepared } }
    var exceptions: [Set<String>] { state.withLock { $0.exceptions } }

    func muteIfAudible(sparing exceptions: Set<String>) -> Bool {
        state.withLock { state in
            state.exceptions.append(exceptions)
            guard state.audible else { return false }
            state.mutes += 1
            return true
        }
    }

    func unmute() {
        state.withLock { $0.unmutes += 1 }
    }

    func prepare() {
        state.withLock { $0.prepared += 1 }
    }
}

final class FakeLanding: LandingFinding, @unchecked Sendable {
    private struct State {
        var pointed: LandingField?
        var pointedAt: [CGPoint] = []
        var remembered: LandingField?
        var focused: BoxPrint?
        var focusRequests = 0
        var accepts = true
        var clickInField = true
        var clickChecks = 0
        var focusArrivesOnCheck: Int?
        var fieldAt: CGPoint?
        var checkDelay: TimeInterval = 0
        var page: String?
        var onFocus: (@Sendable (LandingField) -> Void)?
        var focusWatches: [AsyncStream<Void>.Continuation] = []
    }

    private let state = Mutex(State())
    let asks = Asks()

    var pointed: LandingField? {
        get { state.withLock { $0.pointed } }
        set { state.withLock { $0.pointed = newValue } }
    }
    var pointedAt: [CGPoint] { state.withLock { $0.pointedAt } }
    var remembered: LandingField? {
        get { state.withLock { $0.remembered } }
        set { state.withLock { $0.remembered = newValue } }
    }
    var focused: BoxPrint? {
        get { state.withLock { $0.focused } }
        set { state.withLock { $0.focused = newValue } }
    }
    var accepts: Bool {
        get { state.withLock { $0.accepts } }
        set { state.withLock { $0.accepts = newValue } }
    }
    var onFocus: (@Sendable (LandingField) -> Void)? {
        get { state.withLock { $0.onFocus } }
        set { state.withLock { $0.onFocus = newValue } }
    }
    var focusRequests: Int { state.withLock { $0.focusRequests } }
    // ADR 0005 D205
    var clickInField: Bool {
        get { state.withLock { $0.clickInField } }
        set { state.withLock { $0.clickInField = newValue } }
    }

    var clickChecks: Int { state.withLock { $0.clickChecks } }
    // ADR 0013 D249
    var focusArrivesOnCheck: Int? {
        get { state.withLock { $0.focusArrivesOnCheck } }
        set { state.withLock { $0.focusArrivesOnCheck = newValue } }
    }
    var fieldAt: CGPoint? {
        get { state.withLock { $0.fieldAt } }
        set { state.withLock { $0.fieldAt = newValue } }
    }
    var checkDelay: TimeInterval {
        get { state.withLock { $0.checkDelay } }
        set { state.withLock { $0.checkDelay = newValue } }
    }

    func clickFocusedField(at point: CGPoint) -> Bool {
        asks.note()
        let (delay, inField) = state.withLock { state in
            state.clickChecks += 1
            var inField = state.clickInField
            if let arrives = state.focusArrivesOnCheck { inField = state.clickChecks >= arrives }
            if let at = state.fieldAt { inField = inField && at == point }
            return (state.checkDelay, inField)
        }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        return inField
    }

    func field(at point: CGPoint, in pid: pid_t) -> LandingField? {
        asks.note()
        return state.withLock {
            $0.pointedAt.append(point)
            return $0.pointed
        }
    }

    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? {
        asks.note()
        guard let remembered, prints.contains(where: { $0.matches(remembered.print) }) else {
            return nil
        }
        return remembered
    }

    func focusedPrint() -> BoxPrint? {
        asks.note()
        return focused
    }

    var page: String? {
        get { state.withLock { $0.page } }
        set { state.withLock { $0.page = newValue } }
    }

    func site(in pid: pid_t) -> String? {
        asks.note()
        return page
    }

    func focus(_ field: LandingField) -> Bool {
        asks.note()
        let (accepts, onFocus) = state.withLock { state in
            state.focusRequests += 1
            return (state.accepts, state.onFocus)
        }
        if accepts, let onFocus {
            onFocus(field)
            focusChanged()
        }
        return accepts
    }

    func focusChanges(in pid: pid_t) -> AsyncStream<Void> {
        asks.note()
        let (changes, watch) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        state.withLock { $0.focusWatches.append(watch) }
        return changes
    }

    func focusChanged() {
        for watch in state.withLock({ $0.focusWatches }) { watch.yield() }
    }
}

@MainActor
final class FakeCarryEvents: CarryEvents {
    private var onClick: (@MainActor (CGPoint) -> Void)?
    private var onEscape: (@MainActor () -> Void)?
    private var onPaste: (@MainActor () -> Void)?
    private(set) var isListening = false

    func start(
        onClick: @escaping @MainActor (CGPoint) -> Void,
        onEscape: @escaping @MainActor () -> Void,
        onPaste: @escaping @MainActor () -> Void
    ) {
        self.onClick = onClick
        self.onEscape = onEscape
        self.onPaste = onPaste
        isListening = true
    }

    func stop() {
        onClick = nil
        onEscape = nil
        onPaste = nil
        isListening = false
    }

    func click(at point: CGPoint = .zero) { onClick?(point) }
    func escape() { onEscape?() }
    func paste() { onPaste?() }
}

final class MovableFocus: FocusReading, @unchecked Sendable {
    private let state = Mutex<FocusSnapshot?>(nil)
    private let gated = Mutex<Gate?>(nil)
    let asks = Asks()

    var gate: Gate? {
        get { gated.withLock { $0 } }
        set { gated.withLock { $0 = newValue } }
    }

    var now: FocusSnapshot? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    func snapshot() -> FocusSnapshot? {
        asks.note()
        let answer = now
        if pthread_main_np() == 0, let gate { gate.hold() }
        return answer
    }
}

extension TakeCoordinator.Parts {
    mutating func quietLanding() {
        landing = FakeLanding()
        frontApp = { nil }
        carryEvents = { FakeCarryEvents() }
        carryOutline = { FakeOutline() }
    }
}

@MainActor
final class FakeOutline: CarryOutlining {
    private(set) var starts = 0
    private(set) var stops = 0
    var isShowing: Bool { starts > 0 && stops < starts }
    func start() { starts += 1 }
    func stop() { stops += 1 }
}
