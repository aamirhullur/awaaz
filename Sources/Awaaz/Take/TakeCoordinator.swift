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

import enum AwaazMeetings.CallApps
import enum AwaazRemote.TranscribeFailure

// ADR 0001 D12
@Observable
final class TakeCoordinator {
    enum Activity: Equatable {
        case idle
        case listening
        case writing
        case error(String)
    }

    // ADR 0013 D80
    struct Parts {
        var capture: any AudioCapturing = MicrophoneCapture()
        var recognizer: any SpeechRecognizing = AppleSpeechRecognizer()
        // ADR 0001 D71
        var pieces: (any PieceHearing)?
        var focus: any FocusReading = AccessibilityFocusReader()
        var accessibility: any AccessibilityReading = SystemAccessibility()
        var pasteboard: any PasteboardReading = GeneralPasteboardReader()
        // ADR 0009 D71
        var paster: (any OwnWriteObserving) -> Paster = { Paster(writes: $0) }
        var undoer: (any OwnWriteObserving) -> Undoer = { Undoer(writes: $0) }
        var fieldEditor: any FieldEditing = AccessibilityFieldEditor()
        var watcher:
            (PersonKeys, @escaping @MainActor @Sendable (FieldWatchResult) -> Void) ->
                any FieldWatching = { FieldWatcher(keys: $0, onResult: $1) }
        var spellChecker: any SpellChecking = SystemSpellChecker()
        var defaults: UserDefaults = .standard
        var rawShortcutHeld: @MainActor () -> Bool = { TakeCoordinator.isRawShortcutHeld }
        var liveBudgets = (
            quiet: TakeCoordinator.quietLiveBudget, words: TakeCoordinator.liveBudget,
            limit: TakeCoordinator.liveLimit
        )
        var releaseDeadline = TakeCoordinator.stuckAfter
        var focusReturn: any FocusReturning = PreviousAppFocus()
        var otherAudio: any OtherAudioMuting = OtherAudioMuter()
        var landing: any LandingFinding = AccessibilityLandingFinder()
        var frontApp: @MainActor () -> FrontApp? = { FrontApp.now() }
        // ADR 0005 D22
        var pointer: @MainActor () -> CGPoint? = { CGEvent(source: nil)?.location }
        var ownWindowCovers: @MainActor (CGPoint) -> Bool = { OwnWindows.cover($0) }
        // ADR 0006 D46
        var pressGivesWay: @MainActor () -> Bool = { OwnWindows.pressGivesWay() }
        var frontChanges: @MainActor () -> AsyncStream<Void> = { FrontChanges.stream() }
        // ADR 0013 D416
        var notePressRead: @MainActor (String) -> Void = { _ in }
        var carryEvents: @MainActor () -> any CarryEvents = { GlobalCarryEvents() }
        var carryOutline: @MainActor () -> any CarryOutlining = { CarryOutline() }
        var landingSettle: Duration = .milliseconds(80)
        var carryDuration: Duration = PreviewPhase.carryDuration
        // ADR 0013 D81
        var clock: any Clock<Duration> = ContinuousClock()
        // ADR 0019 D12
        var cutter: (any WordCutting)?
        var hotkey: @MainActor (Hotkey, PersonKeys) -> (any HotkeyWatching)? = {
            AXIsProcessTrusted() ? HotkeyMonitor(hotkey: $0, keys: $1) : nil
        }
        // ADR 0011 D143
        var save: @Sendable (TakeRecord, URL?, TakeStore) async throws -> Void = {
            let (record, audio, store) = ($0, $1, $2)
            // ADR 0012 D75
            try await store.onQueue { try $0.save(record, audio: audio) }
        }
    }

    // ADR 0001 D14
    private struct Turns {
        // ADR 0001 D15
        let capture: Turn
        // ADR 0001 D16
        let recognizer: Turn
        // ADR 0001 D17
        let insert: Turn
    }

    // ADR 0001 D79
    private struct CaptureRun {
        // ADR 0003 D7
        var opening: Task<AsyncStream<CapturedBuffer>?, any Error>?
        var start: Task<AsyncStream<CapturedBuffer>?, Never>?
        var task: Task<TakeAudio?, Never>?
        // ADR 0001 D20
        var stop: Task<Void, Never>?
        var microphone: CaptureSummary?
    }

    // ADR 0001 D79
    private struct RecognitionRun {
        var start: Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never>?
        var task: Task<Void, Never>?
        // ADR 0001 D21
        var end: Task<Void, Never>?
        // ADR 0002 D15
        var liveSoFar = ""
        var liveFromFallback = false
        // ADR 0002 D192
        var heardWords: [HeardWord]?
        var liveEnded = false
        var liveChanged: AsyncStream<Void>.Continuation?
    }

    // ADR 0001 D79
    private final class Session {
        // ADR 0006 D49
        enum Job {
            case lockLimit
            case deadline
            // ADR 0006 D6
            case screenRead
            // ADR 0006 D46
            case pressRead
        }

        let id: UUID
        let interval = Signposts.takes.beginInterval("take")
        let pressedAt: ContinuousClock.Instant
        let isLocked: Bool
        let locale: Locale
        // ADR 0008 D10
        let dictionary: DictionaryMatcher?
        let audioURL: URL?
        // ADR 0003 D6
        let mutedOthers: OutputRoute?
        let turns: Turns
        var mode: TakeMode
        var machine: TakeMachine
        var isOver = false
        // ADR 0006 D5
        var screen = ScreenWords()
        // ADR 0001 D82
        var lapse = PreviewPhase.Lapse()
        var released: (at: Date, clock: ContinuousClock.Instant)?
        var capture = CaptureRun()
        var recognition = RecognitionRun()
        var jobs: [Job: Task<Void, Never>] = [:]
        var shaped: ShapedText?
        var delivery = Delivery.pasted
        // ADR 0001 D18
        var latePaste: (receipt: Receipt, landing: Landing?)?
        // ADR 0001 D19
        var levels: [UInt8] = []

        init(
            pressedAt: ContinuousClock.Instant, isLocked: Bool, mode: TakeMode, locale: Locale,
            dictionary: DictionaryMatcher?, storeDirectory: URL?, mutedOthers: OutputRoute?,
            turns: Turns, machine: TakeMachine
        ) {
            let id = UUID()
            self.id = id
            self.pressedAt = pressedAt
            self.isLocked = isLocked
            self.mode = mode
            self.locale = locale
            self.dictionary = dictionary
            self.mutedOthers = mutedOthers
            self.turns = turns
            self.machine = machine
            audioURL = storeDirectory.map {
                StoreOpener.scratchDirectory(in: $0).appending(path: "\(id.uuidString).m4a")
            }
        }
    }

    // ADR 0001 D22
    static let stuckAfter: Duration = liveLimit + .seconds(30)
    static let lockLimit: Duration = .seconds(10 * 60)
    // ADR 0019 D12
    static let cutBudget: Duration = .milliseconds(150)
    // ADR 0002 D21
    static let quietLiveBudget: Duration = .milliseconds(1500)
    // ADR 0002 D22
    static let liveBudget: Duration = .seconds(8)
    // ADR 0002 D23
    static let liveLimit: Duration = .seconds(20)
    // ADR 0003 D8
    static let microphoneReadyFor: Duration = .seconds(300)
    static let landingChecks = 4
    // ADR 0006 D46
    static let keysBackLimit: Duration = .seconds(2)

    enum LockStart: Equatable {
        // ADR 0001 D23
        case start
        // ADR 0001 D24
        case replaceTapTake
        case ignore
    }

    static func lockStart(inFlight: Bool, inFlightIsTapTake: Bool, isPaused: Bool) -> LockStart {
        if isPaused { return .ignore }
        return inFlight && inFlightIsTapTake ? .replaceTapTake : .start
    }

    static func isStuck(releasedAt: Date?, now: Date) -> Bool {
        guard let releasedAt else { return false }
        return now.timeIntervalSince(releasedAt) > stuckAfter.seconds
    }

    // ADR 0001 D73
    enum Dictation: Equatable {
        case began(ContinuousClock.Instant)
        case ended(ContinuousClock.Instant)
    }

    private(set) var activity: Activity = .idle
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
            if !oldValue.mutesOtherAudio { startMutingOtherAudio() }
        }
    }
    // ADR 0001 D25
    var isPaused = false {
        didSet {
            if isPaused != oldValue { keepMicrophoneReady() }
        }
    }
    // ADR 0004 D17
    var tapToggles = false {
        didSet {
            decoder.toggles = tapToggles
            tapTake = nil
        }
    }
    // ADR 0007 D25
    var store: TakeStore? {
        didSet {
            learning.store = store
            boxes.store = store
        }
    }
    // ADR 0007 D26
    @ObservationIgnored var stored: ((UUID) -> Void)?
    var hasTakeInFlight: Bool { !sessions.isEmpty }
    // ADR 0017 D51
    var takesHeard: Int {
        sessions.count { $0.capture.stop == nil }
    }
    // ADR 0013 D390
    var takePhases: [String] {
        sessions.map { Self.name(of: $0.machine.phase) }
    }
    private(set) var lastReceipt: Receipt?
    var canUndo: Bool { lastReceipt != nil }
    // ADR 0009 D72
    @ObservationIgnored private var latestPaste: UUID?
    // ADR 0001 D26
    var pastes = true

    private let preview: PreviewModel
    private let history: HistoryModel
    private let vocabulary: VocabularyModel
    private let parts: Parts
    private let keys = PersonKeys()
    private let paster: Paster
    private let undoer: Undoer
    private let context: ContextCapture
    private let carrier: Carrier
    private let outline: any CarryOutlining
    private let logger = Logger.app
    // ADR 0001 D80
    let line: RecognizerLine
    let boxes: BoxesModel
    let learning: FixLearning
    // ADR 0001 D27
    @ObservationIgnored private var sessions: [Session] = [] {
        didSet { line.takesHold = !sessions.isEmpty }
    }
    @ObservationIgnored private var current: Session?
    @ObservationIgnored private var tapTake: UUID?
    // ADR 0001 D28
    @ObservationIgnored private var captureLine: Task<Void, Never>?
    @ObservationIgnored private var insertLine: Task<Void, Never>?
    // ADR 0001 D73
    @ObservationIgnored var dictating: ((Dictation) -> Void)?
    // ADR 0003 D223
    @ObservationIgnored var meetingApp: String?
    @ObservationIgnored private var hotkey: (any HotkeyWatching)?
    @ObservationIgnored private var hotkeyTask: Task<Void, Never>?
    // ADR 0004 D18
    @ObservationIgnored private var decoder = HotkeyDecoder()
    @ObservationIgnored private var pressSeen: ContinuousClock.Instant?
    @ObservationIgnored private var releaseSeen: ContinuousClock.Instant?
    // ADR 0004 D19
    @ObservationIgnored private var edgesRead = 0
    @ObservationIgnored private var microphoneWatch: Task<Void, Never>?
    @ObservationIgnored private var microphoneWindow: Task<Void, Never>?
    @ObservationIgnored private var carried: (text: String, takes: [UUID])?
    var carryCheck: Task<Void, Never>? { carrier.currentCheck }
    @ObservationIgnored private(set) var boxLearning: Task<Void, Never>?
    @ObservationIgnored private var errorReset: Task<Void, Never>?
    @ObservationIgnored private var undoing: UUID?

    init(
        preview: PreviewModel, history: HistoryModel, vocabulary: VocabularyModel,
        settings: Settings, parts: Parts = Parts()
    ) {
        self.preview = preview
        self.history = history
        self.vocabulary = vocabulary
        self.settings = settings
        self.parts = parts
        line = RecognizerLine(
            recognizer: parts.recognizer, pieces: parts.pieces, clock: parts.clock,
            releaseDeadline: parts.releaseDeadline)
        let writes = OwnWriteRelay()
        paster = parts.paster(writes)
        undoer = parts.undoer(writes)
        boxes = BoxesModel(defaults: parts.defaults)
        carrier = Carrier(events: parts.carryEvents(), duration: parts.carryDuration)
        outline = parts.carryOutline()
        learning = FixLearning(
            preview: preview, vocabulary: vocabulary, writes: writes, paster: paster,
            undoer: undoer, keys: keys, parts: parts)
        let focus = parts.focus
        context = ContextCapture(
            focus: { focus.snapshot(locatingCaret: false) }, reader: parts.accessibility,
            clipboard: ClipboardWatcher(pasteboard: parts.pasteboard))
        learning.isOn = settings.learnFromFixes
        learning.isTakeRunning = { [weak self] in self?.hasTakeInFlight ?? false }
        learning.latestPaste = { [weak self] in self?.latestPaste }
        learning.outcomesChanged = { [weak history] in history?.reload() }
        preview.wentIdle = { [weak learning] in learning?.showWhenFree() }
        history.pasteAgainAction = { [weak self] id in
            await self?.pasteAgain(take: id) ?? .failed("awaaz is not ready to paste")
        }
        preview.carryDone = { [weak self] in self?.carrier.finish() }
    }

    private var phase: TakePhase {
        current?.machine.phase ?? .idle
    }

    // ADR 0001 D75
    func hear(
        audio: Int32, locale: Locale, shaped: Bool,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async -> Result<FileFeed.Heard, TranscribeFailure> {
        let heard = await line.hear(
            audio: audio, locale: locale, vocabulary: vocabulary.vocabulary.words,
            updates: updates)
        guard shaped else { return heard }
        return heard.map {
            FileFeed.Heard(
                text: textRules.remote($0.text, locale: locale), duration: $0.duration)
        }
    }

    // ADR 0008 D141
    var textRules: TextRules {
        learning.textRules(vocabulary.vocabulary)
    }

    var isHotkeyActive: Bool {
        hotkey?.isActive ?? false
    }

    func startMutingOtherAudio() {
        if settings.mutesOtherAudio { parts.otherAudio.prepare() }
    }

    func startMicrophoneReadiness() {
        guard microphoneWatch == nil else { return }
        microphoneWatch = Task { [weak self] in
            for await _ in AudioDevices().changes() {
                guard let self else { return }
                keepMicrophoneReady()
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let closing: [(center: NotificationCenter, name: Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (
                DistributedNotificationCenter.default(),
                Notification.Name("com.apple.screenIsLocked")
            ),
        ]
        for (center, name) in closing {
            _ = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.closeMicrophoneWindow() }
            }
        }
    }

    private func openMicrophoneWindow() {
        microphoneWindow?.cancel()
        microphoneWindow = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: Self.microphoneReadyFor)
            guard !Task.isCancelled else { return }
            self?.closeMicrophoneWindow()
        }
        keepMicrophoneReady()
    }

    private func closeMicrophoneWindow() {
        guard let microphoneWindow else { return }
        microphoneWindow.cancel()
        self.microphoneWindow = nil
        keepMicrophoneReady()
    }

    // ADR 0003 D9
    private func keepMicrophoneReady() {
        guard microphoneWatch != nil else { return }
        let device =
            settings.keepsMicrophoneReadyAfterTakes && microphoneWindow != nil && !isPaused
            ? AudioDevices.pick(priority: settings.microphonePriority) : nil
        // ADR 0012 D65
        Task.detached(priority: .userInitiated) { [capture = parts.capture] in
            await capture.keepReady(on: device)
        }
    }

    func startHotkey() {
        stopHotkey()
        guard let monitor = parts.hotkey(settings.hotkey, keys) else {
            logger.notice("hotkey monitor waiting for the Accessibility grant")
            return
        }
        hotkey = monitor
        let edges = monitor.edges()
        edgesRead = 0
        // ADR 0004 D20
        watchKeys()
        hotkeyTask = Task { [weak self] in
            for await edge in edges {
                // ADR 0004 D21
                guard let self, !Task.isCancelled else { return }
                keyEdge(edge)
            }
            guard !Task.isCancelled, let self else { return }
            logger.notice("hotkey monitor stopped delivering events")
        }
    }

    func stopHotkey() {
        hotkeyTask?.cancel()
        hotkeyTask = nil
        hotkey?.stop()
        hotkey = nil
        if let event = decoder.forgetPress() { hotkeyEvent(event) }
    }

    func startUndoShortcut() {
        KeyboardShortcuts.onKeyDown(for: .undoLastTake) { [weak self] in
            Task.immediate { await self?.undoLastTake() }
        }
    }

    // ADR 0001 D29
    func undoLastTake() async {
        let undo = UUID()
        undoing = undo
        if await learning.undoKeyPressed() { return }
        // ADR 0001 D78
        let isOnItsWay = sessions.contains {
            switch $0.machine.phase {
            case .armed, .recording, .finalizing, .shaping, .inserting: !$0.machine.isCancelled
            case .storing, .idle, .failed: false
            }
        }
        guard !isOnItsWay else {
            logger.notice("undo refused: a take is still on its way to its field")
            preview.showAlone(.error(PreviewPhase.undoWaitsCaption))
            return
        }
        let receipt = lastReceipt
        lastReceipt = nil
        let outcome = await undoer.undo(receipt)
        if case .refused(let reason) = outcome {
            logger.notice("undo refused: \(reason, privacy: .public)")
        }
        // ADR 0005 D253
        if undoing == undo { preview.showAlone(PreviewPhase.afterUndo(outcome)) }
    }

    func startCopyShortcut() {
        KeyboardShortcuts.onKeyDown(for: .copyLastTake) { [weak self] in
            self?.copyLastTake()
        }
    }

    // ADR 0005 D23
    func copyLastTake() {
        var shown = PreviewPhase.copied
        if let text = history.rows.first?.finalText, !text.isEmpty {
            do {
                try paster.copyAsText(text)
            } catch {
                // ADR 0005 D24
                logger.error("copying the last take failed: \(error)")
                shown = .error(PreviewPhase.notCopiedCaption)
            }
        } else {
            shown = .error(PreviewPhase.nothingToCopyCaption)
        }
        if sessions.isEmpty { preview.showAlone(shown) }
    }

    // ADR 0005 D25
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
        guard sessions.isEmpty, pastes, await parts.focusReturn.returnFocus() else {
            return pasteAgainCopy(text, take: id, focusReturned: false)
        }
        let front = parts.frontApp()
        let read = await readTarget(in: front, locatingCaret: false)
        // ADR 0008 D155
        var fitted = record.mode == .dictate ? SpokenLists.onOneLine(text) : text
        var opensLine = false
        if fitted != text, await keepsLineBreaks(read.context.focus, of: front) {
            fitted = text
            opensLine = SpokenLists.opensWithMark(text)
        }
        // ADR 0001 D30
        // ADR 0005 D254
        guard sessions.isEmpty, parts.frontApp()?.pid == front?.pid else {
            return pasteAgainCopy(text, take: id, focusReturned: true)
        }
        switch InsertionPolicy.decide(now: read.context.focus) {
        case .paste:
            do {
                let receipt = try paste(
                    fitted, mode: record.mode, around: read.around, opensLine: opensLine,
                    into: read.context)
                do {
                    try store?.update(id: id, receipt: receipt)
                } catch {
                    logger.error("take \(id, privacy: .public) receipt not stored: \(error)")
                }
                history.reload()
                return shown(.pasted)
            } catch PasteFailure.pasteboardRejected {
                // ADR 0005 D26
                logger.error("take \(id, privacy: .public) not pasted again: pasteboard refused")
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
            return shown(.refused)
        }
    }

    private func pasteAgainCopy(
        _ text: String, take id: UUID, focusReturned: Bool
    ) -> PasteAgainOutcome {
        do {
            try paster.copy(text)
        } catch {
            logger.error("take \(id, privacy: .public) paste again copy failed: \(error)")
            return .failed(PreviewPhase.notCopiedCaption)
        }
        return shown(.copied(focusReturned: focusReturned))
    }

    // ADR 0001 D31
    private func shown(_ outcome: PasteAgainOutcome) -> PasteAgainOutcome {
        if sessions.isEmpty, let pill = outcome.pill { preview.showAlone(pill) }
        return outcome
    }

    private func paste(
        _ text: String, mode: TakeMode, around: CaretSurroundings?, opensLine: Bool = false,
        into target: TakeContext
    ) throws -> Receipt {
        let receipt = try paster.paste(
            PastedText.of(text, mode: mode, around: around, opensLine: opensLine), context: target)
        lastReceipt = receipt
        return receipt
    }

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

    // ADR 0013 D82
    func hotkeyEvent(_ event: HotkeyEvent) {
        logger.notice(
            "hotkey \(String(describing: event), privacy: .public) with the current take \(Self.name(of: self.phase), privacy: .public)\(self.isPaused ? ", paused" : "", privacy: .public)"
        )
        switch event {
        case .down:
            guard !isPaused, !yieldsHotkey else { return }
            // ADR 0001 D32
            carrier.pause()
            tapTake = hotkeyDown()
        case .lock:
            if yieldsHotkey { endLock() } else { lockDown() }
        case .up:
            handle(.hotkeyUp)
        // ADR 0004 D22
        case .escape, .abandon:
            handle(.escape)
        }
    }

    private var yieldsHotkey: Bool {
        let yields = AppFlavor.current.yieldsHotkey(settings.hotkey)
        if yields { logger.notice("hotkey ignored: Awaaz is running on the same key") }
        return yields
    }

    private func watchKeys() {
        hotkey?.watchKeys(decoder.watchesEscape, read: edgesRead)
    }

    private func endLock() {
        decoder.unlock()
        watchKeys()
    }

    // ADR 0001 D33
    private func lockDown() {
        let inFlight: Bool =
            switch phase {
            case .idle, .failed: false
            case .armed, .recording, .finalizing, .shaping, .inserting, .storing: true
            }
        let start = Self.lockStart(
            inFlight: inFlight, inFlightIsTapTake: tapTake != nil && current?.id == tapTake,
            isPaused: isPaused)
        tapTake = nil
        switch start {
        case .ignore: return endLock()
        case .replaceTapTake: handle(.discard)
        case .start: break
        }
        if hotkeyDown(locked: true) == nil {
            endLock()
        }
        // ADR 0001 D34
        carrier.pause()
    }

    // ADR 0004 D23
    private static func keyTime(_ seen: ContinuousClock.Instant?) -> ContinuousClock.Instant {
        let now = ContinuousClock.now
        guard let seen, now - seen < .seconds(1) else { return now }
        return seen
    }

    @discardableResult
    private func hotkeyDown(locked: Bool = false) -> UUID? {
        let pressedAt = Self.keyTime(pressSeen)
        // ADR 0001 D35
        for stuck in sessions where Self.isStuck(releasedAt: stuck.released?.at, now: .now) {
            logger.error(
                "take \(stuck.id, privacy: .public) did not end after its release, dropping it")
            if stuck === current {
                handle(.discard)
            } else {
                end(take: stuck, cancelling: true)
            }
        }
        switch phase {
        case .armed, .recording:
            logger.notice("hotkey down ignored while a take is recording")
            return nil
        case .idle, .failed:
            if let current { end(take: current, cancelling: true) }
        case .finalizing, .shaping, .inserting, .storing:
            break
        }
        if let request = line.handOverRemote() {
            logger.notice("hotkey down cancels remote request \(request, privacy: .public)")
        }
        // ADR 0009 D73
        learning.takeWillStart()
        undoing = nil
        preview.autoHides = true
        // ADR 0006 D46
        let givesWay = parts.pressGivesWay()
        parts.notePressRead("press, gives way: \(givesWay)")
        dictating?(.began(pressedAt))
        parts.notePressRead("press, gave way")
        let captured = givesWay ? TakeContext() : context.snapshot(clipboardSince: nil)
        let rawHeld = parts.rawShortcutHeld()
        let mode = Self.mode(for: captured, rawShortcutHeld: rawHeld)
        let locale = settings.locale ?? .current
        let turns = Turns(
            capture: Turn.join(&captureLine), recognizer: line.join(),
            insert: Turn.join(&insertLine))
        // ADR 0003 D10
        let mutedOthers =
            settings.mutesOtherAudio
            ? parts.otherAudio.muteIfAudible(
                sparing: Set(settings.neverMute.map(\.bundleID)),
                calls: Set(CallApps.calls.keys).union([meetingApp].compactMap(\.self))) : nil
        let take = Session(
            pressedAt: pressedAt, isLocked: locked, mode: mode, locale: locale,
            dictionary: textRules.dictionary(for: locale, expandsSnippets: true),
            storeDirectory: store?.directory, mutedOthers: mutedOthers, turns: turns,
            // ADR 0001 D36
            machine: TakeMachine(vocabulary: vocabulary.vocabulary.words))
        if mutedOthers != nil {
            logger.notice("take \(take.id, privacy: .public) muted other audio")
        }
        if locked {
            take.jobs[.lockLimit] = Task { [weak self, clock = parts.clock] in
                try? await clock.sleep(for: Self.lockLimit)
                guard !Task.isCancelled, let self, take === current else { return }
                logger.notice("take \(take.id, privacy: .public) reached the lock limit, stopping")
                handle(.hotkeyUp, take: take)
            }
        }
        sessions.append(take)
        current = take
        // ADR 0019 D13
        if let cutter = parts.cutter, Shaper.cleans(mode, in: locale), cutter.isInstalled {
            Task { await cutter.prepare() }
        }
        if !givesWay { readScreen(beside: captured, take: take) }
        preview.isRawMode = mode == .raw
        preview.isLocked = locked
        preview.lockHint = settings.hotkey.lockHint
        logger.notice(
            "take \(take.id, privacy: .public) context read in \((ContinuousClock.now - pressedAt).milliseconds, privacy: .public) ms"
        )
        handle(.hotkeyDown(captured, mode), take: take)
        if givesWay { readOnceTheKeysAreBack(take: take, rawShortcutHeld: rawHeld) }
        return take.id
    }

    // ADR 0006 D46
    private func readOnceTheKeysAreBack(take: Session, rawShortcutHeld rawHeld: Bool) {
        let reader = parts.accessibility
        let own = getpid()
        let fronts = parts.frontChanges()
        let context = context
        let landing = parts.landing
        let note = parts.notePressRead
        let started = ContinuousClock.now
        take.jobs[.pressRead] = Task { [weak self] in
            guard let self else { return }
            let front = await settled(hearing: fronts, within: Self.keysBackLimit) {
                reader.frontmostApp().map(\.pid).flatMap { $0 == own ? nil : $0 }
            }
            // ADR 0006 D49
            if readStopped("press read") { return }
            note(
                "front app \(front.map(String.init) ?? "still awaaz"), after \((ContinuousClock.now - started).milliseconds) ms"
            )
            var back: FocusSnapshot?
            if let front {
                let changes = await AccessibilityRequests.ask(front) {
                    landing.focusChanges(in: front)
                }
                back = await settledFocus(
                    in: front, hearing: changes, within: Self.keysBackLimit, locatingCaret: false
                ) { _ in true }
            }
            // ADR 0006 D49
            if readStopped("press read") { return }
            note(
                "keys back: \(back.map { "\($0.pid) \($0.role)" } ?? "no"), after \((ContinuousClock.now - started).milliseconds) ms"
            )
            let captured = await AccessibilityRequests.askFocused(back?.pid) {
                context.snapshot(clipboardSince: nil)
            }
            note(
                "read: app \(captured.appBundleID ?? "none"), window title \(captured.windowTitle == nil ? "none" : "read"), selection \(captured.selection?.count ?? 0) characters, focus \(captured.focus.map { "\($0.pid) \($0.role)" } ?? "none"), take \(take.isOver ? "gone" : Self.name(of: phase))"
            )
            guard !take.isOver else { return }
            take.mode = Self.mode(for: captured, rawShortcutHeld: rawHeld)
            logger.notice(
                "take \(take.id, privacy: .public) read its press once the panel gave way, in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms\(back == nil ? ", the keys not back" : "", privacy: .public)"
            )
            handle(.contextRead(captured, take.mode), take: take)
            // ADR 0006 D49
            if readStopped("screen read") { return }
            readScreen(beside: captured, take: take)
        }
    }

    // ADR 0001 D37
    static func mode(for context: TakeContext, rawShortcutHeld: Bool) -> TakeMode {
        if rawShortcutHeld { return .raw }
        if context.focus?.isSecure != true, let selection = context.selection, !selection.isEmpty {
            return .rewrite(selection: selection)
        }
        return .dictate
    }

    static var isRawShortcutHeld: Bool {
        guard let shortcut = KeyboardShortcuts.getShortcut(for: .rawMode) else { return false }
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return flags.isSuperset(of: shortcut.modifiers)
            && CGEventSource.keyState(
                .combinedSessionState, key: CGKeyCode(shortcut.carbonKeyCode))
    }

    // ADR 0012 D27
    static func name(of phase: TakePhase) -> String {
        switch phase {
        case .idle: "idle"
        case .armed: "armed"
        case .recording: "recording"
        case .finalizing: "finalizing"
        case .shaping: "shaping"
        case .inserting: "inserting"
        case .storing: "storing"
        case .failed(let failure): "failed (\(failure))"
        }
    }

    // ADR 0012 D28
    static func name(of event: TakeEvent) -> String {
        switch event {
        case .hotkeyDown(_, let mode): "key down as \(name(of: mode))"
        case .contextRead(_, let mode): "press read as \(name(of: mode))"
        case .hotkeyUp: "key up"
        case .escape: "escape"
        case .discard: "discard"
        case .transcript: "transcript"
        case .transcriptFinished(let text): "transcript finished, \(text.count) characters"
        case .shaped(let text): "shaped, \(text.count) characters"
        case .laidOut(let text): "list laid out, \(text.count) characters"
        case .inserted(let receipt): receipt == nil ? "inserted" : "inserted with a receipt"
        case .stored: "stored"
        case .captureEnded(_, let heard): "capture ended, \(heard ? "audio" : "nothing") heard"
        case .failed(let failure): "failed (\(failure))"
        }
    }

    private static func name(of mode: TakeMode) -> String {
        switch mode {
        case .dictate: "dictate"
        case .raw: "raw"
        case .rewrite: "rewrite"
        }
    }

    private func handle(_ event: TakeEvent) {
        if let current { handle(event, take: current) }
    }

    private func handle(_ event: TakeEvent, take: Session) {
        guard !take.isOver else {
            logger.notice(
                "take \(take.id, privacy: .public) is over, \(Self.name(of: event), privacy: .public) dropped"
            )
            return
        }
        let before = take.machine.phase
        let effects = take.machine.handle(event)
        let after = take.machine.phase
        let isTranscript = if case .transcript = event { true } else { false }
        if !isTranscript || Self.name(of: before) != Self.name(of: after) {
            logger.notice(
                "take \(take.id, privacy: .public) \(Self.name(of: event), privacy: .public): \(Self.name(of: before), privacy: .public) to \(Self.name(of: after), privacy: .public)\(take === self.current ? "" : ", in the background", privacy: .public)"
            )
        }
        if take === current {
            // ADR 0004 D24
            if take.isLocked, Self.records(before), !Self.records(after) { endLock() }
            if event == .escape, after != .idle {
                letGo(of: take)
            } else {
                reflect(event, of: take)
            }
        }
        guard !effects.isEmpty else { return }
        Task { await perform(effects, take: take) }
    }

    // ADR 0001 D83
    private func letGo(of take: Session) {
        // ADR 0006 D49
        take.jobs[.pressRead]?.cancel()
        take.jobs[.screenRead]?.cancel()
        current = nil
        preview.phase = .idle
        activity = .idle
    }

    private static func records(_ phase: TakePhase) -> Bool {
        switch phase {
        case .armed, .recording: true
        case .idle, .finalizing, .shaping, .inserting, .storing, .failed: false
        }
    }

    // ADR 0001 D38
    private func reflect(_ event: TakeEvent, of take: Session) {
        // ADR 0008 D154
        if case .laidOut = event { return }
        // ADR 0008 D11
        let corrected = { (text: String) in take.dictionary?.correct(text) ?? text }
        let text = take.machine.previewText
        switch take.machine.phase {
        case .idle:
            // ADR 0001 D39
            if event == .escape || event == .discard {
                preview.phase = .idle
            } else if case .transcriptFinished = event {
                preview.phase = .unheard(after: take.lapse)
            }
            activity = .idle
        case .armed:
            preview.phase = .armed
            activity = .listening
        case .recording:
            preview.setTranscript(
                committed: corrected(text.committed), volatile: corrected(text.volatile))
            preview.phase = .listening
            activity = .listening
        case .finalizing:
            // ADR 0001 D40
            preview.phase = .finalizing
            activity = .writing
        case .shaping:
            preview.setTranscript(committed: corrected(text.committed), volatile: "")
            preview.phase = .finalizing
            activity = .writing
        case .inserting(_, let mode, _):
            if mode == .raw {
                preview.setTranscript(committed: text.committed, volatile: "")
            } else {
                preview.write(text.committed, isFinal: true)
            }
            preview.phase = .writing
            activity = .writing
        case .storing:
            preview.phase = .delivered(take.delivery, after: take.lapse)
            activity = .writing
        case .failed:
            break
        }
    }

    private func perform(_ effects: [TakeEffect], take: Session) async {
        for effect in effects {
            // ADR 0001 D42
            guard !take.isOver else { return }
            switch effect {
            // ADR 0001 D43
            case .showPreview:
                break
            case .hidePreview:
                // ADR 0001 D44
                if take === current, preview.phase.hold == nil { preview.phase = .idle }
                // ADR 0001 D45
                if take.machine.phase == .idle { end(take: take, cancelling: false) }
            case .startCapture:
                startCapture(take: take)
            case .startRecognition(let words):
                startRecognition(vocabulary: words, take: take)
            case .stopCapture:
                await stopCapture(take: take)
            case .finishRecognition:
                await finishRecognition(take: take)
            case .shape(let transcript, let mode):
                await shape(transcript, mode: mode, take: take)
            case .insert(let text, let context):
                await insert(text, context: context, take: take)
            case .store(let text, let raw, let context, let receipt):
                await store(text: text, raw: raw, context: context, receipt: receipt, take: take)
            case .cancelAll:
                let shown = take === current
                end(take: take, cancelling: true)
                guard case .failed(let failure) = take.machine.phase else { break }
                activity = .error(failure.description)
                if shown {
                    show(failure)
                } else {
                    logger.error(
                        "take \(take.id, privacy: .public) failed in the background: \(failure)")
                }
            }
        }
    }

    private func startCapture(take: Session) {
        let priority = settings.microphonePriority
        let device = AudioDevices.pick(priority: priority)
        preview.deviceName = device?.name ?? ""
        let pump = AudioPump(
            takeID: take.id, recognizer: parts.recognizer,
            audioURL: settings.saveAudio ? take.audioURL : nil, pressedAt: take.pressedAt
        ) { [weak self] buckets in
            guard let self, !take.isOver else { return }
            let heights = buckets.map(Brand.Panel.tracePoint(rms:))
            if take === current { preview.push(heights) }
            take.levels.append(contentsOf: heights.map(LevelHistory.storedLevel))
        }
        let microphone = take.turns.capture.previous
        let pressedAt = take.pressedAt
        // ADR 0003 D11
        let preRoll = take.mutedOthers != .speakers
        // ADR 0003 D225
        let changed: @Sendable (CaptureChange) -> Void = { [weak self] change in
            Task { @MainActor in self?.captureChanged(change, take: take) }
        }
        // ADR 0003 D12
        let opening = Task.detached(priority: .userInitiated) {
            [capture = parts.capture] () async throws -> AsyncStream<CapturedBuffer>? in
            // ADR 0003 D13
            await microphone?.value
            guard !Task.isCancelled else { return nil }
            return try await capture.start(
                device: device, pressed: pressedAt, preRoll: preRoll, priority: priority,
                changed: changed)
        }
        let starting = Task<AsyncStream<CapturedBuffer>?, Never> {
            do {
                guard let stream = try await opening.value else { return nil }
                logger.notice(
                    "take \(take.id, privacy: .public) capture running \((ContinuousClock.now - pressedAt).milliseconds, privacy: .public) ms after the press"
                )
                return stream
            } catch {
                logger.error(
                    "take \(take.id, privacy: .public) capture failed to start: \(error)")
                handle(.failed(.captureFailed(String(describing: error))), take: take)
                return nil
            }
        }
        take.capture.opening = opening
        take.capture.start = starting
        take.capture.task = Task {
            guard let stream = await starting.value else { return nil }
            // ADR 0001 D46
            let recognizing = take.isOver ? nil : take.recognition.start
            return await pump.run(stream, after: Task { await recognizing?.value != nil })
        }
    }

    // ADR 0003 D225
    private func captureChanged(_ change: CaptureChange, take: Session) {
        switch change {
        case .moved(let device):
            logger.notice("take \(take.id, privacy: .public) is on another microphone")
            if take === current { preview.deviceName = device.name }
        // ADR 0001 D81
        case .ended(let failure, let heard):
            logger.error("take \(take.id, privacy: .public) capture ended: \(failure)")
            if heard, !take.isOver, Self.records(take.machine.phase) {
                take.lapse.endedByItself = true
                // ADR 0004 D88
                if take === current {
                    decoder.endTake()
                    watchKeys()
                }
            }
            handle(.captureEnded(failure.description, heard: heard), take: take)
        }
    }

    private func stopCapture(take: Session) async {
        take.released = (at: .now, clock: Self.keyTime(releaseSeen))
        take.jobs[.lockLimit]?.cancel()
        // ADR 0001 D57
        let deadline = parts.releaseDeadline
        take.jobs[.deadline] = Task { [clock = parts.clock] in
            try? await clock.sleep(for: deadline)
            guard !Task.isCancelled, !take.isOver else { return }
            logger.error(
                "take \(take.id, privacy: .public) did not end \(deadline.seconds, format: .fixed(precision: 0), privacy: .public) s after its release while \(Self.name(of: take.machine.phase), privacy: .public), dropping it"
            )
            handle(.failed(.stuck), take: take)
        }
        // ADR 0002 D16
        if let start = take.recognition.start {
            Task { [recognizer = parts.recognizer] in
                if await start.value != nil { await recognizer.released() }
            }
        }
        await releaseCapture(take: take).value
        logRelease("capture stopped", take: take)
        // ADR 0001 D47
        _ = await take.capture.task?.value
        logRelease("audio complete", take: take)
    }

    private func logRelease(_ step: String, take: Session) {
        guard !take.isOver, let released = take.released?.clock else { return }
        logger.notice(
            "take \(take.id, privacy: .public) \(step, privacy: .public) \((ContinuousClock.now - released).milliseconds, privacy: .public) ms after the release"
        )
    }

    // ADR 0003 D16
    private func releaseCapture(take: Session) -> Task<Void, Never> {
        if let stop = take.capture.stop { return stop }
        let stop = Task { [capture = parts.capture, otherAudio = parts.otherAudio] in
            if let starting = take.capture.start, await starting.value != nil {
                let summary = await capture.stop()
                take.capture.microphone = summary
                // ADR 0001 D82
                take.lapse.missedWords = summary?.missedWords == true
            }
            // ADR 0003 D17
            if take.mutedOthers != nil { otherAudio.unmute() }
            dictating?(.ended(.now))
            take.turns.capture.done.finish()
            // ADR 0003 D18
            openMicrophoneWindow()
        }
        take.capture.stop = stop
        return stop
    }

    private func startRecognition(vocabulary words: [String], take: Session) {
        let start = Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never> {
            [recognizer = parts.recognizer] in
            // ADR 0002 D17
            let free = await line.recognizerFree(after: take.turns.recognizer.previous)
            guard !take.isOver else { return nil }
            // ADR 0001 D76
            guard free else {
                handle(.failed(.recognizerStuck), take: take)
                return nil
            }
            do {
                return try await recognizer.start(locale: take.locale, vocabulary: words)
            } catch RecognitionError.modelsPreparing {
                // ADR 0002 D18
                handle(.failed(.enginePreparing), take: take)
            } catch {
                recognitionFailed(error, take: take)
            }
            return nil
        }
        take.recognition.start = start
        take.recognition.task = Task {
            guard let updates = await start.value else { return }
            do {
                for try await update in updates {
                    take.recognition.liveSoFar = update.text
                    take.recognition.liveChanged?.yield()
                    handle(
                        .transcript(committed: update.committed, volatile: update.volatile),
                        take: take)
                }
            } catch is CancellationError {
                return
            } catch {
                recognitionFailed(error, take: take)
            }
        }
    }

    private func recognitionFailed(_ error: any Error, take: Session) {
        logger.error("take \(take.id, privacy: .public) recognition failed: \(error)")
        handle(.failed(.recognitionFailed(String(describing: error))), take: take)
    }

    private func finishRecognition(take: Session) async {
        guard let start = take.recognition.start else { return }
        let recognizer = parts.recognizer
        // ADR 0002 D19
        let finishing = Task { () -> Result<String, any Error>? in
            guard await start.value != nil else { return nil }
            do {
                let text = try await recognizer.finish()
                // ADR 0001 D48
                let fromFallback = await recognizer.lastFinishUsedFallback
                take.recognition.liveFromFallback = fromFallback
                // ADR 0002 D192
                let heard = await recognizer.lastFinishWords
                take.recognition.heardWords = heard
                return .success(text)
            } catch {
                return .failure(error)
            }
        }
        take.recognition.end = Task {
            if case .success = await finishing.value {
                logRelease("live transcript finished", take: take)
            }
            // ADR 0002 D20
            guard !take.isOver else { return }
            take.recognition.liveEnded = true
            take.recognition.liveChanged?.yield()
            // ADR 0002 D194
            await recognizer.untilPutAway()
            take.turns.recognizer.done.finish()
        }
        guard let result = await liveFinish(take: take, finishing: finishing), !take.isOver
        else { return }
        // ADR 0006 D46
        if let pressRead = take.jobs[.pressRead] {
            parts.notePressRead("transcript waits for the read")
            await pressRead.value
        }
        guard !take.isOver else { return }
        switch result {
        case .success(let text): handle(.transcriptFinished(text), take: take)
        case .failure(let error): recognitionFailed(error, take: take)
        }
    }

    // ADR 0002 D24
    private func liveFinish(
        take: Session, finishing: Task<Result<String, any Error>?, Never>
    ) async -> Result<String, any Error>? {
        let samples = await take.capture.task?.value?.samples ?? []
        let quiet =
            AudioLevel.loudestWindow(of: samples, sampleRate: CaptureStream.format.sampleRate)
            < AudioLevel.speechFloor
        guard !take.isOver else { return nil }
        let (changes, changed) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        take.recognition.liveChanged = changed
        // ADR 0002 D178
        changed.yield()
        let limits = parts.liveBudgets
        let budgets = [quiet ? limits.quiet : nil, limits.words, limits.limit]
        let elapsed = parts.clock.stopwatch()
        let settled = await withDiscardingTaskGroup { group in
            for case let budget? in budgets {
                group.addTask { [clock = parts.clock] in
                    try? await clock.sleep(for: budget)
                    changed.yield()
                }
            }
            let settled = await settle(take: take, quiet: quiet, elapsed: elapsed, on: changes)
            group.cancelAll()
            return settled
        }
        take.recognition.liveChanged = nil
        if let settled { return settled }
        guard !take.isOver else { return nil }
        return await finishing.value
    }

    private func settle(
        take: Session, quiet: Bool, elapsed: () -> Duration, on changes: AsyncStream<Void>
    ) async -> Result<String, any Error>? {
        let limits = parts.liveBudgets
        for await _ in changes {
            guard !take.isOver, !take.recognition.liveEnded else { return nil }
            let waited = elapsed()
            if quiet, waited >= limits.quiet {
                logRelease("ends with nothing heard, the live recognizer is slow", take: take)
                return .success("")
            }
            if waited >= limits.words, !take.recognition.liveSoFar.isEmpty {
                logRelease(
                    "settles on the live words so far, the live recognizer is slow", take: take)
                return .success(take.recognition.liveSoFar)
            }
            if waited >= limits.limit {
                return .failure(RecognitionError.analyzerFailed("no finish in \(limits.limit)"))
            }
        }
        return nil
    }

    // ADR 0008 D12
    private func shape(_ transcript: String, mode: TakeMode, take: Session) async {
        await take.jobs[.screenRead]?.value
        guard !take.isOver else { return }
        let rules = textRules
        var dictionary = take.dictionary
        if let plain = dictionary, !take.screen.isEmpty,
            let withScreen = rules.dictionary(
                for: take.locale, screen: take.screen, expandsSnippets: true)
        {
            logScreenWords(
                before: plain.correct(transcript), after: withScreen.correct(transcript),
                take: take)
            dictionary = withScreen
        }
        var cleaned = Shaper.cleaned(transcript, mode: mode, locale: take.locale)
        // ADR 0019 D12
        if let cutter = parts.cutter, Shaper.cleans(mode, in: take.locale), cutter.isInstalled {
            let started = ContinuousClock.now
            let answer = await cutter.cut(cleaned, by: started + Self.cutBudget)
            let removed = cleaned.text.count - answer.text.text.count
            logger.notice(
                "take \(take.id, privacy: .public) cut \(removed) characters in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms, \(answer.fallback?.rawValue ?? "ran", privacy: .public)"
            )
            cleaned = answer.text
        }
        guard !take.isOver else { return }
        let shaped = rules.take(cleaned: cleaned, mode: mode, dictionary: dictionary)
        take.shaped = shaped
        handle(.shaped(shaped.text), take: take)
    }

    // ADR 0006 D49
    private func readStopped(_ read: String) -> Bool {
        guard Task.isCancelled else { return false }
        parts.notePressRead("\(read) stopped, the take is over")
        return true
    }

    // ADR 0006 D8
    private func readScreen(beside captured: TakeContext, take: Session) {
        // ADR 0006 D7
        guard settings.usesScreenWords, take.dictionary != nil, captured.focus?.isSecure != true
        else { return }
        let reader = parts.accessibility
        let started = ContinuousClock.now
        take.jobs[.screenRead] = Task { [weak self] in
            // ADR 0006 D49
            if self?.readStopped("screen read") ?? true { return }
            // ADR 0012 D65
            let screen = await Blocking.run { () -> ScreenWords in
                guard let app = reader.frontmostApp() else { return ScreenWords() }
                return ScreenWords(text: reader.windowText(pid: app.pid))
            }
            guard let self, !take.isOver else { return }
            take.screen = screen
            logger.notice(
                "take \(take.id, privacy: .public) read \(screen.names.count, privacy: .public) screen words in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms"
            )
        }
    }

    // ADR 0017 D25
    func windowWords(pid: pid_t) async -> ScreenWords {
        let reader = parts.accessibility
        // ADR 0012 D65
        return await Blocking.run { () -> ScreenWords in
            EverydayWords.load()
            return ScreenWords(text: reader.windowText(pid: pid))
        }
    }

    // ADR 0006 D9
    private func logScreenWords(before: String, after: String, take: Session) {
        let changed = TextRules.changedWords(before, after)
        guard changed > 0 else { return }
        if AppFlavor.current == .dev {
            logger.notice(
                "take \(take.id, privacy: .public) screen words changed \(changed, privacy: .public): before [\(before, privacy: .public)] after [\(after, privacy: .public)]"
            )
        } else {
            logger.notice(
                "take \(take.id, privacy: .public) screen words changed \(changed, privacy: .public) words"
            )
        }
    }

    // ADR 0001 D49
    private func insert(_ said: String, context: TakeContext, take: Session) async {
        logRelease("ready to insert", take: take)
        await take.turns.insert.previous?.value
        if insertIsOver(take: take) { return }
        defer { take.turns.insert.done.finish() }
        guard pastes else {
            take.delivery = .held
            return handle(.inserted(nil), take: take)
        }
        let front = parts.frontApp()
        let focus = parts.focus
        // ADR 0005 D254
        var now = await AccessibilityRequests.askFocused(front?.pid) {
            focus.snapshot(locatingCaret: true)
        }
        if insertIsOver(take: take) { return }
        var decision = InsertionPolicy.decide(now: now)
        var landed: Landing?
        // ADR 0005 D27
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
        var around: CaretSurroundings?
        var list: ShapedText?
        if case .paste = decision {
            around = await AccessibilityRequests.askFocused(front?.pid) { focus.surroundings() }
            list = await spokenList(take: take, in: now, of: front)
            // ADR 0005 D254
            if let front, parts.frontApp()?.pid != front.pid {
                decision = .clipboardOnly(
                    reason: "The app in front changed while its field was read.")
            }
        }
        if insertIsOver(take: take) { return }
        // ADR 0001 D50
        var text = said
        var joined: [UUID] = []
        if let carried {
            text = carried.text + " " + text
            joined = carried.takes
            endCarry()
        }
        var receipt: Receipt?
        switch decision {
        case .paste:
            var target = context
            target.focus = now
            // ADR 0005 D28
            if let front {
                target.appBundleID = front.bundleID
                target.appName = front.name
            }
            // ADR 0008 D154
            var opensLine = false
            if joined.isEmpty, let list {
                text = list.text
                opensLine = SpokenLists.opensWithMark(text)
                take.shaped = list
                handle(.laidOut(text), take: take)
            }
            do {
                let pasted = try paste(
                    text, mode: take.mode, around: around, opensLine: opensLine, into: target)
                receipt = pasted
                latestPaste = take.id
                // ADR 0009 D74
                if joined.isEmpty { watch(pasted, text: text, take: take) }
                if take === current { preview.dispatchTarget = now?.insertionPoint }
                rememberBox(in: front)
                take.delivery = landed.map(Delivery.landed) ?? .pasted
                markDelivered(joined, receipt: pasted, landing: landed)
                logRelease("pasted", take: take)
            } catch PasteFailure.pasteboardRejected {
                // ADR 0005 D29
                logger.error(
                    "take \(take.id, privacy: .public) paste failed, the pasteboard refused the text"
                )
                take.delivery = .rejected
            } catch {
                logger.error(
                    "take \(take.id, privacy: .public) paste failed, the text stays on the clipboard: \(error)"
                )
                take.delivery = .clipboard
            }
        case .clipboardOnly(let reason):
            logger.notice(
                "take \(take.id, privacy: .public) copied to the clipboard: \(reason, privacy: .public)"
            )
            do {
                try paster.copy(text)
                take.delivery = .clipboard
                // ADR 0001 D81
                if settings.carriesToClick, take.lapse.isNone {
                    carry(text, mode: take.mode, takes: joined + [take.id])
                    take.delivery = .carried
                }
            } catch {
                // ADR 0005 D29
                logger.error(
                    "take \(take.id, privacy: .public) copy to the clipboard failed: \(error)")
                take.delivery = .rejected
            }
        case .refuse(let reason):
            // ADR 0005 D30
            logger.notice(
                "take \(take.id, privacy: .public) not inserted: \(reason, privacy: .public)")
            take.delivery = .refused
        }
        handle(.inserted(receipt), take: take)
    }

    // ADR 0001 D83
    private func insertIsOver(take: Session) -> Bool {
        guard take.isOver || take.machine.isCancelled else { return false }
        logger.notice(
            "take \(take.id, privacy: .public) not inserted: it was cancelled or it ended")
        if !take.isOver { handle(.inserted(nil), take: take) }
        return true
    }

    // ADR 0008 D154
    private func spokenList(
        take: Session, in field: FocusSnapshot?, of front: FrontApp?
    ) async -> ShapedText? {
        guard let shaped = take.shaped,
            let list = SpokenLists.laidOut(shaped, mode: take.mode, locale: take.locale),
            await keepsLineBreaks(field, of: front)
        else { return nil }
        return list
    }

    // ADR 0005 D258
    private func keepsLineBreaks(_ field: FocusSnapshot?, of front: FrontApp?) async -> Bool {
        let focus = parts.focus
        let classNames = await AccessibilityRequests.askFocused(front?.pid) { focus.classNames() }
        return LineBreaks.stay(in: field?.role, classNames: classNames, app: front?.bundleID)
    }

    private enum Found {
        case landed(Landing, FocusSnapshot)
        // ADR 0005 D31
        case secure
        case nothing
    }

    // ADR 0005 D32
    private func land(in front: FrontApp) async -> Found {
        let landing = parts.landing
        let focus = parts.focus
        let pid = front.pid
        var tries: [(Landing, @Sendable () -> LandingField?)] = []
        let memory = settings.remembersBoxes ? await memoryKey(for: front) : nil
        // ADR 0005 D255
        if settings.landsWherePointed, let point = parts.pointer(), !parts.ownWindowCovers(point) {
            tries.append((.pointed, { landing.field(at: point, in: pid) }))
        }
        if let memory {
            let prints = boxes.trusted(for: memory.key)
            if !prints.isEmpty {
                tries.append(
                    (.remembered(app: memory.name), { landing.field(matching: prints, in: pid) }))
            }
        }
        for (way, find) in tries {
            // ADR 0005 D33
            guard let field = await Blocking.run({ find() }) else {
                logger.notice("landing: \(way.caption, privacy: .public): no box found")
                continue
            }
            if field.isSecure { return .secure }
            let changes = await AccessibilityRequests.ask(pid) { landing.focusChanges(in: pid) }
            guard await AccessibilityRequests.ask(pid, { landing.focus(field) }) else {
                logger.notice(
                    "landing: \(way.caption, privacy: .public): the app refused the focus request")
                continue
            }
            if let now = await settledFocus(
                in: pid, hearing: changes, within: parts.landingSettle * Self.landingChecks,
                locatingCaret: true, where: { $0.isEditable })
            {
                return .landed(way, now)
            }
            let stayed = await AccessibilityRequests.askFocused(pid) {
                focus.snapshot(locatingCaret: false)?.role
            }
            logger.notice(
                "landing: \(way.caption, privacy: .public): asked to focus \(field.print.role, privacy: .public), the focus stayed on \(stayed ?? "nothing", privacy: .public)"
            )
        }
        return .nothing
    }

    // ADR 0005 D32
    private func settledFocus(
        in pid: pid_t, hearing changes: AsyncStream<Void>, within deadline: Duration,
        locatingCaret: Bool, where accepts: @escaping @Sendable (FocusSnapshot) -> Bool
    ) async -> FocusSnapshot? {
        await settled(hearing: changes, within: deadline) {
            [focus = parts.focus] () async -> FocusSnapshot? in
            let now = await AccessibilityRequests.askFocused(pid) {
                focus.snapshot(locatingCaret: locatingCaret)
            }
            guard let now, now.pid == pid, accepts(now) else { return nil }
            return now
        }
    }

    // ADR 0005 D32
    private func settled<Found>(
        hearing changes: AsyncStream<Void>, within deadline: Duration,
        _ found: () async -> Found?
    ) async -> Found? {
        let (wakes, wake) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        wake.yield()
        return await withDiscardingTaskGroup { group in
            group.addTask {
                for await _ in changes { wake.yield() }
            }
            group.addTask { [clock = parts.clock] in
                try? await clock.sleep(for: deadline)
                wake.finish()
            }
            defer { group.cancelAll() }
            for await _ in wakes {
                // ADR 0006 D49
                guard !Task.isCancelled else { return nil }
                if let now = await found() { return now }
            }
            // ADR 0006 D49
            guard !Task.isCancelled else { return nil }
            return await found()
        }
    }

    private func rememberBox(in front: FrontApp?) {
        guard settings.remembersBoxes, let front else { return }
        let landing = parts.landing
        let boxes = boxes
        boxLearning = Task {
            guard let memory = await memoryKey(for: front) else { return }
            // ADR 0005 D34
            let print = await AccessibilityRequests.askFocused(front.pid) { landing.focusedPrint() }
            guard let print else { return }
            boxes.record(print, app: memory.key, name: memory.name)
        }
    }

    // ADR 0005 D35
    private func memoryKey(for front: FrontApp) async -> (key: String, name: String)? {
        guard let bundleID = front.bundleID else { return nil }
        guard await Browsers.contains(bundleID, at: front.url) else {
            return (bundleID, front.name ?? "the app")
        }
        let landing = parts.landing
        let pid = front.pid
        guard let host = await Blocking.run({ landing.site(in: pid) }) else { return nil }
        return (BoxesModel.key(bundleID: bundleID, site: host), BoxesModel.siteName(host))
    }

    private func carry(_ text: String, mode: TakeMode, takes: [UUID]) {
        carried = (text, takes)
        outline.start()
        carrier.start(
            settle: parts.landingSettle,
            attempt: { [weak self] point, isCurrent in
                await self?.drop(text, mode: mode, takes: takes, at: point, isCurrent: isCurrent)
                    ?? false
            },
            missed: { [weak self] in
                guard let self, preview.phase.isCarrying else { return }
                logger.notice("carried take not dropped: the click found no text box")
                preview.phase = .carryMissed
            },
            ended: { [weak self] ending in
                // ADR 0001 D51
                self?.carryEnded(showing: ending == .pastedByHand ? .idle : .leftOnClipboard)
            })
    }

    private func endCarry() {
        carrier.cancel()
        carryEnded(showing: .leftOnClipboard)
    }

    private func carryEnded(showing phase: PreviewPhase) {
        carried = nil
        outline.stop()
        if preview.phase.isCarrying { preview.phase = phase }
    }

    // ADR 0005 D37
    private func markDelivered(_ takes: [UUID], receipt: Receipt, landing: Landing?) {
        var stored = false
        for id in takes {
            if let take = sessions.first(where: { $0.id == id }) {
                take.delivery = landing.map(Delivery.landed) ?? .pasted
                take.latePaste = (receipt, landing)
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

    // ADR 0005 D38
    private func drop(
        _ text: String, mode: TakeMode, takes: [UUID], at point: CGPoint,
        isCurrent: @MainActor () -> Bool
    ) async -> Bool {
        // ADR 0005 D39
        guard !parts.ownWindowCovers(point) else { return false }
        let landing = parts.landing
        guard await Blocking.run({ landing.clickFocusedField(at: point) }) else { return false }
        let front = parts.frontApp()
        let read = await readTarget(in: front, locatingCaret: true)
        // ADR 0001 D53
        // ADR 0005 D254
        guard isCurrent(), parts.frontApp()?.pid == front?.pid,
            case .paste = InsertionPolicy.decide(now: read.context.focus)
        else { return false }
        do {
            let receipt = try paste(text, mode: mode, around: read.around, into: read.context)
            latestPaste = takes.last
            carried = nil
            outline.stop()
            rememberBox(in: front)
            let dropped = Landing.dropped(app: front?.name ?? "the app")
            markDelivered(takes, receipt: receipt, landing: dropped)
            if preview.phase.isCarrying {
                preview.dispatchTarget = read.context.focus?.insertionPoint
                preview.phase = .landed(dropped)
            }
            return true
        } catch {
            logger.error("carried take drop failed: \(error)")
            return false
        }
    }

    // ADR 0005 D254
    private func readTarget(
        in front: FrontApp?, locatingCaret: Bool
    ) async -> (context: TakeContext, around: CaretSurroundings?) {
        let focus = parts.focus
        guard let front else {
            var target = context.snapshot(clipboardSince: nil)
            target.focus = focus.snapshot(locatingCaret: locatingCaret)
            return (target, focus.surroundings())
        }
        let read = await AccessibilityRequests.askFocused(front.pid) {
            (focus: focus.snapshot(locatingCaret: locatingCaret), around: focus.surroundings())
        }
        let target = TakeContext(
            appBundleID: front.bundleID, appName: front.name, focus: read.focus)
        return (target, read.around)
    }

    // ADR 0001 D54
    static func liveText(_ live: String, raw: String) -> String? {
        let live = live.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !live.isEmpty, live != raw.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return nil }
        return live
    }

    // ADR 0002 D192
    private func keptWords(of take: Session, raw: String) -> [HeardWord]? {
        guard !take.recognition.liveFromFallback else {
            logger.info("take \(take.id, privacy: .public) words dropped: fallback")
            return nil
        }
        guard let heard = take.recognition.heardWords else {
            logger.info("take \(take.id, privacy: .public) words dropped: none heard")
            return nil
        }
        guard let words = HeardWord.aligned(heard, to: raw) else {
            let inText = raw.split(whereSeparator: \.isWhitespace).count
            logger.notice(
                "take \(take.id, privacy: .public) words dropped: mismatch, \(heard.count, privacy: .public) heard for \(inText, privacy: .public) in the text"
            )
            return nil
        }
        logger.info("take \(take.id, privacy: .public) words kept \(words.count, privacy: .public)")
        return words
    }

    private func store(
        text: String, raw: String, context: TakeContext, receipt: Receipt?, take: Session
    ) async {
        let audio = await take.capture.task?.value?.recording
        guard !take.isOver else { return }
        let duration =
            audio?.duration ?? (take.released?.at ?? .now).timeIntervalSince(context.startedAt)
        let microphone = take.capture.microphone
        let record = TakeRecord(
            id: take.id, startedAt: context.startedAt,
            durationMs: Int((duration * 1000).rounded()),
            rawText: raw, finalText: text, mode: take.mode,
            appBundleID: context.appBundleID, appName: context.appName,
            windowTitle: context.windowTitle, receipt: receipt ?? take.latePaste?.receipt,
            levels: take.levels,
            liveText: Self.liveText(take.recognition.liveSoFar, raw: raw),
            microphone: microphone?.device.name,
            microphoneTransport: microphone?.device.transport.rawValue,
            bridgedMs: microphone?.bridged?.milliseconds,
            // ADR 0007 D27
            dictionaryChanges: take.shaped?.dictionaryChanges ?? [],
            landing: take.latePaste?.landing ?? take.delivery.landing,
            // ADR 0002 D192
            words: keptWords(of: take, raw: raw),
            cancelled: take.machine.isCancelled)
        guard let store else {
            handle(.failed(.storeFailed("the history store is not open")), take: take)
            return
        }
        do {
            try await parts.save(record, audio?.url, store)
            // ADR 0007 D28
            if !take.isOver, let late = take.latePaste, record.receipt == nil {
                try? store.update(id: take.id, receipt: late.receipt, landing: late.landing)
            }
            history.reloadAfterTake(take.id)
            if let shaped = take.shaped { learning.recordFirings(in: shaped) }
            // ADR 0001 D55
            if !take.isOver {
                handle(.stored, take: take)
                end(take: take, cancelling: false)
            }
            stored?(take.id)
        } catch {
            logger.error("take \(take.id, privacy: .public) store failed: \(error)")
            handle(.failed(.storeFailed(String(describing: error))), take: take)
        }
    }

    private func watch(_ receipt: Receipt, text: String, take: Session) {
        guard let shaped = take.shaped else { return }
        let rewritten = if case .rewrite = take.mode { true } else { false }
        learning.pasted(
            receipt, take: take.id,
            FixLearning.PastedTake(
                shaped: shaped, locale: take.locale,
                fromFallback: take.recognition.liveFromFallback,
                fromWritingMode: rewritten || text != shaped.text))
    }

    // ADR 0001 D56
    // ADR 0001 D79
    private func end(take: Session, cancelling: Bool) {
        guard !take.isOver else { return }
        if cancelling {
            logger.notice(
                "take \(take.id, privacy: .public) cancelled while \(Self.name(of: take.machine.phase), privacy: .public)"
            )
            take.recognition.task?.cancel()
            take.capture.task?.cancel()
            take.capture.opening?.cancel()
        }
        // ADR 0006 D49
        for job in take.jobs.values { job.cancel() }
        take.recognition.liveChanged?.finish()
        let captureStop = releaseCapture(take: take)
        // ADR 0002 D25
        // ADR 0002 D27
        let finished = take.recognition.liveEnded ? take.recognition.end : nil
        let recognizerEnd = line.puttingAway(
            take.id, of: "take", until: finished ?? cancelRecognizer(of: take))
        take.isOver = true
        sessions.removeAll { $0 === take }
        if current === take { current = nil }
        // ADR 0001 D52
        // ADR 0005 D36
        if sessions.isEmpty, carrier.resume() { preview.showAlone(.carrying) }
        learning.showWhenFree()
        Signposts.takes.endInterval("take", take.interval)
        guard cancelling else {
            take.turns.insert.done.finish()
            Task {
                await recognizerEnd.value
                take.turns.recognizer.done.finish()
            }
            Self.remove(take.audioURL)
            return
        }
        Task {
            await captureStop.value
            await recognizerEnd.value
            take.turns.capture.done.finish()
            take.turns.recognizer.done.finish()
            take.turns.insert.done.finish()
            _ = await take.capture.task?.value
            Self.remove(take.audioURL)
        }
    }

    // ADR 0002 D26
    private func cancelRecognizer(of take: Session) -> Task<Void, Never> {
        Task { [recognizer = parts.recognizer] in
            if let start = take.recognition.start, await start.value != nil {
                await recognizer.cancel()
            }
            take.turns.recognizer.done.finish()
        }
    }

    private static func remove(_ url: URL?) {
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    private func show(_ failure: TakeFailure) {
        preview.phase = .error(Self.caption(for: failure))
        errorReset?.cancel()
        errorReset = Task { [clock = parts.clock] in
            try? await clock.sleep(for: Brand.Timing.errorHold)
            guard !Task.isCancelled, case .error = activity else { return }
            activity = .idle
        }
    }

    private static func caption(for failure: TakeFailure) -> String {
        switch failure {
        case .captureFailed: "Microphone unavailable. Check the microphone in Settings."
        case .recognitionFailed: "Recognition failed. Try again."
        case .noEditableTarget: "No text field was focused."
        case .storeFailed: "Could not save the take."
        case .enginePreparing: "Preparing the English model. Try again in a moment."
        case .stuck: "The take did not finish. Try again."
        case .recognizerStuck: "The speech engine is stuck. Quit and reopen Awaaz."
        }
    }
}
