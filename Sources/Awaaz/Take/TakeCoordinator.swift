import AVFAudio
import AppKit
import ApplicationServices
import AwaazAudio
import AwaazContext
import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazSpeech
import AwaazStore
import AwaazWriting
import Foundation
import KeyboardShortcuts
import Observation
import os

/// Owns the take state machine and interprets its effects: the only place the modules are wired
/// together. Every event reaches `handle` on the main actor; the audio pump, the recognizer and
/// the store work off it and report back through the same door, tagged with their take's id so a
/// cancelled take's stragglers are dropped.
@Observable
final class TakeCoordinator {
    /// What the menu bar shows for the coordinator's side of things.
    enum Activity: Equatable {
        case idle
        case listening
        case writing
        case error(String)
    }

    /// The system the coordinator drives, one seam each so tests can drive a whole take with
    /// fakes: the microphone, the live recognizer, the focus, the frontmost app, the pasteboard,
    /// the paster and the undoer, the field watcher and the raw mode shortcut. The defaults are
    /// the real ones.
    struct Parts {
        var capture: any AudioCapturing = MicrophoneCapture()
        var recognizer: any SpeechRecognizing = AppleSpeechRecognizer()
        var focus: any FocusReading = AccessibilityFocusReader()
        var accessibility: any AccessibilityReading = SystemAccessibility()
        var pasteboard: any PasteboardReading = GeneralPasteboardReader()
        /// The paster and the undoer, each made once with what tells the field watcher of
        /// Awaaz's own writes.
        var paster: (any OwnWriteObserving) -> Paster = { Paster(writes: $0) }
        var undoer: (any OwnWriteObserving) -> Undoer = { Undoer(writes: $0) }
        /// Reads the focused field, for whether a notice can still put a fixed word back.
        var fieldEditor: any FieldEditing = AccessibilityFieldEditor()
        /// The field watcher learning from fixes uses, made at the first paste it watches.
        var watcher:
            (@escaping @MainActor @Sendable (FieldWatchResult) -> Void) -> any FieldWatching = {
                FieldWatcher(onResult: $0)
            }
        /// Tells a typo from a spelling when learning from a fix.
        var spellChecker: any SpellChecking = SystemSpellChecker()
        /// Where the first notice ever is remembered.
        var defaults: UserDefaults = .standard
        var rawShortcutHeld: @MainActor () -> Bool = { TakeCoordinator.isRawShortcutHeld }
        /// How long a slow live finish is waited for: without a voice, with words, and at most.
        var liveBudgets = (
            quiet: TakeCoordinator.quietLiveBudget, words: TakeCoordinator.liveBudget,
            limit: TakeCoordinator.liveLimit
        )
        /// How long after its release a take may run before it is dropped.
        var releaseDeadline = TakeCoordinator.stuckAfter
        /// Gives the focus back to the app before awaaz, for Paste again on the Takes page.
        var focusReturn: any FocusReturning = PreviousAppFocus()
        /// Mutes other apps' audio while a take records, when Settings.mutesOtherAudio is on.
        var otherAudio: any OtherAudioMuting = OtherAudioMuter()
        /// Finds a text field for a take when nothing has focus at release.
        var landing: any LandingFinding = AccessibilityLandingFinder()
        /// The app in front at release, nil when it is awaaz.
        var frontApp: @MainActor () -> FrontApp? = { FrontApp.now() }
        /// Where the pointer is, in Accessibility coordinates (Quartz event coordinates are
        /// theirs: the top left of the primary display).
        var pointer: @MainActor () -> CGPoint? = { CGEvent(source: nil)?.location }
        /// Whether awaaz's own window covers a point, which is never hit tested (`OwnWindows`).
        var ownWindowCovers: @MainActor (CGPoint) -> Bool = { OwnWindows.cover($0) }
        /// The clicks and the Escape that end a carried take.
        var carryEvents: @MainActor () -> any CarryEvents = { GlobalCarryEvents() }
        /// The outline, or the tag, on the box under the pointer while a take is carried.
        var carryOutline: @MainActor () -> any CarryOutlining = { CarryOutline() }
        /// How long after asking an app to focus a field its focus is read again.
        var landingSettle: Duration = .milliseconds(80)
        /// How long a take is carried before it is left on the clipboard.
        var carryDuration: Duration = PreviewPhase.carryDuration
        /// The clock the take's deadlines, the error caption's hold and the notice queue's tick
        /// sleep on. Tests pass one they move by hand, so a deadline fires when the test says,
        /// never because a loaded machine ran the real work slowly.
        var clock: any Clock<Duration> = ContinuousClock()
        /// Watches the push-to-talk key, or nil while Accessibility is not granted.
        var hotkey: @MainActor (Hotkey) -> (any HotkeyWatching)? = {
            AXIsProcessTrusted() ? HotkeyMonitor(hotkey: $0) : nil
        }
    }

    /// One take's place in a line of takes that share one resource: it waits for `previous`,
    /// and finishing `done` lets the next take through. Finishing it twice is harmless.
    private struct Turn {
        let previous: Task<Void, Never>?
        let done: AsyncStream<Void>.Continuation
    }

    /// A take's turns at the resources a new press may need while it is still finishing.
    private struct Turns {
        /// The microphone, free once the take's capture stopped.
        let capture: Turn
        /// The live recognizer, free once the take's session finished or was cancelled.
        let recognizer: Turn
        /// The insertion point: takes insert in the order they were started.
        let insert: Turn

        func finishAll() {
            capture.done.finish()
            recognizer.done.finish()
            insert.done.finish()
        }
    }

    /// One take's moving parts, from hotkey down until it is stored or cancelled.
    private struct Session {
        let id: UUID
        let mode: TakeMode
        /// The language the take is heard in.
        let locale: Locale
        /// The dictionary's words and replacements as the take started, put back into what the
        /// engine heard; nil when the take is not in English, which the matcher does not know.
        let dictionary: DictionaryMatcher?
        /// The words in the front window as the take started, which shaping adds to
        /// `dictionary` for this take; none until `screenRead` is done.
        var screen = ScreenWords()
        /// Reads `screen`; shaping waits for it. Nil when screen words are off or the take has
        /// no dictionary.
        var screenRead: Task<Void, Never>?
        /// Started by a double tap: records hands-free until the next press or the time limit.
        let isLocked: Bool
        let clipboardMark: Int
        /// Where the take records, in the store's scratch folder; nil while the store is not open.
        let audioURL: URL?
        let interval: OSSignpostIntervalState
        /// When the hotkey went down, for the startup timings in the log.
        let pressedAt: ContinuousClock.Instant
        /// Whether the press muted other apps' audio, which the take's capture ending unmutes.
        var mutedOthers = false
        var releasedAt: Date?
        /// When the hotkey came up, for the release timings in the log.
        var releasedClock: ContinuousClock.Instant?
        /// Everything the live recognizer has heard so far, its volatile tail included; it keeps
        /// updating after the release while the recognizer hears the take's last audio.
        var liveSoFar = ""
        /// Whether the live recognizer's finished transcript is what a fallback engine heard, the
        /// live one having heard nothing.
        var liveFromFallback = false
        /// Whether the live recognizer's finish returned, with words or without.
        var liveEnded = false
        /// The pump's work: the take's samples and its recording, nil when capture never started.
        var captureTask: Task<TakeAudio?, Never>?
        var recognitionStart: Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never>?
        var recognitionTask: Task<Void, Never>?
        /// The dictionary's words as the take started, for the live session.
        var words: [String] = []
        /// What shaping made of the transcript, with where each part came from; nil until then.
        var shaped: ShapedText?
        var writerTask: Task<Void, Never>?
        var writerTimeout: Task<Void, Never>?
        var writerTimedOut = false
        var lockLimit: Task<Void, Never>?
        var delivery = Delivery.pasted
        /// A paste of this take made while it was still running, by a click's drop or a later
        /// take that took it along: stored with the take, and again after its save in case the
        /// save had already begun.
        var latePaste: (receipt: Receipt, landing: Landing?)?
        /// The trace heights of every 80 ms bucket so far, as the store keeps them.
        var levels: [UInt8] = []
        var machine: TakeMachine
        let turns: Turns
        /// The microphone opening, off the main actor; cancelled with the take, so a take
        /// dropped while it waited for the microphone never opens it.
        var captureOpening: Task<Result<AsyncStream<CapturedBuffer>, any Error>?, Never>?
        /// The capture's start, nil once it failed or the take was over before its turn came.
        var captureStart: Task<AsyncStream<CapturedBuffer>?, Never>?
        /// The capture's stop, made once whether the release or a cancel stops it first.
        var captureStop: Task<Void, Never>?
        /// The microphone the take was heard on and the bridge's share of it, once the capture
        /// stopped; nil before, and when capture never started.
        var microphone: CaptureSummary?
        /// The live recognizer's finish or cancel, made once for the same reason.
        var recognizerEnd: Task<Void, Never>?
        /// Drops the take `releaseDeadline` after its release if it is still running.
        var deadline: Task<Void, Never>?
    }

    /// The writer's budget before the shaped text goes in as it is.
    static let writerBudget: Duration = .seconds(20)
    /// How long after its release a take may still be running before it is dropped, by its own
    /// deadline or by the next press: the live recognizer's longest wait, the writer's whole
    /// budget, then the insert and the store with room to spare.
    static let stuckAfter: Duration = liveLimit + writerBudget + .seconds(10)
    /// How long a locked take records before it stops itself.
    static let lockLimit: Duration = .seconds(10 * 60)

    /// What a lock press does with the take in flight, if any.
    enum LockStart: Equatable {
        /// The locked take starts; a take still finishing carries on in the background.
        case start
        /// The lock's own first tap started a take that is still finishing: it is cancelled
        /// silently, as Escape would, and the locked take starts.
        case replaceTapTake
        /// Listening is paused: the lock is dropped.
        case ignore
    }

    /// The lock press's decision: `inFlightIsTapTake` is whether the take in flight is the one
    /// the lock's first tap started.
    static func lockStart(inFlight: Bool, inFlightIsTapTake: Bool, isPaused: Bool) -> LockStart {
        if isPaused { return .ignore }
        return inFlight && inFlightIsTapTake ? .replaceTapTake : .start
    }

    /// Whether a take released at `releasedAt` has outlived `stuckAfter`; never while it is held.
    static func isStuck(releasedAt: Date?, now: Date) -> Bool {
        guard let releasedAt else { return false }
        return now.timeIntervalSince(releasedAt) > stuckAfter.seconds
    }

    private(set) var activity: Activity = .idle
    /// The settings in force; a hotkey change restarts the monitor, and turning learning from
    /// fixes off stops the field watcher.
    var settings: Settings {
        didSet {
            if settings.hotkey != oldValue.hotkey, hotkey != nil {
                startHotkey()
            }
            learning.isOn = settings.learnFromFixes
            if !settings.carriesToClick {
                endCarry()
            }
            if settings.keepsMicrophoneReadyAfterTakes != oldValue.keepsMicrophoneReadyAfterTakes
                || settings.microphonePriority != oldValue.microphonePriority
            {
                keepMicrophoneReady()
            }
            if settings.mutesOtherAudio, !oldValue.mutesOtherAudio {
                otherAudio.prepare()
            }
        }
    }
    /// Pause Listening: hotkey downs are ignored, a take in flight still finishes, and the
    /// ready microphone closes.
    var isPaused = false {
        didSet {
            if isPaused != oldValue { keepMicrophoneReady() }
        }
    }
    /// Whether a tap starts a hands-free take and the next press ends it,
    /// from the next press. A toggle lock is never a double tap's second press, so a take still
    /// finishing is never taken for its first tap.
    var tapToggles = false {
        didSet {
            decoder.toggles = tapToggles
            tapTake = nil
        }
    }
    /// The history store once AppState opened it; without it a take is inserted but reported as
    /// not saved.
    var store: TakeStore? {
        didSet {
            learning.store = store
            boxes.store = store
        }
    }
    /// Runs with each take's id once it is stored and its session is over; Keep takes for
    /// prunes from here.
    @ObservationIgnored var stored: ((UUID) -> Void)?
    /// Whether any take is recording, being heard or written, or being stored.
    var hasTakeInFlight: Bool {
        !sessions.isEmpty
    }
    /// The last paste, for Undo Last Take: kept until the next paste, an undo, or quit.
    private(set) var lastReceipt: Receipt?
    /// The take whose paste is the newest, kept past an undo: a notice owns Control Option Z only
    /// while its take is this one.
    @ObservationIgnored private var latestPaste: UUID?
    /// Whether a take's text goes into the focused field. Off only in Awaaz Dev's lab, to run
    /// it beside another dictation app on the same shortcut without pasting twice: the take is
    /// still heard, shown and stored.
    var pastes = true

    @ObservationIgnored private let preview: PreviewModel
    @ObservationIgnored private let history: HistoryModel
    @ObservationIgnored private let vocabulary: VocabularyModel
    @ObservationIgnored private let profiles: ProfilesModel
    /// Every take not yet stored or cancelled: the current one, and released takes a new press
    /// left finishing in the background.
    @ObservationIgnored private var sessions: [UUID: Session] = [:]
    /// The take the hotkey, Escape and the preview belong to.
    @ObservationIgnored private var currentID: UUID?
    @ObservationIgnored private let capture: any AudioCapturing
    @ObservationIgnored private let otherAudio: any OtherAudioMuting
    @ObservationIgnored private let recognizer: any SpeechRecognizing
    @ObservationIgnored private let liveBudgets: (quiet: Duration, words: Duration, limit: Duration)
    @ObservationIgnored private let releaseDeadline: Duration
    /// What the deadlines and holds sleep on: `Parts.clock`.
    @ObservationIgnored private let clock: any Clock<Duration>
    /// The ends of the lines of takes waiting for the microphone, the live recognizer and the
    /// insertion point; a new take joins each at its press.
    @ObservationIgnored private var captureLine: Task<Void, Never>?
    @ObservationIgnored private var recognizerLine: Task<Void, Never>?
    @ObservationIgnored private var insertLine: Task<Void, Never>?
    @ObservationIgnored private let rawShortcutHeld: @MainActor () -> Bool
    @ObservationIgnored private var hotkey: (any HotkeyWatching)?
    @ObservationIgnored private let makeHotkey: @MainActor (Hotkey) -> (any HotkeyWatching)?
    @ObservationIgnored private var hotkeyTask: Task<Void, Never>?
    /// The lock gesture, here beside the takes it locks rather than on the tap's thread: a lock
    /// kept in both places once ended the wrong take's when an unlock reached the tap late.
    @ObservationIgnored private var decoder = HotkeyDecoder()
    /// When the tap saw the key event behind the last press and the last release.
    @ObservationIgnored private var pressSeen: ContinuousClock.Instant?
    @ObservationIgnored private var releaseSeen: ContinuousClock.Instant?
    /// How many presses and releases the decoder has read from the current tap, which keeps
    /// watching keystrokes until it has read them all.
    @ObservationIgnored private var edgesRead = 0
    /// Follows the inputs for the ready microphone; nil until the running app starts it.
    @ObservationIgnored private var microphoneWatch: Task<Void, Never>?
    /// Whether the last take is recent enough to keep the microphone ready for the next one.
    @ObservationIgnored private var microphoneWanted = false
    /// Ends `microphoneWanted` once `microphoneReadyFor` passes without a take.
    @ObservationIgnored private var microphoneWindow: Task<Void, Never>?
    @ObservationIgnored private var sessionObservers: [any NSObjectProtocol] = []
    /// How long the microphone stays ready after a take: dictation comes in bursts, and an
    /// always open one kept coreaudiod at 6 to 8 percent of a core all day.
    static let microphoneReadyFor: Duration = .seconds(300)
    /// The take the last press started, so a lock press can tell its own first tap's take.
    @ObservationIgnored private var tapTake: UUID?
    @ObservationIgnored private let focus: any FocusReading
    @ObservationIgnored private let context: ContextCapture
    /// Reads the front window's text for screen words.
    @ObservationIgnored private let windowReader: any AccessibilityReading
    @ObservationIgnored private let clipboard: ClipboardWatcher
    @ObservationIgnored private let paster: Paster
    @ObservationIgnored private let undoer: Undoer
    @ObservationIgnored private let focusReturn: any FocusReturning
    @ObservationIgnored private let landing: any LandingFinding
    @ObservationIgnored private let frontApp: @MainActor () -> FrontApp?
    @ObservationIgnored private let pointer: @MainActor () -> CGPoint?
    @ObservationIgnored private let ownWindowCovers: @MainActor (CGPoint) -> Bool
    @ObservationIgnored private let landingSettle: Duration
    /// The boxes learned per app, which Settings lists.
    @ObservationIgnored let boxes: BoxesModel
    /// The take on the clipboard waiting for a click into a text field, if any.
    @ObservationIgnored private let carrier: Carrier
    @ObservationIgnored private let outline: any CarryOutlining
    /// What is carried: the text and every take in it, oldest first.
    @ObservationIgnored private var carried: (text: String, takes: [UUID])?
    /// Watches each paste, learns from the person's fixes to it and shows the notice.
    @ObservationIgnored let learning: FixLearning
    @ObservationIgnored private let writer = PassthroughWriter()
    @ObservationIgnored private var errorReset: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger.app

    init(
        preview: PreviewModel, history: HistoryModel, vocabulary: VocabularyModel,
        profiles: ProfilesModel, settings: Settings, parts: Parts = Parts()
    ) {
        self.preview = preview
        self.history = history
        self.vocabulary = vocabulary
        self.profiles = profiles
        self.settings = settings
        capture = parts.capture
        otherAudio = parts.otherAudio
        recognizer = parts.recognizer
        liveBudgets = parts.liveBudgets
        releaseDeadline = parts.releaseDeadline
        clock = parts.clock
        makeHotkey = parts.hotkey
        rawShortcutHeld = parts.rawShortcutHeld
        let writes = OwnWriteRelay()
        let paster = parts.paster(writes)
        let undoer = parts.undoer(writes)
        self.paster = paster
        self.undoer = undoer
        focusReturn = parts.focusReturn
        landing = parts.landing
        frontApp = parts.frontApp
        pointer = parts.pointer
        ownWindowCovers = parts.ownWindowCovers
        landingSettle = parts.landingSettle
        boxes = BoxesModel(defaults: parts.defaults)
        carrier = Carrier(events: parts.carryEvents(), duration: parts.carryDuration)
        outline = parts.carryOutline()
        learning = FixLearning(
            preview: preview, vocabulary: vocabulary, writes: writes, paster: paster,
            undoer: undoer, parts: parts)
        let focus = parts.focus
        self.focus = focus
        let clipboard = ClipboardWatcher(pasteboard: parts.pasteboard)
        self.clipboard = clipboard
        context = ContextCapture(
            focus: { focus.snapshot() }, reader: parts.accessibility, clipboard: clipboard)
        windowReader = parts.accessibility
        learning.isOn = settings.learnFromFixes
        learning.isTakeRunning = { [weak self] in !(self?.sessions.isEmpty ?? true) }
        learning.latestPaste = { [weak self] in self?.latestPaste }
        learning.outcomesChanged = { [weak history] in history?.reload() }
        history.pasteAgainAction = { [weak self] id in
            await self?.pasteAgain(take: id) ?? .failed("awaaz is not ready to paste")
        }
        preview.carryDone = { [weak self] in self?.carrier.finish() }
    }

    /// The current take.
    private var session: Session? {
        currentID.flatMap { sessions[$0] }
    }

    /// The current take's phase, idle without one.
    private var phase: TakePhase {
        session?.machine.phase ?? .idle
    }

    /// Joins the end of `line`: the turn waits for whoever joined before, and the next to join
    /// waits for this one's `done`.
    private static func join(_ line: inout Task<Void, Never>?) -> Turn {
        let (signal, done) = AsyncStream<Void>.makeStream()
        let previous = line
        line = Task {
            for await _ in signal {}
        }
        return Turn(previous: previous, done: done)
    }

    // MARK: Hotkey

    /// Whether the hotkey tap is installed.
    var isHotkeyActive: Bool {
        hotkey?.isActive ?? false
    }

    /// Installs the hotkey tap when Accessibility is trusted and stays quiet until then; call it
    /// again after the grant. Replaces a running tap, which a hotkey change relies on.
    /// Keeps the take's microphone open for a while after each take, as the settings and Pause
    /// Listening say, follows it as devices come and go, and closes it when the screen locks or
    /// the Mac sleeps. Only the running app calls it: tests and an E2E run keep nothing open.
    /// Asks for the system audio recording grant at launch when other audio is muted, so its
    /// prompt never lands in the middle of a take; once granted it never shows again.
    func startMutingOtherAudio() {
        if settings.mutesOtherAudio { otherAudio.prepare() }
    }

    func startMicrophoneReadiness() {
        guard microphoneWatch == nil else { return }
        microphoneWatch = Task { [weak self] in
            for await _ in AudioDevices().changes() {
                guard let self else { return }
                keepMicrophoneReady()
            }
        }
        let close: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.closeMicrophoneWindow() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        sessionObservers = [
            workspace.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: nil, using: close),
            workspace.addObserver(
                forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: nil,
                using: close),
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: nil,
                using: close),
        ]
    }

    /// Keeps the microphone ready for `microphoneReadyFor` from now, after a take.
    private func openMicrophoneWindow() {
        microphoneWindow?.cancel()
        microphoneWanted = true
        microphoneWindow = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.microphoneReadyFor)
            guard !Task.isCancelled else { return }
            self?.closeMicrophoneWindow()
        }
        keepMicrophoneReady()
    }

    /// Closes the ready microphone until the next take.
    private func closeMicrophoneWindow() {
        microphoneWindow?.cancel()
        microphoneWindow = nil
        guard microphoneWanted else { return }
        microphoneWanted = false
        keepMicrophoneReady()
    }

    /// Opens, moves or closes the ready microphone for the device the next take would use. A
    /// take running meanwhile keeps its microphone; its release calls this again.
    private func keepMicrophoneReady() {
        guard microphoneWatch != nil else { return }
        let device =
            settings.keepsMicrophoneReadyAfterTakes && microphoneWanted && !isPaused
            ? AudioDevices.pick(priority: settings.microphonePriority) : nil
        Task.detached(priority: .utility) { [capture] in
            await capture.keepReady(on: device)
        }
    }

    func startHotkey() {
        stopHotkey()
        guard let monitor = makeHotkey(settings.hotkey) else {
            logger.notice("hotkey monitor waiting for the Accessibility grant")
            return
        }
        hotkey = monitor
        let edges = monitor.edges()
        edgesRead = 0
        // The decoder outlives the tap, so a take locked before a hotkey change keeps its Escape.
        watchKeys()
        hotkeyTask = Task { [weak self] in
            for await edge in edges {
                // An edge the stopped tap left queued is no press of the new one.
                guard let self, !Task.isCancelled else { return }
                keyEdge(edge)
            }
            guard !Task.isCancelled, let self else { return }
            logger.notice("hotkey monitor stopped delivering events")
        }
        logger.info("hotkey monitor active for \(self.settings.hotkey.logName, privacy: .public)")
    }

    /// Removes the hotkey tap, as while a new key is recorded; `startHotkey()` puts it back.
    func stopHotkey() {
        hotkeyTask?.cancel()
        hotkeyTask = nil
        hotkey?.stop()
        hotkey = nil
        if let event = decoder.forgetPress() { hotkeyEvent(event) }
    }

    // MARK: Undo

    /// Whether Undo Last Take has a paste to remove; the menu item follows it.
    var canUndo: Bool {
        lastReceipt != nil
    }

    /// Listens for the Undo Last Take shortcut, Control Option Z unless changed. Call once.
    func startUndoShortcut() {
        KeyboardShortcuts.onKeyDown(for: .undoLastTake) { [weak self] in
            self?.undoLastTake()
        }
    }

    /// Removes the last paste when it is provably still there, and shows how that went as a
    /// pill. Never while a take is in flight. Done or refused, the receipt is spent. While a
    /// notice of learned words shows for the newest paste, the press is the notice's.
    func undoLastTake() {
        if learning.undoKeyPressed() { return }
        guard sessions.isEmpty else {
            logger.notice("undo ignored while a take is in flight")
            return
        }
        let outcome = undoer.undo(lastReceipt)
        switch outcome {
        case .undone:
            logger.info("undid the last take")
        case .nothingToUndo:
            logger.info("undo with nothing to undo")
        case .refused(let reason):
            logger.notice("undo refused: \(reason, privacy: .public)")
        }
        if outcome != .nothingToUndo {
            lastReceipt = nil
        }
        preview.showAlone(PreviewPhase.afterUndo(outcome))
    }

    // MARK: Copy

    /// Listens for the Copy Last Take shortcut, Control Option C unless changed. Call once.
    func startCopyShortcut() {
        KeyboardShortcuts.onKeyDown(for: .copyLastTake) { [weak self] in
            self?.copyLastTake()
        }
    }

    /// Puts the newest take's text on the clipboard as an ordinary copy, so clipboard managers
    /// keep it, and shows Copied as a pill, or that there is nothing to copy. A take in flight
    /// keeps its pill; the copy still happens.
    func copyLastTake() {
        guard let text = history.rows.first?.finalText, !text.isEmpty else {
            logger.info("copy with nothing to copy")
            if sessions.isEmpty {
                preview.showAlone(.error(PreviewPhase.nothingToCopyCaption))
            }
            return
        }
        do {
            try paster.copyAsText(text)
        } catch {
            // The paster put the old clipboard back, so the take is not on it.
            logger.error("copying the last take failed: \(error)")
            if sessions.isEmpty {
                preview.showAlone(.error(PreviewPhase.notCopiedCaption))
            }
            return
        }
        logger.info("copied the last take, \(text.count) characters")
        if sessions.isEmpty {
            preview.showAlone(.copied)
        }
    }

    // MARK: Paste again

    /// Puts a stored take's final text into the field focused now, for a take that did not
    /// land: the focus goes back to the app before awaaz, whose window the click brought to the
    /// front, then the insertion guard and the paster run as they do for a take, and the paste's
    /// receipt is stored with the take so it stops being a miss. Undo Last Take can take it out
    /// again. When the focus does not come back, a take is in flight or pasting is off, the
    /// text goes on the clipboard instead; a password field gets nothing.
    func pasteAgain(take id: UUID) async -> PasteAgainOutcome {
        let record: TakeRecord
        do {
            guard let store, let found = try store.take(id: id) else {
                return .failed("The take could not be found")
            }
            record = found
        } catch {
            logger.error("paste again could not read take \(id, privacy: .public): \(error)")
            return .failed("The take could not be read")
        }
        let text = record.finalText
        let focusReturned = sessions.isEmpty && pastes ? await focusReturn.returnFocus() : false
        // A take may have started while the focus came back; it owns the insertion point.
        guard focusReturned, sessions.isEmpty else {
            return pasteAgainCopy(text, take: id, focusReturned: focusReturned)
        }
        let now = focus.snapshot()
        let outcome: PasteAgainOutcome
        switch InsertionPolicy.decide(now: now) {
        case .paste:
            var target = context.snapshot(clipboardSince: nil)
            target.focus = now
            do {
                let pasted = PastedText.of(text, mode: record.mode, around: focus.surroundings())
                let receipt = try paster.paste(pasted, context: target)
                lastReceipt = receipt
                logger.info("take \(id, privacy: .public) pasted again, \(text.count) characters")
                do {
                    try store?.update(id: id, receipt: receipt)
                } catch {
                    logger.error("take \(id, privacy: .public) receipt not stored: \(error)")
                }
                history.reload()
                outcome = .pasted
            } catch PasteFailure.pasteboardRejected {
                // The paster put the old clipboard back: a copy now would clear it again.
                logger.error(
                    "take \(id, privacy: .public) paste again failed, the pasteboard refused the text"
                )
                return .failed(PreviewPhase.notCopiedCaption)
            } catch {
                logger.error("take \(id, privacy: .public) paste again failed: \(error)")
                return pasteAgainCopy(text, take: id, focusReturned: true)
            }
        case .clipboardOnly(let reason):
            logger.notice(
                "take \(id, privacy: .public) paste again copied: \(reason, privacy: .public)")
            return pasteAgainCopy(text, take: id, focusReturned: true)
        case .refuse(let reason):
            logger.notice(
                "take \(id, privacy: .public) not pasted again: \(reason, privacy: .public)")
            outcome = .refused
        }
        if let pill = outcome.pill {
            preview.showAlone(pill)
        }
        return outcome
    }

    /// Paste again's fallback: the text on the clipboard, with the pill when it is over the
    /// app the focus went back to.
    private func pasteAgainCopy(
        _ text: String, take id: UUID, focusReturned: Bool
    ) -> PasteAgainOutcome {
        do {
            try paster.copy(text)
        } catch {
            logger.error("take \(id, privacy: .public) paste again copy failed: \(error)")
            return .failed(PreviewPhase.notCopiedCaption)
        }
        let outcome = PasteAgainOutcome.copied(focusReturned: focusReturned)
        // A take that started while the focus came back owns the pill.
        if sessions.isEmpty, let pill = outcome.pill {
            preview.showAlone(pill)
        }
        return outcome
    }

    /// One edge from the hotkey tap: the decoder makes it the take's hotkey event, and the tap
    /// hears whether keystrokes still matter.
    private func keyEdge(_ edge: KeyEdge) {
        if edge.seen != nil { edgesRead += 1 }
        if let event = decoder.decode(edge) {
            switch event {
            case .down, .lock: pressSeen = edge.seen
            case .up: releaseSeen = edge.seen
            case .escape, .abandon: break
            }
            hotkeyEvent(event)
        }
        watchKeys()
    }

    /// One event the decoder made from the key; tests call it to skip the gesture.
    func hotkeyEvent(_ event: HotkeyEvent) {
        logger.notice(
            "hotkey \(String(describing: event), privacy: .public) with the current take \(Self.name(of: self.phase), privacy: .public)\(self.isPaused ? ", paused" : "", privacy: .public)"
        )
        switch event {
        case .down:
            guard !isPaused else { return }
            guard !AppFlavor.current.yieldsHotkey(settings.hotkey) else {
                logger.notice("hotkey down ignored: Awaaz is running on the same key")
                return
            }
            // A carried take waits through a new one, which joins it at its insert.
            carrier.pause()
            tapTake = hotkeyDown()
        case .lock:
            guard !AppFlavor.current.yieldsHotkey(settings.hotkey) else {
                logger.notice("hotkey lock ignored: Awaaz is running on the same key")
                endLock()
                return
            }
            lockDown()
        case .up:
            handle(.hotkeyUp)
        case .escape:
            handle(.escape)
        case .abandon:
            // The hotkey's modifiers were the start of another shortcut: the take goes.
            handle(.escape)
        }
    }

    /// Tells the tap whether keystrokes matter: while the decoder watches Escape.
    private func watchKeys() {
        hotkey?.watchKeys(decoder.watchesEscape, read: edgesRead)
    }

    /// Ends the decoder's lock, which no take records under any more, so the next press starts
    /// a take and Escape is let go.
    private func endLock() {
        decoder.unlock()
        watchKeys()
    }

    /// A double tap: the take records hands-free until the next press. The first tap's own take,
    /// released a moment ago, is still finishing and makes way.
    private func lockDown() {
        let inFlight: Bool =
            switch phase {
            case .idle, .failed: false
            default: true
            }
        let start = Self.lockStart(
            inFlight: inFlight, inFlightIsTapTake: tapTake != nil && session?.id == tapTake,
            isPaused: isPaused)
        tapTake = nil
        switch start {
        case .ignore:
            logger.notice("lock ignored while paused")
            endLock()
            return
        case .replaceTapTake:
            logger.info("the first tap of a lock started a take, cancelling it")
            handle(.escape)
        case .start:
            break
        }
        if hotkeyDown(locked: true) == nil {
            endLock()
        }
        // The first tap's take was dropped, which let a carry go on; the locked take joins it.
        carrier.pause()
    }

    /// When the tap saw the key event behind `event`, so a take's timings count the hop from the
    /// tap's thread to here; now when no key event came just before, as for a take the menu or
    /// a lock's limit starts or ends.
    private func keyTime(of event: HotkeyEvent) -> ContinuousClock.Instant {
        let now = ContinuousClock.now
        let seen: ContinuousClock.Instant? =
            switch event {
            case .down, .lock: pressSeen
            case .up: releaseSeen
            case .escape, .abandon: nil
            }
        guard let seen, now - seen < .seconds(1) else { return now }
        return seen
    }

    /// Starts a take, locked when a double tap started it, and returns its id; nil when a take
    /// in flight made it wait.
    @discardableResult
    private func hotkeyDown(locked: Bool = false) -> UUID? {
        let pressedAt = keyTime(of: .down)
        // A take that never ended after its release would block every take after it in line: it
        // is dropped, as Escape would drop it, and this press starts afresh.
        for stuck in sessions.values where Self.isStuck(releasedAt: stuck.releasedAt, now: .now) {
            logger.error(
                "take \(stuck.id, privacy: .public) did not end after its release, dropping it")
            if stuck.id == currentID {
                handle(.escape)
            } else {
                cancelSession(take: stuck.id)
            }
        }
        switch phase {
        case .armed, .recording:
            logger.notice("hotkey down ignored while a take is recording")
            return nil
        case .idle, .failed:
            if let currentID { cancelSession(take: currentID) }
        case .finalizing, .shaping, .writing, .inserting, .storing:
            // Released and finishing: it inserts and stores in the background, in turn.
            logger.info(
                "take \(self.currentID?.uuidString ?? "", privacy: .public) finishes in the background"
            )
        }
        // The watches are judged before this take's paste lands, and a notice makes way.
        learning.takeWillStart()
        preview.autoHides = true
        let mark = clipboard.mark()
        let captured = context.snapshot(clipboardSince: nil)
        let mode = Self.mode(for: captured, rawShortcutHeld: rawShortcutHeld())
        let id = UUID()
        let locale = settings.locale ?? .current
        let turns = Turns(
            capture: Self.join(&captureLine), recognizer: Self.join(&recognizerLine),
            insert: Self.join(&insertLine))
        var session = Session(
            id: id, mode: mode, locale: locale,
            dictionary: DictionaryMatcher.applies(to: locale)
                ? DictionaryMatcher(
                    words: vocabulary.vocabulary.words,
                    replacements: learning.matcherReplacements(vocabulary.vocabulary)) : nil,
            isLocked: locked, clipboardMark: mark,
            audioURL: store.map {
                StoreOpener.scratchDirectory(in: $0.directory).appending(
                    path: "\(id.uuidString).m4a")
            },
            interval: Signposts.takes.beginInterval("take"), pressedAt: pressedAt,
            // The vocabulary can change between takes, and the machine holds it by value.
            machine: TakeMachine(vocabulary: vocabulary.vocabulary.words), turns: turns)
        // At the press, before the microphone opens: the mute takes about 100 ms to hold.
        if settings.mutesOtherAudio,
            otherAudio.muteIfAudible(sparing: Set(settings.neverMute.map(\.bundleID)))
        {
            session.mutedOthers = true
            logger.notice("take \(id, privacy: .public) muted other audio")
        }
        if locked {
            session.lockLimit = Task { [weak self, clock] in
                try? await clock.sleep(for: Self.lockLimit)
                guard !Task.isCancelled else { return }
                self?.lockLimitReached(take: id)
            }
        }
        sessions[id] = session
        currentID = id
        // Never beside a password field: what is around it may be as private.
        if settings.usesScreenWords, session.dictionary != nil, captured.focus?.isSecure != true {
            readScreen(take: id)
        }
        preview.isRawMode = mode == .raw
        preview.isLocked = locked
        preview.lockHint = settings.hotkey.lockHint
        logger.notice(
            "take \(id, privacy: .public) context read in \((ContinuousClock.now - pressedAt).milliseconds, privacy: .public) ms"
        )
        logger.info(
            "take \(id, privacy: .public) armed in \(captured.appName ?? "unknown app") as \(Self.name(of: mode), privacy: .public)\(locked ? ", locked" : "", privacy: .public)"
        )
        handle(.hotkeyDown(captured, mode), take: id)
        return id
    }

    /// A locked take has recorded for `lockLimit`: it stops as if the key were pressed.
    private func lockLimitReached(take id: UUID) {
        guard currentID == id else { return }
        logger.notice("take \(id, privacy: .public) was locked for \(Self.lockLimit), stopping it")
        handle(.hotkeyUp, take: id)
    }

    /// Raw while the raw mode shortcut is held, rewrite over a selection, otherwise dictate. A
    /// secure field never rewrites, so its selection never reaches the writer or the history.
    static func mode(for context: TakeContext, rawShortcutHeld: Bool) -> TakeMode {
        if rawShortcutHeld { return .raw }
        if context.focus?.isSecure != true, let selection = context.selection, !selection.isEmpty {
            return .rewrite(selection: selection)
        }
        return .dictate
    }

    /// Whether the raw mode shortcut is down right now: its modifiers in the current flags and
    /// its key in the session's key state.
    static var isRawShortcutHeld: Bool {
        guard let shortcut = KeyboardShortcuts.getShortcut(for: .rawMode) else { return false }
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.isSuperset(of: shortcut.modifiers) else { return false }
        return CGEventSource.keyState(
            .combinedSessionState, key: CGKeyCode(shortcut.carbonKeyCode))
    }

    /// A phase's name for the log, without the words it holds.
    static func name(of phase: TakePhase) -> String {
        switch phase {
        case .idle: "idle"
        case .armed: "armed"
        case .recording: "recording"
        case .finalizing: "finalizing"
        case .shaping: "shaping"
        case .writing: "writing"
        case .inserting: "inserting"
        case .storing: "storing"
        case .failed(let failure): "failed (\(failure))"
        }
    }

    /// An event's name for the log, without the words it carries.
    static func name(of event: TakeEvent) -> String {
        switch event {
        case .hotkeyDown(_, let mode): "key down as \(name(of: mode))"
        case .hotkeyUp: "key up"
        case .escape: "escape"
        case .transcript: "transcript"
        case .transcriptFinished(let text): "transcript finished, \(text.count) characters"
        case .shaped(let text): "shaped, \(text.count) characters"
        case .writerToken: "writer token"
        case .writerFinished(let text): "writer finished, \(text.count) characters"
        case .inserted(let receipt): receipt == nil ? "inserted" : "inserted with a receipt"
        case .stored: "stored"
        case .failed(let failure): "failed (\(failure))"
        }
    }

    /// Whether `event` comes many times a second while a take stays in its phase.
    private static func streams(_ event: TakeEvent) -> Bool {
        switch event {
        case .transcript, .writerToken: true
        default: false
        }
    }

    private static func name(of mode: TakeMode) -> String {
        switch mode {
        case .dictate: "dictate"
        case .raw: "raw"
        case .rewrite: "rewrite"
        }
    }

    // MARK: Events

    /// An event from the hotkey, for the current take.
    private func handle(_ event: TakeEvent) {
        guard let currentID else { return }
        handle(event, take: currentID)
    }

    /// Feeds one event to its take's machine, mirrors the new phase into the preview and the
    /// menu bar when it is the current take, and performs the effects in order. An event for a
    /// take that is over is dropped.
    private func handle(_ event: TakeEvent, take id: UUID) {
        guard let before = sessions[id]?.machine.phase else {
            logger.notice(
                "take \(id, privacy: .public) is over, \(Self.name(of: event), privacy: .public) dropped"
            )
            return
        }
        guard let effects = sessions[id]?.machine.handle(event) else { return }
        // Every step a take takes, but the words and tokens that stream in while it stays put.
        let after = sessions[id]?.machine.phase ?? .idle
        if Self.name(of: before) != Self.name(of: after) || !Self.streams(event) {
            logger.notice(
                "take \(id, privacy: .public) \(Self.name(of: event), privacy: .public): \(Self.name(of: before), privacy: .public) to \(Self.name(of: after), privacy: .public)\(id == self.currentID ? "" : ", in the background", privacy: .public)"
            )
        }
        if id == currentID {
            // The decoder's lock ends with its take's recording, however that ends. Ended later,
            // as the take was dropped, it could meet the lock of the next toggle press instead.
            if sessions[id]?.isLocked == true, Self.records(before), !Self.records(after) {
                endLock()
            }
            reflect(event)
        }
        guard !effects.isEmpty else { return }
        Task { await perform(effects, take: id) }
    }

    /// Whether a take in `phase` is still recording, as a locked one is until it stops.
    private static func records(_ phase: TakePhase) -> Bool {
        switch phase {
        case .armed, .recording: true
        default: false
        }
    }

    /// Mirrors the machine's phase into the preview and the menu bar. A failure is shown by
    /// `perform(.cancelAll)` once the take's tasks are stopped, not here.
    private func reflect(_ event: TakeEvent) {
        let text = session?.machine.previewText ?? (committed: "", volatile: "")
        switch phase {
        case .idle:
            // Escape hides at once. Nothing heard and a stored take leave the preview to its own
            // hold, which hides it after the brand time.
            if event == .escape {
                preview.phase = .idle
            } else if case .transcriptFinished = event {
                preview.phase = .nothingHeard
            }
            activity = .idle
        case .armed:
            preview.phase = .armed
            activity = .listening
        case .recording:
            // Dictionary words show as they will be pasted, from the first time they are heard.
            let dictionary = session?.dictionary
            preview.setTranscript(
                committed: dictionary?.correct(text.committed) ?? text.committed,
                volatile: dictionary?.correct(text.volatile) ?? text.volatile)
            preview.phase = .listening
            activity = .listening
        case .finalizing:
            // The volatile tail stays on screen and firms; the final transcript follows.
            preview.phase = .finalizing
            activity = .writing
        case .shaping(_, _, let heard):
            let transcript = session?.dictionary?.correct(heard) ?? heard
            preview.setTranscript(committed: transcript, volatile: "")
            preview.phase = .finalizing
            activity = .writing
        case .writing(_, _, _, let partial):
            // Until the writer's first token the transcript stays; its tokens settle in over it.
            if case .writerToken = event {
                preview.write(partial, isFinal: false)
            }
            preview.phase = .writing
            activity = .writing
        case .inserting(_, let mode, let inserted):
            if case .failed(.writerTimedOut) = event {
                if let currentID { sessions[currentID]?.writerTimedOut = true }
                preview.replaceText(with: inserted)
            } else if mode == .raw {
                preview.setTranscript(committed: inserted, volatile: "")
            } else {
                preview.write(inserted, isFinal: true)
            }
            preview.phase = .writing
            activity = .writing
        case .storing:
            preview.phase = .delivered(
                session?.delivery ?? .pasted, writerTimedOut: session?.writerTimedOut == true)
            activity = .writing
        case .failed:
            break
        }
    }

    private func perform(_ effects: [TakeEffect], take id: UUID) async {
        for effect in effects {
            // The take may have been cancelled meanwhile, as a lock does right after cancelling
            // its first tap's take: its effects are dropped.
            guard let session = sessions[id] else { return }
            switch effect {
            case .showPreview:
                // reflect() set the armed phase; the model applies the 150 ms delay itself.
                break
            case .hidePreview:
                // A terminal state keeps the panel for its hold and hides it itself; a take
                // finishing in the background has no panel.
                if id == currentID, preview.phase.hold == nil {
                    preview.phase = .idle
                }
                // Nothing heard ends the take here; a stored take has already been finished.
                if case .idle = session.machine.phase {
                    finishSession(take: id)
                }
            case .startCapture:
                startCapture(take: id)
            case .startRecognition(let words):
                startRecognition(vocabulary: words, take: id)
            case .stopCapture:
                await stopCapture(take: id)
            case .finishRecognition:
                await finishRecognition(take: id)
            case .shape(let transcript, let mode):
                await shape(transcript, mode: mode, take: id)
            case .write(let shaped, let context, let mode):
                startWriting(shaped: shaped, context: context, mode: mode, take: id)
            case .insert(let text, let context):
                await insert(text, context: context, take: id)
            case .store(let text, let raw, let context, let receipt):
                await store(text: text, raw: raw, context: context, receipt: receipt, take: id)
            case .cancelAll:
                let shown = id == currentID
                cancelSession(take: id)
                if case .failed(let failure) = session.machine.phase {
                    if shown {
                        show(failure)
                    } else {
                        logger.error(
                            "take \(id, privacy: .public) failed in the background: \(failure)")
                        activity = .error(failure.description)
                    }
                }
            }
        }
    }

    // MARK: Capture

    private func startCapture(take id: UUID) {
        guard let session = sessions[id] else { return }
        let device = AudioDevices.pick(priority: settings.microphonePriority)
        preview.deviceName = device?.name ?? ""
        let pump = AudioPump(
            takeID: id, recognizer: recognizer,
            audioURL: settings.saveAudio ? session.audioURL : nil, pressedAt: session.pressedAt
        ) { [weak self] buckets in
            guard let self, sessions[id] != nil else { return }
            let heights = buckets.map(Brand.Panel.tracePoint(rms:))
            if id == currentID {
                preview.push(heights)
            }
            sessions[id]?.levels.append(contentsOf: heights.map(LevelHistory.storedLevel))
        }
        let microphone = session.turns.capture.previous
        let pressedAt = session.pressedAt
        // What the ready microphone heard before a muting press is the video that was playing.
        let preRoll = !session.mutedOthers
        // The microphone opens off the main actor: a task there first waited for the preview
        // and the menu bar to redraw for the press, about 20 ms of the 70 the microphone took
        // to run.
        let opening = Task.detached(priority: .userInitiated) {
            [capture] () -> Result<AsyncStream<CapturedBuffer>, any Error>? in
            // The take before may still be letting go of the microphone.
            await microphone?.value
            guard !Task.isCancelled else { return nil }
            do {
                return .success(
                    try await capture.start(device: device, pressed: pressedAt, preRoll: preRoll))
            } catch {
                return .failure(error)
            }
        }
        let starting = Task<AsyncStream<CapturedBuffer>?, Never> { [logger] in
            do {
                let stream: AsyncStream<CapturedBuffer>
                switch await opening.value {
                case nil: return nil
                case .success(let opened): stream = opened
                case .failure(let error):
                    stream = try await retryCapture(after: error, on: device, take: id)
                }
                logger.notice(
                    "take \(id, privacy: .public) capture running \((ContinuousClock.now - session.pressedAt).milliseconds, privacy: .public) ms after the press"
                )
                return stream
            } catch {
                logger.error("take \(id, privacy: .public) capture failed to start: \(error)")
                handle(.failed(.captureFailed(String(describing: error))), take: id)
                return nil
            }
        }
        sessions[id]?.captureOpening = opening
        sessions[id]?.captureStart = starting
        sessions[id]?.captureTask = Task { [capture, logger] in
            guard let stream = await starting.value else { return nil }
            // The live recognizer gets every buffer from the first: the stream holds them while
            // it starts, which waits for the take before to finish with it.
            let recognizing = sessions[id]?.recognitionStart
            let audio = await pump.run(
                stream, after: recognizing.map { start in Task { _ = await start.value } })
            if let failure = await capture.failure {
                logger.error("take \(id, privacy: .public) capture ended: \(failure)")
                handle(.failed(.captureFailed(failure.description)), take: id)
            }
            return audio
        }
    }

    /// Retries a capture that failed to start on `device`. A pinned microphone that refuses
    /// (the iPhone's Continuity microphone is listed as an input but will not start the engine)
    /// gets one retry on the system default, whose name the hint then shows; any other failure,
    /// and a second one, is thrown.
    private func retryCapture(
        after error: any Error, on device: AudioDevice?, take id: UUID
    ) async throws -> AsyncStream<CapturedBuffer> {
        // A take cancelled meanwhile needs no second try.
        let pinned = CaptureRetry.isPinned(device)
        guard CaptureRetry.fallsBackToDefault(after: error, pinned: pinned), sessions[id] != nil
        else { throw error }
        logger.notice(
            "take \(id, privacy: .public) could not start \(device?.name ?? "", privacy: .private), trying the default input: \(error)"
        )
        preview.deviceName = AudioDevices.inputs().first(where: \.isDefault)?.name ?? ""
        return try await capture.start(device: nil)
    }

    private func stopCapture(take id: UUID) async {
        guard sessions[id] != nil else { return }
        sessions[id]?.releasedAt = .now
        sessions[id]?.releasedClock = keyTime(of: .up)
        sessions[id]?.lockLimit?.cancel()
        startDeadline(take: id)
        // The recognizer begins its last work now, beside the tail capture still hears. Only
        // once this take's own session is up: before that the recognizer holds the take before.
        if let start = sessions[id]?.recognitionStart {
            Task { [recognizer] in
                if await start.value != nil { await recognizer.released() }
            }
        }
        await releaseCapture(take: id)?.value
        logRelease("capture stopped", take: id)
        // Drain what the tap already handed over, so the recognizer sees every buffer and the
        // recording is closed before the store needs it.
        _ = await sessions[id]?.captureTask?.value
        logRelease("audio complete", take: id)
    }

    /// Logs how long after the release a take reached `step`, so a slow release shows which
    /// step held it.
    private func logRelease(_ step: String, take id: UUID) {
        guard let released = sessions[id]?.releasedClock else { return }
        logger.notice(
            "take \(id, privacy: .public) \(step, privacy: .public) \((ContinuousClock.now - released).milliseconds, privacy: .public) ms after the release"
        )
    }

    /// Stops the take's capture once, whether its release or a cancel gets there first, keeps
    /// what it ran on for the store, and lets the next take in line have the microphone. A
    /// start still under way finishes first, since the engine ignores a stop that races its
    /// start; a take that never started capture has nothing to stop.
    private func releaseCapture(take id: UUID) -> Task<Void, Never>? {
        guard let session = sessions[id] else { return nil }
        if let stop = session.captureStop { return stop }
        let done = session.turns.capture.done
        let starting = session.captureStart
        let mutedOthers = session.mutedOthers
        let stop = Task { [capture, otherAudio] in
            if let starting, await starting.value != nil {
                let summary = await capture.stop()
                sessions[id]?.microphone = summary
            }
            // After the tail, so the take never hears the other audio come back.
            if mutedOthers { otherAudio.unmute() }
            done.finish()
            // A take that opened a microphone of its own hands it back to the ready one, which
            // stays open a while for the next take.
            openMicrophoneWindow()
        }
        sessions[id]?.captureStop = stop
        return stop
    }

    // MARK: Recognition

    private func startRecognition(vocabulary words: [String], take id: UUID) {
        guard let session = sessions[id] else { return }
        let locale = session.locale
        sessions[id]?.words = words
        let recognizerFree = session.turns.recognizer.previous
        let start = Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never> {
            [recognizer, logger] in
            // The take before may still be finishing its live session.
            await recognizerFree?.value
            guard sessions[id] != nil else { return nil }
            do {
                return try await recognizer.start(locale: locale, vocabulary: words)
            } catch RecognitionError.modelsPreparing {
                // The models are loading or compiling: the take is refused now, with a caption
                // saying so, rather than held open until they are ready.
                logger.notice("take \(id, privacy: .public) refused, the models are preparing")
                handle(.failed(.enginePreparing), take: id)
                return nil
            } catch {
                logger.error("take \(id, privacy: .public) recognition failed to start: \(error)")
                handle(.failed(.recognitionFailed(String(describing: error))), take: id)
                return nil
            }
        }
        sessions[id]?.recognitionStart = start
        sessions[id]?.recognitionTask = Task { [logger] in
            guard let updates = await start.value else { return }
            do {
                for try await update in updates {
                    sessions[id]?.liveSoFar = update.text
                    handle(
                        .transcript(committed: update.committed, volatile: update.volatile),
                        take: id)
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error("take \(id, privacy: .public) recognition failed: \(error)")
                handle(.failed(.recognitionFailed(String(describing: error))), take: id)
            }
        }
    }

    /// Ends the take's live session and settles its transcript.
    private func finishRecognition(take id: UUID) async {
        guard let session = sessions[id], session.recognizerEnd == nil,
            let start = session.recognitionStart
        else { return }
        let done = session.turns.recognizer.done
        // A very short tap releases before the analyzer is up; wait for it either way.
        let finishing = Task { [recognizer] () -> Result<String, any Error>? in
            guard await start.value != nil else { return nil }
            do {
                let text = try await recognizer.finish()
                // Read before anyone sees the text, while the next take still waits its turn.
                // Awaited into a local first: `sessions[id]?.flag = await ...` holds the session's
                // entry open across the await, and an update landing meanwhile is then written
                // over with a stale copy whose heard words were already freed, a crash when the
                // take ends.
                let fromFallback = await recognizer.lastFinishUsedFallback
                sessions[id]?.liveFromFallback = fromFallback
                return .success(text)
            } catch {
                return .failure(error)
            }
        }
        sessions[id]?.recognizerEnd = Task {
            if case .success = await finishing.value {
                logRelease("live transcript finished", take: id)
            }
            // A take dropped before its finish returned had its live session cancelled, and
            // that cancel lets the next take through once the engine has put the session away.
            // The abandoned finish returns as the cancel begins, with the session still open.
            guard sessions[id] != nil else { return }
            sessions[id]?.liveEnded = true
            done.finish()
        }
        guard let result = await liveFinish(take: id, finishing: finishing), sessions[id] != nil
        else { return }
        switch result {
        case .success(let text):
            handle(.transcriptFinished(text), take: id)
        case .failure(let error):
            logger.error("take \(id, privacy: .public) recognition did not finish: \(error)")
            handle(.failed(.recognitionFailed(String(describing: error))), take: id)
        }
    }

    /// How long a take with no voice in it waits for the live recognizer's finish before it ends
    /// with nothing heard. A finish takes 0.3 to 1.2 s; one stuck behind a model compile took 20 s
    /// with the pill on Writing (2026-10-04).
    static let quietLiveBudget: Duration = .milliseconds(1500)
    /// How long a take waits for the live recognizer's finish before it settles on the words heard
    /// so far. A take with a voice but no words yet waits on, so no speech is lost, until
    /// `liveLimit`.
    static let liveBudget: Duration = .seconds(8)
    /// The longest any take waits for the live recognizer's finish; past it the take fails and
    /// says so. A finish takes a second or two on a loaded engine; a longer one is stuck.
    static let liveLimit: Duration = .seconds(20)

    /// The live recognizer's finish, or, when it is slow, what the take settles on without it:
    /// nothing for a take with no voice in it, the words so far for one with words. Nil when the
    /// take ended meanwhile or the recognizer never started. The finish keeps running either way
    /// and the next take waits for it.
    private func liveFinish(
        take id: UUID, finishing: Task<Result<String, any Error>?, Never>
    ) async -> Result<String, any Error>? {
        let samples = await sessions[id]?.captureTask?.value?.samples ?? []
        let quiet =
            AudioLevel.loudestWindow(of: samples, sampleRate: CaptureStream.format.sampleRate)
            < AudioLevel.speechFloor
        // The budgets count on the injected clock; the poll for the finish is on real time,
        // since what it waits for is the recognizer's real work.
        let elapsed = clock.stopwatch()
        while let session = sessions[id], !session.liveEnded {
            let waited = elapsed()
            if quiet, waited >= liveBudgets.quiet {
                logRelease("ends with nothing heard, the live recognizer is slow", take: id)
                return .success("")
            }
            if waited >= liveBudgets.words, !session.liveSoFar.isEmpty {
                logRelease(
                    "settles on the live words so far, the live recognizer is slow", take: id)
                return .success(session.liveSoFar)
            }
            if waited >= liveBudgets.limit {
                logRelease("fails, the live recognizer did not finish", take: id)
                return .failure(
                    RecognitionError.analyzerFailed("no finish in \(liveBudgets.limit)"))
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard sessions[id] != nil else { return nil }
        return await finishing.value
    }

    // MARK: Shaping and writing

    /// Puts the dictionary words into the transcript, then shapes it. The dictionary goes first
    /// so a replacement can still override what it wrote, and in every mode, raw included: it
    /// stands in for the bias the engine never had, so it is part of hearing the take. The
    /// stored raw transcript stays as the engine heard it. The take keeps where each part of
    /// the text came from, for learning from a fix to it and for counting which rules fired.
    private func shape(_ transcript: String, mode: TakeMode, take id: UUID) async {
        await sessions[id]?.screenRead?.value
        let words = vocabulary.vocabulary
        let shaper = Shaper(replacements: words.replacements, snippets: words.snippets)
        var dictionary = sessions[id]?.dictionary
        if let plain = dictionary, let screen = sessions[id]?.screen, !screen.isEmpty {
            let withScreen = DictionaryMatcher(
                words: words.words, replacements: learning.matcherReplacements(words),
                screen: screen)
            logScreenWords(
                before: plain.correct(transcript), after: withScreen.correct(transcript), take: id)
            dictionary = withScreen
        }
        let shaped = shaper.shapedWithProvenance(transcript, mode: mode, dictionary: dictionary)
        sessions[id]?.shaped = shaped
        handle(.shaped(shaped.text), take: id)
    }

    // MARK: Screen words

    /// Reads the words in the front window off the main thread and adds them to the take's
    /// dictionary for this take only. Nothing read is kept past the take.
    private func readScreen(take id: UUID) {
        let reader = windowReader
        let started = ContinuousClock.now
        sessions[id]?.screenRead = Task { [weak self] in
            let screen = await Self.screenWords(reader)
            guard let self, sessions[id] != nil else { return }
            sessions[id]?.screen = screen
            logger.notice(
                "take \(id, privacy: .public) read \(screen.names.count, privacy: .public) screen words in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms"
            )
        }
    }

    /// The words worth writing from the front window's text.
    @concurrent
    private static func screenWords(_ reader: any AccessibilityReading) async -> ScreenWords {
        guard let app = reader.frontmostApp() else { return ScreenWords() }
        return ScreenWords(text: reader.windowText(pid: app.pid))
    }

    /// Logs what the screen words changed in the take, the text corrected without them and with
    /// them, so a wrong change can be traced: the text in Awaaz Dev, which logs field text for
    /// learning too, only how many words changed in Awaaz, which keeps what is said private.
    private func logScreenWords(before: String, after: String, take id: UUID) {
        let words = { (text: String) in text.split(whereSeparator: \.isWhitespace) }
        let (old, new) = (words(before), words(after))
        let changed =
            old.count == new.count
            ? zip(old, new).filter { $0 != $1 }.count : max(old.count, new.count)
        guard changed > 0 else { return }
        if AppFlavor.current == .dev {
            logger.notice(
                "take \(id, privacy: .public) screen words changed \(changed, privacy: .public): before [\(before, privacy: .public)] after [\(after, privacy: .public)]"
            )
        } else {
            logger.notice(
                "take \(id, privacy: .public) screen words changed \(changed, privacy: .public) words"
            )
        }
    }

    private func startWriting(shaped: String, context: TakeContext, mode: TakeMode, take id: UUID) {
        guard let session = sessions[id] else { return }
        var context = context
        // Text copied during the take is context the writer may need, unless it was copied
        // beside a secure field.
        if context.focus?.isSecure != true {
            context.clipboard = clipboard.changed(since: session.clipboardMark)
        }
        let request = WriteRequest(
            shaped: shaped, mode: mode,
            profile: profiles.resolver.profile(for: context.appBundleID),
            context: context, vocabulary: vocabulary.vocabulary.words)
        let interval = Signposts.takes.beginInterval("writing")
        sessions[id]?.writerTimeout = Task { [logger, clock] in
            try? await clock.sleep(for: Self.writerBudget)
            guard !Task.isCancelled else { return }
            logger.error(
                "take \(id, privacy: .public) writer timed out after \(Self.writerBudget)")
            sessions[id]?.writerTask?.cancel()
            Signposts.takes.endInterval("writing", interval)
            handle(.failed(.writerTimedOut), take: id)
        }
        sessions[id]?.writerTask = Task { [writer, logger] in
            var text = ""
            do {
                for try await token in writer.write(request) {
                    text += token
                    handle(.writerToken(token), take: id)
                }
                sessions[id]?.writerTimeout?.cancel()
                Signposts.takes.endInterval("writing", interval)
                handle(.writerFinished(text), take: id)
            } catch is CancellationError {
                return
            } catch {
                // A failing writer is treated like a stuck one: the shaped text goes in as it is.
                logger.error("take \(id, privacy: .public) writer failed: \(error)")
                sessions[id]?.writerTimeout?.cancel()
                Signposts.takes.endInterval("writing", interval)
                handle(.failed(.writerTimedOut), take: id)
            }
        }
    }

    // MARK: Insertion and storage

    /// Pastes the take's text once every take started before it has inserted, so takes land in
    /// the order they were said.
    private func insert(_ text: String, context: TakeContext, take id: UUID) async {
        guard let turn = sessions[id]?.turns.insert else { return }
        logRelease("ready to insert", take: id)
        await turn.previous?.value
        guard sessions[id] != nil else { return }
        defer { turn.done.finish() }
        // A take said while another was carried joins it: both go where this one lands, the
        // carried words first.
        var text = text
        var joined: [UUID] = []
        if carrier.isCarrying, let carried {
            text = carried.text + " " + text
            joined = carried.takes
            endCarry()
        }
        guard pastes else {
            logger.notice("take \(id, privacy: .public) not inserted: pasting is off")
            sessions[id]?.delivery = .held
            handle(.inserted(nil), take: id)
            return
        }
        var now = focus.snapshot()
        var decision = InsertionPolicy.decide(now: now)
        var landed: Landing?
        let front = frontApp()
        // Nothing focused, or nothing that takes text: the field under the pointer, then the
        // app's usual box, each only once the app's focus is seen to move into it.
        if case .clipboardOnly = decision, let front {
            switch await land(in: front) {
            case .landed(let landing, let snapshot):
                now = snapshot
                decision = InsertionPolicy.decide(now: snapshot)
                landed = landing
            case .secure:
                decision = .refuse(reason: "The text field found is a password field.")
            case .nothing:
                break
            }
        }
        switch decision {
        case .paste:
            var refreshed = context
            refreshed.focus = now
            // The person may have clicked into another app while holding the key: the receipt
            // names the app the text goes to, which undo and the field watcher check against.
            if let front {
                refreshed.appBundleID = front.bundleID
                refreshed.appName = front.name
            }
            do {
                let pasted = PastedText.of(
                    text, mode: sessions[id]?.mode ?? .dictate, around: focus.surroundings())
                let receipt = try paster.paste(pasted, context: refreshed)
                lastReceipt = receipt
                latestPaste = id
                // A paste that took carried takes along is not this take's text alone, so fixes
                // to it teach nothing.
                if joined.isEmpty {
                    watch(receipt, text: text, take: id)
                }
                if id == currentID {
                    preview.dispatchTarget = now?.insertionPoint
                }
                rememberBox(in: front)
                if let landed {
                    sessions[id]?.delivery = .landed(landed)
                }
                markDelivered(joined, receipt: receipt, landing: landed)
                logger.info("take \(id, privacy: .public) inserted \(text.count) characters")
                logRelease("pasted", take: id)
                handle(.inserted(receipt), take: id)
                return
            } catch PasteFailure.pasteboardRejected {
                // The paster put the old clipboard back, so the text is not on it.
                logger.error(
                    "take \(id, privacy: .public) paste failed, the pasteboard refused the text")
                sessions[id]?.delivery = .rejected
                handle(.inserted(nil), take: id)
                return
            } catch {
                logger.error(
                    "take \(id, privacy: .public) paste failed, the text stays on the clipboard: \(error)"
                )
            }
        case .clipboardOnly(let reason):
            logger.notice(
                "take \(id, privacy: .public) copied to the clipboard: \(reason, privacy: .public)")
            do {
                try paster.copy(text)
                if settings.carriesToClick {
                    carry(text, mode: sessions[id]?.mode ?? .dictate, takes: joined + [id])
                    sessions[id]?.delivery = .carried
                    handle(.inserted(nil), take: id)
                    return
                }
            } catch {
                // The paster put the old clipboard back, so the text is not on it.
                logger.error("take \(id, privacy: .public) copy to the clipboard failed: \(error)")
                sessions[id]?.delivery = .rejected
                handle(.inserted(nil), take: id)
                return
            }
        case .refuse(let reason):
            // Whatever was said into a password field stays off the clipboard too.
            logger.notice("take \(id, privacy: .public) not inserted: \(reason, privacy: .public)")
            sessions[id]?.delivery = .refused
            handle(.inserted(nil), take: id)
            return
        }
        sessions[id]?.delivery = .clipboard
        handle(.inserted(nil), take: id)
    }

    // MARK: Landing with nothing focused

    /// What looking for a field with nothing focused found.
    private enum Found {
        /// A field that now has the focus, and how it was found.
        case landed(Landing, FocusSnapshot)
        /// A password field: nothing is pasted or copied.
        case secure
        case nothing
    }

    /// How many times, `landingSettle` apart, the focus is read after asking for it to move.
    static let landingChecks = 4

    /// Looks for a field in the app in front with nothing focused: the one under the pointer,
    /// then the app's usual box. A field counts once the app's focus is seen in an editable
    /// element after asking it to move.
    private func land(in front: FrontApp) async -> Found {
        var tries: [(Landing, @Sendable () -> LandingField?)] = []
        if settings.landsWherePointed, let point = pointer() {
            if ownWindowCovers(point) {
                logger.notice("landing: pointed: the pointer is on awaaz's own window")
            } else {
                tries.append((.pointed, { [landing] in landing.field(at: point, in: front.pid) }))
            }
        }
        if settings.remembersBoxes, let memory = await memoryKey(for: front) {
            let prints = boxes.trusted(for: memory.key)
            if !prints.isEmpty {
                tries.append(
                    (
                        .remembered(app: memory.name),
                        { [landing] in landing.field(matching: prints, in: front.pid) }
                    ))
            }
        }
        if tries.isEmpty {
            logger.notice("landing: no way to try (switches off, or no box learned for this app)")
        }
        for (way, find) in tries {
            // Accessibility answers at the app's pace; the main thread keeps the pill and keys.
            guard let field = await Task.detached(operation: find).value else {
                logger.notice("landing: \(way.caption, privacy: .public): no box found")
                continue
            }
            if field.isSecure { return .secure }
            guard landing.focus(field) else {
                logger.notice(
                    "landing: \(way.caption, privacy: .public): the app refused the focus request")
                continue
            }
            // A web view can take a few frames to move its focus.
            var now: FocusSnapshot?
            for _ in 0..<Self.landingChecks {
                try? await Task.sleep(for: landingSettle)
                now = focus.snapshot()
                if let now, now.pid == front.pid, now.isEditable {
                    logger.info("landed with nothing focused: \(way.caption, privacy: .public)")
                    return .landed(way, now)
                }
            }
            logger.notice(
                "landing: \(way.caption, privacy: .public): asked to focus \(field.print.role, privacy: .public), the focus stayed on \(now?.role ?? "nothing", privacy: .public)"
            )
        }
        return .nothing
    }

    /// Remembers the box a paste just went into, for landing later takes in this app, or on
    /// this site in a browser.
    private func rememberBox(in front: FrontApp?) {
        guard settings.remembersBoxes, let front else { return }
        let landing = landing
        let boxes = boxes
        Task {
            guard let memory = await memoryKey(for: front) else { return }
            // Read off the main thread, as the paste's app answers at its own pace.
            guard let print = await Task.detached(operation: { landing.focusedPrint() }).value
            else { return }
            boxes.record(print, app: memory.key, name: memory.name)
        }
    }

    /// What the app's boxes are remembered under: the app, or in a browser, the app and the
    /// site in its front window, so Slack in Arc is not ChatGPT in Arc. A browser page that
    /// reports no site is not remembered at all.
    private func memoryKey(for front: FrontApp) async -> (key: String, name: String)? {
        guard let bundleID = front.bundleID else { return nil }
        let appName = front.name ?? "the app"
        guard BoxesModel.isBrowser(bundleID) else { return (bundleID, appName) }
        let landing = landing
        let pid = front.pid
        guard let host = await Task.detached(operation: { landing.site(in: pid) }).value else {
            return nil
        }
        return (BoxesModel.key(bundleID: bundleID, site: host), BoxesModel.siteName(host))
    }

    /// Carries a take that found nowhere to land: the next click into a text field pastes it
    /// there, and the take's receipt is stored so it stops being a miss.
    private func carry(_ text: String, mode: TakeMode, takes: [UUID]) {
        carried = (text, takes)
        outline.start()
        carrier.start(
            settle: landingSettle,
            attempt: { [weak self] point, isCurrent in
                await self?.drop(text, mode: mode, takes: takes, at: point, isCurrent: isCurrent)
                    ?? false
            },
            missed: { [weak self] in
                guard let self, self.preview.phase.isCarrying else { return }
                self.logger.notice("carried take not dropped: the click found no text box")
                self.preview.phase = .carryMissed
            },
            ended: { [weak self] ending in
                guard let self else { return }
                self.carried = nil
                self.outline.stop()
                guard self.preview.phase.isCarrying else { return }
                // A paste by hand put the words where the person wanted them; the card goes.
                self.preview.phase = ending == .pastedByHand ? .idle : .leftOnClipboard
            })
    }

    /// Ends the carry quietly; the text stays on the clipboard.
    private func endCarry() {
        carrier.cancel()
        carried = nil
        outline.stop()
        if preview.phase.isCarrying {
            preview.phase = .leftOnClipboard
        }
    }

    /// Starts a paused carry's clock again once no take is running: the take said over it
    /// ended without inserting, so did not join it.
    private func resumeCarryIfIdle() {
        // The pill moved on to the take said over the carry; it says so again.
        if sessions.isEmpty, carrier.resume() {
            preview.showAlone(.carrying)
        }
    }

    /// Stores the receipt, and how it landed, on takes that went out with another take's paste
    /// or a click's drop, so they stop being misses; a take still running gets them at its own
    /// store.
    private func markDelivered(_ takes: [UUID], receipt: Receipt, landing: Landing?) {
        var stored = false
        for id in takes {
            if sessions[id] != nil {
                sessions[id]?.delivery = landing.map(Delivery.landed) ?? .pasted
                sessions[id]?.latePaste = (receipt, landing)
                continue
            }
            do {
                try store?.update(id: id, receipt: receipt, landing: landing)
                stored = true
            } catch {
                logger.error("take \(id, privacy: .public) receipt not stored: \(error)")
            }
        }
        if stored { history.reload() }
    }

    /// Pastes a carried take into the field a click at `point` just focused; false while the
    /// click was on no text field, left the focus elsewhere, or selected text there, and false
    /// when `isCurrent` says a newer click or a new carry came while the click was checked.
    private func drop(
        _ text: String, mode: TakeMode, takes: [UUID], at point: CGPoint,
        isCurrent: @MainActor () -> Bool
    ) async
        -> Bool
    {
        // A click on awaaz's own window drops nothing, and is never hit tested (`OwnWindows`).
        guard !ownWindowCovers(point) else { return false }
        let landing = landing
        let clickedIn = await Task.detached { landing.clickFocusedField(at: point) }.value
        guard clickedIn else {
            logger.notice("carried take not dropped: the click was not into a text field")
            return false
        }
        // The check above awaited; a click made or a take carried since then has the last word.
        // Nothing below awaits, so the answer holds through the paste.
        guard isCurrent() else { return false }
        let now = focus.snapshot()
        guard case .paste = InsertionPolicy.decide(now: now) else {
            logger.notice(
                "carried take not dropped: the focus is on \(now?.role ?? "nothing", privacy: .public)"
            )
            return false
        }
        let front = frontApp()
        var target = context.snapshot(clipboardSince: nil)
        target.focus = now
        do {
            let receipt = try paster.paste(
                PastedText.of(text, mode: mode, around: focus.surroundings()), context: target)
            lastReceipt = receipt
            latestPaste = takes.last
            carried = nil
            outline.stop()
            rememberBox(in: front)
            let dropped = Landing.dropped(app: front?.name ?? "the app")
            markDelivered(takes, receipt: receipt, landing: dropped)
            if preview.phase.isCarrying {
                preview.dispatchTarget = now?.insertionPoint
                preview.phase = .landed(dropped)
            }
            logger.info("carried take dropped, \(text.count) characters")
            return true
        } catch {
            logger.error("carried take drop failed: \(error)")
            return false
        }
    }

    /// What the live recognizer last showed, kept when the whole-take pass heard the take
    /// otherwise: the preview showed these words, with the dictionary put back, and the paste
    /// came from `raw`. Nil when the two agree or nothing was shown live.
    static func liveText(_ live: String, raw: String) -> String? {
        let live = live.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !live.isEmpty, live != raw.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return nil }
        return live
    }

    private func store(
        text: String, raw: String, context: TakeContext, receipt: Receipt?, take id: UUID
    ) async {
        guard let session = sessions[id] else { return }
        let audio = await session.captureTask?.value?.recording
        guard let session = sessions[id] else { return }
        let duration =
            audio?.duration ?? (session.releasedAt ?? .now).timeIntervalSince(context.startedAt)
        let record = TakeRecord(
            id: id, startedAt: context.startedAt, durationMs: Int((duration * 1000).rounded()),
            rawText: raw, finalText: text, mode: session.mode,
            appBundleID: context.appBundleID, appName: context.appName,
            windowTitle: context.windowTitle, receipt: receipt ?? session.latePaste?.receipt,
            levels: session.levels,
            liveText: Self.liveText(session.liveSoFar, raw: raw),
            microphone: session.microphone?.device.name,
            microphoneTransport: session.microphone?.device.transport.rawValue,
            bridgedMs: session.microphone?.bridged?.milliseconds,
            // For the Takes line that traces a word to the rule that wrote it.
            dictionaryChanges: session.shaped?.dictionaryChanges ?? [],
            landing: session.latePaste?.landing ?? session.delivery.landing)
        guard let store else {
            logger.error("take \(id, privacy: .public) not saved: the history store is not open")
            handle(.failed(.storeFailed("the history store is not open")), take: id)
            return
        }
        do {
            try await Self.save(record, audio: audio?.url, to: store)
            logger.info("take \(id, privacy: .public) stored, \(record.durationMs) ms of audio")
            // A drop that came while the save ran is not in the saved record.
            if let late = sessions[id]?.latePaste, record.receipt == nil {
                try? store.update(id: id, receipt: late.receipt, landing: late.landing)
            }
            history.reload()
            if let shaped = session.shaped {
                learning.recordFirings(in: shaped)
            }
            // The take may have been cancelled while the save ran (a stuck take dropped).
            if sessions[id] != nil {
                handle(.stored, take: id)
                finishSession(take: id)
            }
            stored?(id)
        } catch {
            logger.error("take \(id, privacy: .public) store failed: \(error)")
            handle(.failed(.storeFailed(String(describing: error))), take: id)
        }
    }

    /// Hands a paste to learning from fixes, with what it needs to know of the take.
    private func watch(_ receipt: Receipt, text: String, take id: UUID) {
        guard let session = sessions[id], let shaped = session.shaped else { return }
        let rewritten: Bool =
            if case .rewrite = session.mode { true } else { false }
        learning.pasted(
            receipt, take: id,
            FixLearning.PastedTake(
                shaped: shaped, locale: session.locale,
                fromFallback: session.liveFromFallback,
                fromWritingMode: rewritten || text != shaped.text))
    }

    @concurrent
    private nonisolated static func save(
        _ record: TakeRecord, audio: URL?, to store: TakeStore
    )
        async throws
    {
        try store.save(record, audio: audio)
    }

    // MARK: Session end

    /// Stops whatever the take has running and forgets it, letting every take waiting behind it
    /// through. Never touches the preview: a failure is shown after this, and Escape hides the
    /// panel through the machine's hidePreview. The microphone and the live recognizer are
    /// stopped only if the take still holds them, never under a newer take.
    private func cancelSession(take id: UUID) {
        guard let session = sessions[id] else { return }
        logger.notice(
            "take \(id, privacy: .public) cancelled while \(Self.name(of: session.machine.phase), privacy: .public)"
        )
        session.recognitionTask?.cancel()
        session.writerTask?.cancel()
        session.writerTimeout?.cancel()
        session.captureTask?.cancel()
        session.captureOpening?.cancel()
        session.lockLimit?.cancel()
        session.deadline?.cancel()
        let captureStop = releaseCapture(take: id)
        // A live finish still in flight is abandoned, not awaited: a take dropped behind a slow
        // finish once held the recognizer, and so the next press, until that finish returned.
        let recognizerEnd =
            session.liveEnded
            ? session.recognizerEnd ?? cancelRecognizer(of: session)
            : cancelRecognizer(of: session)
        sessions[id] = nil
        if currentID == id { currentID = nil }
        resumeCarryIfIdle()
        Signposts.takes.endInterval("take", session.interval)
        let turns = session.turns
        let captureTask = session.captureTask
        let url = session.audioURL
        Task {
            await captureStop?.value
            await recognizerEnd.value
            turns.finishAll()
            _ = await captureTask?.value
            Self.remove(url)
        }
    }

    /// Drops the take if it is still running `releaseDeadline` after its release, with a caption
    /// saying so, and lets the next take have the microphone and the recognizer. A take once
    /// stayed on Writing for six minutes behind a model compile (2026-10-20) and was dropped
    /// only when the next press found it; now it ends on its own.
    private func startDeadline(take id: UUID) {
        guard let session = sessions[id], session.deadline == nil else { return }
        sessions[id]?.deadline = Task { [releaseDeadline, logger, clock] in
            try? await clock.sleep(for: releaseDeadline)
            guard !Task.isCancelled, let session = sessions[id] else { return }
            logger.error(
                "take \(id, privacy: .public) did not end \(releaseDeadline.seconds, format: .fixed(precision: 0), privacy: .public) s after its release while \(Self.name(of: session.machine.phase), privacy: .public), dropping it"
            )
            handle(.failed(.stuck), take: id)
        }
    }

    /// Cancels the take's live session once it has started, so a recognizer still starting does
    /// not stay open into the next take.
    private func cancelRecognizer(of session: Session) -> Task<Void, Never> {
        let start = session.recognitionStart
        let done = session.turns.recognizer.done
        return Task { [recognizer] in
            if let start, await start.value != nil {
                await recognizer.cancel()
            }
            done.finish()
        }
    }

    private func finishSession(take id: UUID) {
        guard let session = sessions[id] else { return }
        // Every take that muted stops its capture first, which unmutes; one that somehow did
        // not must not leave the Mac silent.
        if session.mutedOthers, session.captureStop == nil { otherAudio.unmute() }
        session.lockLimit?.cancel()
        session.deadline?.cancel()
        sessions[id] = nil
        if currentID == id { currentID = nil }
        resumeCarryIfIdle()
        let turns = session.turns
        turns.capture.done.finish()
        turns.insert.done.finish()
        // A take that settled without its slow live finish still holds the recognizer: the
        // finish is abandoned, as cancelSession does, and the next take waits only for that. A
        // press right after a quiet tap once started over the finish and failed.
        let recognizerEnd =
            session.liveEnded
            ? session.recognizerEnd ?? cancelRecognizer(of: session)
            : cancelRecognizer(of: session)
        Task {
            await recognizerEnd.value
            turns.recognizer.done.finish()
        }
        Signposts.takes.endInterval("take", session.interval)
        Self.remove(session.audioURL)
    }

    private static func remove(_ url: URL?) {
        guard let url, FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: Failures

    private func show(_ failure: TakeFailure) {
        preview.phase = .error(Self.caption(for: failure))
        activity = .error(failure.description)
        errorReset?.cancel()
        errorReset = Task { [clock] in
            try? await clock.sleep(for: Brand.Timing.errorHold)
            guard !Task.isCancelled, case .error = activity else { return }
            activity = .idle
        }
    }

    /// The preview caption per failure.
    private static func caption(for failure: TakeFailure) -> String {
        switch failure {
        case .captureFailed: "Microphone unavailable. Check the microphone in Settings."
        case .recognitionFailed: "Recognition failed. Try again."
        case .writerTimedOut: "Inserted the raw transcript. The writer timed out."
        case .noEditableTarget: "No text field was focused."
        case .storeFailed: "Could not save the take."
        case .enginePreparing: "Preparing the English model. Try again in a moment."
        case .stuck: "The take did not finish. Try again."
        }
    }
}
