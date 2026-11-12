import AVFAudio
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

/// Polls a condition on the main actor until it holds or the timeout passes; returns whether
/// it held. For waits on real work only: a wait on a deadline or a hold moves a `TestClock`.
/// The timeout is long since only a failing test reaches it, and a sanitizer run is many times
/// slower than a plain one.
func eventually(timeout: Duration = .seconds(30), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// A microphone that hands over `seconds` of a 16 kHz tone at once and then stays open until
/// `stop`, as a held key would. It is one device, as the real one is: a start while it runs
/// throws, and is counted, and every take runs on it whatever device was asked for.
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

    /// A tone of `seconds` at `amplitude`; 0.001 is under the speech floor, a tap's room noise.
    /// A stop reports `device`, with `bridged` as the bridge's share of the take.
    init(
        seconds: Double = 1, amplitude: Float = 0.3, device: AudioDevice = FakeCapture.builtIn,
        bridged: Duration? = nil
    ) {
        self.seconds = seconds
        self.amplitude = amplitude
        self.device = device
        self.bridged = bridged
    }

    /// Starts that came while a stream was still open.
    var overlaps: Int { state.withLock { $0.overlaps } }
    /// Whether each take asked for the ready microphone's audio from before its press.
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

/// A live recognizer that commits its take's text as soon as it starts and returns it from
/// `finish`: `live` for every take, or the next of `takes` for each. Strict as the real one is
/// about what the stream promises: a start while a session is open throws, and a buffer fed
/// before a session started, after it finished, or in another format than the session's first
/// is counted. Buffers after a cancel are not: Escape races the pump by design.
final class FakeRecognizer: SpeechRecognizing {
    private struct State {
        var output: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation?
        var text = ""
        var started = 0
        /// Starts refused so far, as Unified refuses a take while its models load.
        var refused = 0
        var fed = 0
        var format: AVAudioFormat?
        var cancelled = false
        var violations: [String] = []
        /// Whether the test is over, so a slow finish still waiting returns now.
        var slowFinishesEnded = false
        /// Whether a cancel is putting the session away, with `cancelDelay`.
        var cancelling = false
    }

    private let state = Mutex(State())
    private let takes: [String]
    /// How long `finish` takes, as the real analyzer's finalizing does on a long take.
    private let finishDelay: Duration
    /// Whether every finish says its words came from a fallback engine, as Unified's do when
    /// Parakeet v3 heard a take it heard nothing in.
    private let fallback: Bool
    /// Whether `finish` behaves as Unified's does: it yields the finished words as one last
    /// update before it returns, and asking whether a fallback heard the take suspends, as the
    /// real hop to the recognizer's actor does.
    private let publishesAtFinish: Bool
    /// How many starts are refused with `modelsPreparing` before the first take, as Unified
    /// refuses takes while its models load.
    private let refusals: Int
    /// How many takes, from the first, finish after `finishDelay`; the rest finish at once.
    private let slowFinishes: Int
    /// How long `cancel` takes to put an open session away, as Unified's waits for the fed work
    /// and resets the models. Meanwhile a finish in flight throws at once, as Unified's does
    /// once it finds its take cancelled, and the session stays open, so a start throws.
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

    /// What `finish` returns and, publishing at finish, yields last: the take's words with an
    /// ending long enough that the string lives on the heap.
    static let finishedEnding = " and the last words the live engine heard after the release"

    var lastFinishUsedFallback: Bool {
        get async {
            if publishesAtFinish { try? await Task.sleep(for: .milliseconds(20)) }
            return fallback
        }
    }

    /// Buffers fed so far, over every take.
    var fed: Int { state.withLock { $0.fed } }
    /// What broke the recognizer's contract, empty when nothing did.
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
                // The pump may still feed the refused take's audio; it is dropped, as Unified
                // drops audio without a session.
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
        // The session this finish belongs to: a take dropped during a slow finish is cancelled,
        // and the finish must not end the session the next take opened meanwhile.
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

    /// Returns every slow finish still waiting. A take dropped behind one abandons it, as the
    /// coordinator does a real stuck finish, and it would otherwise hold the coordinator and
    /// its store for its whole delay, past the test and into the process's exit.
    func endSlowFinishes() {
        state.withLock { $0.slowFinishesEnded = true }
    }
}

/// The focus on one ordinary text field in pid 42, now and at every read.
struct FakeFocus: FocusReading {
    static let field = FocusSnapshot(
        pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 0)

    /// What the field holds on each side of its caret; nil for a field that cannot be read.
    var around: CaretSurroundings?

    func snapshot() -> FocusSnapshot? { Self.field }

    func surroundings() -> CaretSurroundings? { around }
}

/// Notes in front, with nothing selected, its window showing `screen`.
struct FakeAccessibility: AccessibilityReading {
    var screen = ""

    func windowText(pid: pid_t) -> String { screen }

    func frontmostApp() -> FrontmostApp? {
        FrontmostApp(bundleID: "com.apple.Notes", name: "Notes", pid: 42)
    }

    func windowTitle(pid: pid_t) -> String? { "Untitled" }

    func focusedText() -> FocusedText { FocusedText() }
}

/// A pasteboard that never changes, for the clipboard watcher.
struct QuietPasteboard: PasteboardReading {
    var changeCount: Int { 1 }
    func string() -> String? { nil }
}

/// Every pasteboard write and key stroke of the paster, in memory.
final class PasteLog: PasteboardWriting, KeyEventPosting {
    private struct State {
        var contents = PasteboardContents(items: [])
        var changeCount = 0
        var texts: [String] = []
        var strokes = 0
        var rejectsNextWrite = false
    }

    private let state = Mutex(State())

    /// Refuses the next write as a full pasteboard does, clearing it first.
    func rejectNextWrite() {
        state.withLock { $0.rejectsNextWrite = true }
    }

    /// The texts written to the pasteboard, oldest first.
    var texts: [String] { state.withLock { $0.texts } }
    /// How many Cmd+V strokes were posted.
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

/// A field watcher that watches nothing: it notes what it was asked, and a test hands the
/// coordinator a watch's result through `deliver`, as the watcher thread would.
final class FakeWatcher: FieldWatching {
    private struct State {
        var watched: [(receipt: Receipt, take: UUID)] = []
        var takeWillStarts = 0
        var ownWrites = 0
        var stopped = false
        var onResult: (@MainActor @Sendable (FieldWatchResult) -> Void)?
    }

    private let state = Mutex(State())

    /// The pastes it was asked to watch, oldest first.
    var watched: [(receipt: Receipt, take: UUID)] { state.withLock { $0.watched } }
    var takeWillStarts: Int { state.withLock { $0.takeWillStarts } }
    var ownWrites: Int { state.withLock { $0.ownWrites } }
    var stopped: Bool { state.withLock { $0.stopped } }

    /// Takes the coordinator's result handler, as the real watcher's init does.
    func attach(_ onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void) -> Self {
        state.withLock { $0.onResult = onResult }
        return self
    }

    /// Reports a watch's result to the coordinator.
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

/// One text field in Notes, in front, holding `value`: what Put back reads, selects and
/// deletes in.
final class FakeFieldEditor: FieldEditing {
    private struct State {
        var value: String
        var selection: Range<Int>?
    }

    private let state: Mutex<State>

    init(value: String = "") {
        state = Mutex(State(value: value))
    }

    /// The field's text now.
    var value: String {
        get { state.withLock { $0.value } }
        set { state.withLock { $0.value = newValue } }
    }

    func frontmostBundleID() -> String? { "com.apple.Notes" }

    func focusedField() -> EditableField? {
        EditableField(
            isEditable: true, isSecure: false, isSelectedTextSettable: true, value: value)
    }

    func select(_ range: Range<Int>) -> Bool {
        state.withLock { $0.selection = range }
        return true
    }

    func replaceSelection(with text: String) -> Bool {
        state.withLock { state in
            guard let range = state.selection else { return false }
            var units = Array(state.value.utf16)
            units.replaceSubrange(range, with: Array(text.utf16))
            state.value = String(decoding: units, as: UTF16.self)
            state.selection = nil
            return true
        }
    }
}

/// A spell checker that flags no word as misspelled and counts no heard word as real English.
struct KnowingSpellChecker: SpellChecking {
    func guesses(forMisspelled word: String) -> [String]? { nil }
    /// No heard word is real English to it, so one fix of an uncommon word is enough.
    func knows(_ word: String) -> Bool { false }
}

/// Other audio for a take to mute: `audible` says whether the speakers are playing any. Counts
/// the mutes and unmutes, with whether the capture was still running at each unmute.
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
    /// The apps each press asked to keep playing.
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

/// A landing finder with nothing under the pointer and no boxes unless a test sets them; a
/// focus request runs `onFocus`, which a test points at its focus fake.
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
    }

    private let state = Mutex(State())

    var pointed: LandingField? {
        get { state.withLock { $0.pointed } }
        set { state.withLock { $0.pointed = newValue } }
    }
    /// Every point the pointer's field was looked up at.
    var pointedAt: [CGPoint] { state.withLock { $0.pointedAt } }
    var remembered: LandingField? {
        get { state.withLock { $0.remembered } }
        set { state.withLock { $0.remembered = newValue } }
    }
    /// The print of the focused element, as a paste's box is remembered.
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
    /// Whether a click lands in the text field it focused; false for a click on a title bar or
    /// plain text that leaves an earlier focus where it was.
    var clickInField: Bool {
        get { state.withLock { $0.clickInField } }
        set { state.withLock { $0.clickInField = newValue } }
    }

    /// How many times a click was checked for a focused field.
    var clickChecks: Int { state.withLock { $0.clickChecks } }
    /// The check, counted from 1, from which a click is in its field: an app that moves the
    /// focus a moment after the click, as Electron's do.
    var focusArrivesOnCheck: Int? {
        get { state.withLock { $0.focusArrivesOnCheck } }
        set { state.withLock { $0.focusArrivesOnCheck = newValue } }
    }
    /// The only point a click lands in a field at, when set.
    var fieldAt: CGPoint? {
        get { state.withLock { $0.fieldAt } }
        set { state.withLock { $0.fieldAt = newValue } }
    }
    /// How long each check takes, as a slow app's answer does.
    var checkDelay: TimeInterval {
        get { state.withLock { $0.checkDelay } }
        set { state.withLock { $0.checkDelay = newValue } }
    }

    func clickFocusedField(at point: CGPoint) -> Bool {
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
        state.withLock {
            $0.pointedAt.append(point)
            return $0.pointed
        }
    }

    func field(matching prints: [BoxPrint], in pid: pid_t) -> LandingField? {
        guard let remembered, prints.contains(where: { $0.matches(remembered.print) }) else {
            return nil
        }
        return remembered
    }

    func focusedPrint() -> BoxPrint? { focused }

    /// The page's host in a browser, which a test sets.
    var page: String? {
        get { state.withLock { $0.page } }
        set { state.withLock { $0.page = newValue } }
    }

    func site(in pid: pid_t) -> String? { page }

    func focus(_ field: LandingField) -> Bool {
        let (accepts, onFocus) = state.withLock { state in
            state.focusRequests += 1
            return (state.accepts, state.onFocus)
        }
        if accepts { onFocus?(field) }
        return accepts
    }
}

/// The clicks, Escape and Command V a carried take waits for, fired by the test.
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

/// A focus whose snapshot a test changes, as a click or a focus request would.
final class MovableFocus: FocusReading, @unchecked Sendable {
    private let state = Mutex<FocusSnapshot?>(nil)

    var now: FocusSnapshot? {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    func snapshot() -> FocusSnapshot? { now }
}

extension TakeCoordinator.Parts {
    /// Landing that never looks at the real screen or listens to real clicks: no app in front.
    mutating func quietLanding() {
        landing = FakeLanding()
        frontApp = { nil }
        carryEvents = { FakeCarryEvents() }
        carryOutline = { FakeOutline() }
    }
}

/// An outline that draws nothing and counts how often it was shown and hidden.
@MainActor
final class FakeOutline: CarryOutlining {
    private(set) var starts = 0
    private(set) var stops = 0
    var isShowing: Bool { starts > 0 && stops < starts }
    func start() { starts += 1 }
    func stop() { stops += 1 }
}
