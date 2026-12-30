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
import Testing

@testable import Awaaz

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
final class FakeRecognizer: SpeechRecognizing, PieceHearing {
    private struct State {
        var output: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation?
        var text = ""
        var started = 0
        // ADR 0002 D138
        var refused = 0
        var fed = 0
        var fedWaiters: [(count: Int, waiter: CheckedContinuation<Void, Never>)] = []
        var format: AVAudioFormat?
        var cancelled = false
        var violations: [String] = []
        var slowFinishesEnded = false
        var slowFinishWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
        var nextWaiter = 0
        var cancelling = false
        var cancelsHeld = false
        var heldCancels: [CheckedContinuation<Void, Never>] = []
        var putAwaysHeld = false
        var heldPutAways: [CheckedContinuation<Void, Never>] = []
        var piecesInEngine = 0
        var piecesHeard = 0
        var piecesHeld = false
        var heldPieces: [CheckedContinuation<Void, Never>] = []
        var engine: [String] = []
        var feedToHold: Int?
        var heldFeed: CheckedContinuation<Void, Never>?
        var feedReleased = false
    }

    private let state = Mutex(State())
    private let takes: [String]
    // ADR 0002 D139
    private let finishHangs: Bool
    // ADR 0002 D140
    private let fallback: Bool
    // ADR 0002 D141
    private let refusals: Int
    private let slowFinishes: Int
    // ADR 0013 D244
    private let holdsCancels: Bool
    // ADR 0013 D321
    private let hears: @Sendable ([Float]) -> String
    // ADR 0002 D192
    private let heard: String?
    private let listens: @Sendable (CapturedBuffer) -> Void

    init(live: String) {
        takes = [live]
        finishHangs = false
        fallback = false
        refusals = 0
        slowFinishes = .max
        holdsCancels = false
        hears = { _ in "" }
        heard = nil
        listens = { _ in }
    }

    init(
        takes: [String], finishHangs: Bool = false, fallback: Bool = false, refusals: Int = 0,
        slowFinishes: Int = .max, holdsCancels: Bool = false, holdsPutAways: Bool = false,
        hears: @escaping @Sendable ([Float]) -> String = { _ in "" }, heard: String? = nil,
        listens: @escaping @Sendable (CapturedBuffer) -> Void = { _ in }
    ) {
        self.takes = takes
        self.finishHangs = finishHangs
        self.fallback = fallback
        self.refusals = refusals
        self.slowFinishes = slowFinishes
        self.holdsCancels = holdsCancels
        self.hears = hears
        self.heard = heard
        self.listens = listens
        state.withLock {
            $0.cancelsHeld = holdsCancels
            // ADR 0002 D194
            $0.putAwaysHeld = holdsPutAways
        }
    }

    var lastFinishUsedFallback: Bool {
        get async { fallback }
    }

    // ADR 0002 D192
    var lastFinishWords: [HeardWord]? {
        get async {
            let text = heard ?? state.withLock { $0.text }
            return text.split(separator: " ").enumerated().map { index, word in
                HeardWord(
                    text: String(word), start: Double(index) * 0.4,
                    end: Double(index) * 0.4 + 0.3, confidence: index == 1 ? 0.42 : 0.97,
                    alternatives: index == 1
                        ? [HeardWord.Alternative(text: "flarn", score: 0.31)] : [])
            }
        }
    }

    var fed: Int { state.withLock { $0.fed } }
    var sessionsStarted: Int { state.withLock { $0.started } }
    var piecesInEngine: Int { state.withLock { $0.piecesInEngine } }
    var piecesHeard: Int { state.withLock { $0.piecesHeard } }
    var engine: [String] { state.withLock { $0.engine } }
    var violations: [String] { state.withLock { $0.violations } }
    var cancelsWaiting: Int { state.withLock { $0.heldCancels.count } }
    var putAwaysWaiting: Int { state.withLock { $0.heldPutAways.count } }
    var finishesWaiting: Int { state.withLock { $0.slowFinishWaiters.count } }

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
                throw RecognitionError.modelsPreparing
            }
            state.text = takes[min(state.started, takes.count - 1)]
            state.started += 1
            state.engine.append("take")
            state.output = output
            state.format = nil
            state.cancelled = false
            return state.text
        }
        output.yield(TranscriptUpdate(committed: text, volatile: ""))
        return updates
    }

    func feed(_ buffer: CapturedBuffer) async {
        listens(buffer)
        let count = state.withLock { state -> Int in
            state.fed += 1
            guard state.output != nil else {
                if !state.cancelled { state.violations.append("fed outside a session") }
                return state.fed
            }
            if let format = state.format, format != buffer.buffer.format {
                state.violations.append("format changed mid-session")
            }
            state.format = state.format ?? buffer.buffer.format
            return state.fed
        }
        let reached = state.withLock { state in
            let fed = state.fed
            defer { state.fedWaiters.removeAll { $0.count <= fed } }
            return state.fedWaiters.filter { $0.count <= fed }.map(\.waiter)
        }
        for waiter in reached { waiter.resume() }
        let holds = state.withLock { state -> Bool in
            guard state.feedToHold == count else { return false }
            state.feedToHold = nil
            return true
        }
        guard holds else { return }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let released = state.withLock { state -> Bool in
                if !state.feedReleased { state.heldFeed = waiter }
                return state.feedReleased
            }
            if released { waiter.resume() }
        }
    }

    // ADR 0013 D445
    func holdFeed(number: Int) {
        state.withLock { state in
            state.feedToHold = number
            state.feedReleased = false
        }
    }

    var feedHeld: Bool { state.withLock { $0.heldFeed != nil } }

    func releaseFeed() {
        let held = state.withLock { state in
            state.feedReleased = true
            defer { state.heldFeed = nil }
            return state.heldFeed
        }
        held?.resume()
    }

    // ADR 0013 D404
    func waitUntilFed(_ count: Int) async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let reached = state.withLock { state -> Bool in
                guard state.fed < count else { return true }
                state.fedWaiters.append((count: count, waiter: waiter))
                return false
            }
            if reached { waiter.resume() }
        }
    }

    func finish() async throws -> String {
        // ADR 0002 D143
        let (own, text, take) = state.withLock { ($0.output, $0.text, $0.started) }
        if finishHangs, take <= slowFinishes {
            await slowFinish()
        }
        if holdsCancels, state.withLock({ $0.cancelling }) || Task.isCancelled {
            throw CancellationError()
        }
        return state.withLock {
            guard let own, let output = $0.output, own == output else { return text }
            output.finish()
            if !$0.putAwaysHeld { $0.output = nil }
            return text
        }
    }

    // ADR 0002 D194
    func untilPutAway() async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let held = state.withLock { state -> Bool in
                guard state.putAwaysHeld, state.output != nil else { return false }
                state.heldPutAways.append(waiter)
                return true
            }
            if !held { waiter.resume() }
        }
    }

    func endPutAways() {
        let held = state.withLock { state in
            if state.putAwaysHeld { state.output = nil }
            state.putAwaysHeld = false
            defer { state.heldPutAways.removeAll() }
            return state.heldPutAways
        }
        for waiter in held { waiter.resume() }
    }

    private func slowFinish() async {
        let id = state.withLock { state in
            defer { state.nextWaiter += 1 }
            return state.nextWaiter
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let over = state.withLock { state -> Bool in
                    guard !state.slowFinishesEnded, !state.cancelling, !Task.isCancelled else {
                        return true
                    }
                    state.slowFinishWaiters[id] = waiter
                    return false
                }
                if over { waiter.resume() }
            }
        } onCancel: {
            state.withLock { $0.slowFinishWaiters.removeValue(forKey: id) }?.resume()
        }
    }

    private func endSlowFinishWaits(_ state: inout State) -> [CheckedContinuation<Void, Never>] {
        defer { state.slowFinishWaiters.removeAll() }
        return Array(state.slowFinishWaiters.values)
    }

    func cancel() async {
        if holdsCancels {
            let (open, finishes) = state.withLock { state in
                state.cancelling = state.output != nil
                return (state.cancelling, state.cancelling ? endSlowFinishWaits(&state) : [])
            }
            for finish in finishes { finish.resume() }
            if open {
                await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                    let held = state.withLock { state -> Bool in
                        guard state.cancelsHeld else { return false }
                        state.heldCancels.append(waiter)
                        return true
                    }
                    if !held { waiter.resume() }
                }
            }
        }
        state.withLock {
            $0.cancelling = false
            $0.output?.finish()
            $0.output = nil
            $0.cancelled = true
        }
    }

    func endCancels() {
        let held = state.withLock { state in
            state.cancelsHeld = false
            defer { state.heldCancels.removeAll() }
            return state.heldCancels
        }
        for cancel in held { cancel.resume() }
    }

    func hear(piece samples: [Float]) async throws -> HeardPiece {
        let refused = state.withLock { state -> Bool in
            guard state.output == nil else {
                state.violations.append("a meeting piece was heard while a take held the engine")
                return true
            }
            state.piecesInEngine += 1
            return false
        }
        if refused { throw RecognitionError.alreadyRunning }
        defer { state.withLock { $0.piecesInEngine -= 1 } }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let held = state.withLock { state -> Bool in
                guard state.piecesHeld else { return false }
                state.heldPieces.append(waiter)
                return true
            }
            if !held { waiter.resume() }
        }
        guard !Task.isCancelled else {
            state.withLock { $0.engine.append("piece cancelled") }
            throw CancellationError()
        }
        state.withLock {
            $0.piecesHeard += 1
            $0.engine.append("piece")
        }
        var words: [HeardPiece.Word] = []
        for stretch in Self.stretches(of: samples) {
            let parts = hears(Array(samples[stretch])).split(separator: " ").map(String.init)
            let start = Double(stretch.lowerBound) / 16_000
            let step = Double(stretch.count) / 16_000 / Double(max(parts.count, 1))
            words += parts.enumerated().map { index, text in
                HeardPiece.Word(
                    text: text, start: start + Double(index) * step,
                    end: start + Double(index + 1) * step, confidence: 0.9)
            }
        }
        return HeardPiece(words: words)
    }

    nonisolated static func stretches(of samples: [Float]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        var start: Int?
        var last = 0
        for (index, sample) in samples.enumerated() where sample.magnitude > 0.001 {
            if let begun = start, index - last > 4_800 {
                found.append(begun..<(last + 1))
                start = index
            } else if start == nil {
                start = index
            }
            last = index
        }
        if let start { found.append(start..<(last + 1)) }
        return found
    }

    func piecesReady() async -> Bool { true }

    var piecesWaiting: Int { state.withLock { $0.heldPieces.count } }

    func holdPieces() {
        state.withLock { $0.piecesHeld = true }
    }

    func releasePieces() {
        let held = state.withLock { state in
            state.piecesHeld = false
            defer { state.heldPieces.removeAll() }
            return state.heldPieces
        }
        for piece in held { piece.resume() }
    }

    // ADR 0013 D246
    func endSlowFinishes() {
        let finishes = state.withLock { state in
            state.slowFinishesEnded = true
            return endSlowFinishWaits(&state)
        }
        for finish in finishes { finish.resume() }
        endCancels()
    }
}

nonisolated final class Asks: Sendable {
    private let counts = Mutex((all: 0, onMain: 0, onSwiftPool: 0))

    var all: Int { counts.withLock { $0.all } }

    var onMain: Int { counts.withLock { $0.onMain } }

    // ADR 0012 D65
    var onSwiftPool: Int { counts.withLock { $0.onSwiftPool } }

    func note() {
        let onMain = pthread_main_np() != 0
        let onPool = AwaazTestSupport.onSwiftPool
        counts.withLock { counts in
            counts.all += 1
            if onMain { counts.onMain += 1 }
            if onPool { counts.onSwiftPool += 1 }
        }
    }

    func clear() {
        counts.withLock { $0 = (0, 0, 0) }
    }
}

nonisolated final class Gate: Sendable {
    private nonisolated struct State {
        var holding = false
        var open: Bool
        var held: [DispatchSemaphore] = []
    }

    private let state: Mutex<State>

    init(open: Bool = false) {
        state = Mutex(State(open: open))
    }

    var isHolding: Bool { state.withLock { $0.holding } }

    // ADR 0012 D65
    func hold() {
        let waiter = DispatchSemaphore(value: 0)
        let open = state.withLock { state in
            state.holding = true
            if !state.open { state.held.append(waiter) }
            return state.open
        }
        guard !open else { return }
        guard !onSwiftPool else {
            Issue.record("a held Accessibility read would hold a thread of the Swift pool")
            return
        }
        // ADR 0013 D319
        if !waiter.waitForRealWork() {
            Issue.record("a held Accessibility read was never released")
        }
    }

    func release() {
        let held = state.withLock { state in
            state.open = true
            defer { state.held = [] }
            return state.held
        }
        for waiter in held { waiter.signal() }
    }

    func close() {
        state.withLock { state in
            state.holding = false
            state.open = false
        }
    }
}

final class MovableAccessibility: AccessibilityReading, @unchecked Sendable {
    private let state = Mutex(
        (
            front: FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42), ownAsks: 0,
            text: FocusedText(), reads: [String]()
        ))

    var front: FrontmostApp {
        get { state.withLock { $0.front } }
        set { state.withLock { $0.front = newValue } }
    }

    var text: FocusedText {
        get { state.withLock { $0.text } }
        set { state.withLock { $0.text = newValue } }
    }

    var ownAsksOffMain: Int { state.withLock { $0.ownAsks } }

    // ADR 0006 D49
    var reads: [String] { state.withLock { $0.reads } }

    func frontmostApp() -> FrontmostApp? { front }

    func windowTitle(pid: pid_t) -> String? {
        noteAsk(of: pid, read: "windowTitle")
        return "Untitled"
    }

    func focusedText() -> FocusedText {
        noteAsk(of: front.pid, read: "focusedText")
        return text
    }

    func windowText(pid: pid_t) -> String {
        noteAsk(of: pid, read: "windowText")
        return ""
    }

    private func noteAsk(of pid: pid_t, read: String) {
        let own = pid == getpid() && pthread_main_np() == 0
        state.withLock { state in
            state.reads.append(read)
            if own { state.ownAsks += 1 }
        }
    }
}

struct FakeFocus: FocusReading {
    static let field = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    var around: CaretSurroundings?
    var classes: [String]? = []
    let asks = Asks()
    let gate = Gate(open: true)

    func snapshot(locatingCaret: Bool) -> FocusSnapshot? {
        asks.note()
        if pthread_main_np() == 0 { gate.hold() }
        return Self.field
    }

    func surroundings() -> CaretSurroundings? {
        asks.note()
        return around
    }

    func classNames() -> [String]? {
        asks.note()
        return classes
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
        var afterPaste: (@MainActor @Sendable () -> Void)?
    }

    private let state = Mutex(State())

    // ADR 0001 D78
    func afterNextPaste(_ step: @escaping @MainActor @Sendable () -> Void) {
        state.withLock { $0.afterPaste = step }
    }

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
        let step = state.withLock { state -> (@MainActor @Sendable () -> Void)? in
            state.strokes += 1
            guard stroke == .commandV else { return nil }
            defer { state.afterPaste = nil }
            return state.afterPaste
        }
        step?()
    }
}

// ADR 0017 D23
final class KeyboardFocus: KeyEventPosting {
    static let panel: pid_t = 7

    private struct State {
        var holder: pid_t
        var pastedInto: [pid_t] = []
    }

    private let state: Mutex<State>

    init(holder: pid_t) {
        state = Mutex(State(holder: holder))
    }

    var holder: pid_t {
        get { state.withLock { $0.holder } }
        set { state.withLock { $0.holder = newValue } }
    }

    var pastedInto: [pid_t] { state.withLock { $0.pastedInto } }

    func post(_ stroke: KeyStroke) throws {
        guard stroke == .commandV else { return }
        state.withLock { $0.pastedInto.append($0.holder) }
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
    let gate = Gate(open: true)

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
        if pthread_main_np() == 0 { gate.hold() }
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
        var playing: OutputRoute?
        var mutes = 0
        var unmutes = 0
        var prepared = 0
        var exceptions: [Set<String>] = []
        var calls: [Set<String>] = []
    }

    private let state: Mutex<State>

    init(playing: OutputRoute? = .speakers) {
        state = Mutex(State(playing: playing))
    }

    var mutes: Int { state.withLock { $0.mutes } }
    var unmutes: Int { state.withLock { $0.unmutes } }
    var prepared: Int { state.withLock { $0.prepared } }
    var exceptions: [Set<String>] { state.withLock { $0.exceptions } }
    var calls: [Set<String>] { state.withLock { $0.calls } }

    func muteIfAudible(sparing exceptions: Set<String>, calls: Set<String>) -> OutputRoute? {
        state.withLock { state in
            state.exceptions.append(exceptions)
            state.calls.append(calls)
            if state.playing != nil { state.mutes += 1 }
            return state.playing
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
        var checksHeld = false
        var heldChecks = 0
        var page: String?
        var onFocus: (@Sendable (LandingField) -> Void)?
        var focusWatches: [AsyncStream<Void>.Continuation] = []
    }

    private let state = Mutex(State())
    private let checkGate = DispatchSemaphore(value: 0)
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
    // ADR 0013 D317
    func holdChecks() {
        state.withLock { $0.checksHeld = true }
    }

    func releaseChecks() {
        let held = state.withLock { state in
            state.checksHeld = false
            defer { state.heldChecks = 0 }
            return state.heldChecks
        }
        for _ in 0..<held { checkGate.signal() }
    }

    func clickFocusedField(at point: CGPoint) -> Bool {
        asks.note()
        let (held, inField) = state.withLock { state in
            state.clickChecks += 1
            var inField = state.clickInField
            if let arrives = state.focusArrivesOnCheck { inField = state.clickChecks >= arrives }
            if let at = state.fieldAt { inField = inField && at == point }
            guard state.checksHeld else { return (false, inField) }
            guard !onSwiftPool else {
                Issue.record("a held click check would hold a thread of the Swift pool")
                return (false, inField)
            }
            state.heldChecks += 1
            return (true, inField)
        }
        if held { checkGate.wait() }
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
    private let classed = Mutex<[String]?>([])
    private let gated = Mutex<Gate?>(nil)
    private let caretGated = Mutex<Gate?>(nil)
    let asks = Asks()
    let caretAsks = Asks()

    var gate: Gate? {
        get { gated.withLock { $0 } }
        set { gated.withLock { $0 = newValue } }
    }

    var caretGate: Gate? {
        get { caretGated.withLock { $0 } }
        set { caretGated.withLock { $0 = newValue } }
    }

    var now: FocusSnapshot? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    var classes: [String]? {
        get { classed.withLock { $0 } }
        set { classed.withLock { $0 = newValue } }
    }

    func classNames() -> [String]? {
        asks.note()
        return classes
    }

    func snapshot(locatingCaret: Bool) -> FocusSnapshot? {
        asks.note()
        var answer = now
        if locatingCaret {
            caretAsks.note()
            if pthread_main_np() == 0 { caretGate?.hold() }
        } else {
            answer?.caretFrame = nil
        }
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
