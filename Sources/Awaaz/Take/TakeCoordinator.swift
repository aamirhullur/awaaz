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
        var hotkey: @MainActor (Hotkey, PersonKeys) -> (any HotkeyWatching)? = {
            AXIsProcessTrusted() ? HotkeyMonitor(hotkey: $0, keys: $1) : nil
        }
    }

    // ADR 0001 D13
    private struct Turn {
        let previous: Task<Void, Never>?
        let done: AsyncStream<Void>.Continuation
    }

    // ADR 0001 D14
    private struct Turns {
        // ADR 0001 D15
        let capture: Turn
        // ADR 0001 D16
        let recognizer: Turn
        // ADR 0001 D17
        let insert: Turn

        func finishAll() {
            capture.done.finish()
            recognizer.done.finish()
            insert.done.finish()
        }
    }

    private struct Session {
        let id: UUID
        var mode: TakeMode
        let locale: Locale
        // ADR 0008 D10
        let dictionary: DictionaryMatcher?
        // ADR 0006 D5
        var screen = ScreenWords()
        // ADR 0006 D6
        var screenRead: Task<Void, Never>?
        // ADR 0006 D46
        var pressRead: Task<Void, Never>?
        let isLocked: Bool
        let audioURL: URL?
        let interval: OSSignpostIntervalState
        let pressedAt: ContinuousClock.Instant
        // ADR 0003 D6
        var mutedOthers = false
        var releasedAt: Date?
        var releasedClock: ContinuousClock.Instant?
        // ADR 0002 D15
        var liveSoFar = ""
        var liveFromFallback = false
        var liveEnded = false
        var liveChanged: AsyncStream<Void>.Continuation?
        var captureTask: Task<TakeAudio?, Never>?
        var recognitionStart: Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never>?
        var recognitionTask: Task<Void, Never>?
        var words: [String] = []
        var shaped: ShapedText?
        var lockLimit: Task<Void, Never>?
        var delivery = Delivery.pasted
        // ADR 0001 D18
        var latePaste: (receipt: Receipt, landing: Landing?)?
        // ADR 0001 D19
        var levels: [UInt8] = []
        var machine: TakeMachine
        let turns: Turns
        // ADR 0003 D7
        var captureOpening: Task<Result<AsyncStream<CapturedBuffer>, any Error>?, Never>?
        var captureStart: Task<AsyncStream<CapturedBuffer>?, Never>?
        // ADR 0001 D20
        var captureStop: Task<Void, Never>?
        var microphone: CaptureSummary?
        // ADR 0001 D21
        var recognizerEnd: Task<Void, Never>?
        var deadline: Task<Void, Never>?
    }

    // ADR 0001 D22
    static let stuckAfter: Duration = liveLimit + .seconds(30)
    static let lockLimit: Duration = .seconds(10 * 60)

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

    // ADR 0001 D66
    enum RecognizerHolder: Equatable {
        case nobody
        case takes
        case remote
    }

    enum PieceOutcome: Equatable {
        case heard(HeardPiece)
        case busy
        case preparing
        // ADR 0001 D74
        case stuck
        case failed(String)
    }

    // ADR 0001 D73
    enum Dictation: Equatable {
        case began(ContinuousClock.Instant)
        case ended(ContinuousClock.Instant)
    }

    // ADR 0001 D74
    private enum PutAway {
        case running
        case stuck
    }

    // ADR 0001 D75
    private struct RemoteRequest {
        let id: UUID
        let hearing: Task<Void, Never>
        let answer: AsyncStream<Result<FileFeed.Heard, TranscribeFailure>>.Continuation
    }

    private(set) var activity: Activity = .idle
    // ADR 0001 D66
    private(set) var recognizerHolder = RecognizerHolder.nobody
    // ADR 0001 D74
    private var putAways: [UUID: PutAway] = [:]
    var recognizerStuck: Bool { putAways.values.contains(.stuck) }
    @ObservationIgnored private(set) var piecesAwaitingPutAway = 0
    // ADR 0001 D76
    @ObservationIgnored private(set) var turnsWaitingForRecognizer = 0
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
    var hasTakeInFlight: Bool {
        !sessions.isEmpty
    }
    // ADR 0017 D51
    var takesHeard: Int {
        sessions.values.count { $0.captureStop == nil }
    }
    // ADR 0013 D390
    var takePhases: [String] {
        sessions.values.map { Self.name(of: $0.machine.phase) }
    }
    private(set) var lastReceipt: Receipt?
    // ADR 0009 D72
    @ObservationIgnored private var latestPaste: UUID?
    // ADR 0001 D26
    var pastes = true

    @ObservationIgnored private let preview: PreviewModel
    @ObservationIgnored private let history: HistoryModel
    @ObservationIgnored private let vocabulary: VocabularyModel
    // ADR 0001 D27
    @ObservationIgnored private var sessions: [UUID: Session] = [:] {
        didSet { holdRecognizer() }
    }
    @ObservationIgnored private var currentID: UUID?
    @ObservationIgnored private let capture: any AudioCapturing
    @ObservationIgnored private let otherAudio: any OtherAudioMuting
    @ObservationIgnored private let recognizer: any SpeechRecognizing
    @ObservationIgnored private let liveBudgets: (quiet: Duration, words: Duration, limit: Duration)
    @ObservationIgnored private let releaseDeadline: Duration
    @ObservationIgnored private let clock: any Clock<Duration>
    // ADR 0001 D28
    @ObservationIgnored private var captureLine: Task<Void, Never>?
    @ObservationIgnored private var recognizerLine: Task<Void, Never>?
    @ObservationIgnored private var remote: RemoteRequest? {
        didSet { holdRecognizer() }
    }
    // ADR 0001 D75
    @ObservationIgnored private var meetingsEnding = 0
    // ADR 0001 D75
    @ObservationIgnored private var remotesPuttingAway: Set<UUID> = []
    @ObservationIgnored private let pieces: (any PieceHearing)?
    // ADR 0001 D73
    @ObservationIgnored var dictating: ((Dictation) -> Void)?
    @ObservationIgnored private var insertLine: Task<Void, Never>?
    @ObservationIgnored private let rawShortcutHeld: @MainActor () -> Bool
    @ObservationIgnored private var hotkey: (any HotkeyWatching)?
    @ObservationIgnored private let makeHotkey: @MainActor (Hotkey) -> (any HotkeyWatching)?
    @ObservationIgnored private var hotkeyTask: Task<Void, Never>?
    // ADR 0004 D18
    @ObservationIgnored private var decoder = HotkeyDecoder()
    @ObservationIgnored private var pressSeen: ContinuousClock.Instant?
    @ObservationIgnored private var releaseSeen: ContinuousClock.Instant?
    // ADR 0004 D19
    @ObservationIgnored private var edgesRead = 0
    @ObservationIgnored private var microphoneWatch: Task<Void, Never>?
    @ObservationIgnored private var microphoneWanted = false
    @ObservationIgnored private var microphoneWindow: Task<Void, Never>?
    @ObservationIgnored private var sessionObservers: [any NSObjectProtocol] = []
    // ADR 0003 D8
    static let microphoneReadyFor: Duration = .seconds(300)
    @ObservationIgnored private var tapTake: UUID?
    @ObservationIgnored private let focus: any FocusReading
    @ObservationIgnored private let context: ContextCapture
    @ObservationIgnored private let windowReader: any AccessibilityReading
    @ObservationIgnored private let paster: Paster
    @ObservationIgnored private let undoer: Undoer
    @ObservationIgnored private let focusReturn: any FocusReturning
    @ObservationIgnored private let landing: any LandingFinding
    @ObservationIgnored private let frontApp: @MainActor () -> FrontApp?
    @ObservationIgnored private let pointer: @MainActor () -> CGPoint?
    @ObservationIgnored private let ownWindowCovers: @MainActor (CGPoint) -> Bool
    @ObservationIgnored private let pressGivesWay: @MainActor () -> Bool
    @ObservationIgnored private let frontChanges: @MainActor () -> AsyncStream<Void>
    @ObservationIgnored private let notePressRead: @MainActor (String) -> Void
    @ObservationIgnored private let landingSettle: Duration
    @ObservationIgnored let boxes: BoxesModel
    @ObservationIgnored private let carrier: Carrier
    var carryCheck: Task<Void, Never>? { carrier.currentCheck }
    @ObservationIgnored private(set) var boxLearning: Task<Void, Never>?
    @ObservationIgnored private let outline: any CarryOutlining
    @ObservationIgnored private var carried: (text: String, takes: [UUID])?
    @ObservationIgnored let learning: FixLearning
    @ObservationIgnored private var errorReset: Task<Void, Never>?
    @ObservationIgnored private var undoing: UUID?
    @ObservationIgnored private let logger = Logger.app

    init(
        preview: PreviewModel, history: HistoryModel, vocabulary: VocabularyModel,
        settings: Settings, parts: Parts = Parts()
    ) {
        self.preview = preview
        self.history = history
        self.vocabulary = vocabulary
        self.settings = settings
        capture = parts.capture
        otherAudio = parts.otherAudio
        recognizer = parts.recognizer
        pieces = parts.pieces
        liveBudgets = parts.liveBudgets
        releaseDeadline = parts.releaseDeadline
        clock = parts.clock
        let keys = PersonKeys()
        let monitor = parts.hotkey
        makeHotkey = { monitor($0, keys) }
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
        pressGivesWay = parts.pressGivesWay
        frontChanges = parts.frontChanges
        notePressRead = parts.notePressRead
        landingSettle = parts.landingSettle
        boxes = BoxesModel(defaults: parts.defaults)
        carrier = Carrier(events: parts.carryEvents(), duration: parts.carryDuration)
        outline = parts.carryOutline()
        learning = FixLearning(
            preview: preview, vocabulary: vocabulary, writes: writes, paster: paster,
            undoer: undoer, keys: keys, parts: parts)
        let focus = parts.focus
        self.focus = focus
        let clipboard = ClipboardWatcher(pasteboard: parts.pasteboard)
        context = ContextCapture(
            focus: { focus.snapshot() }, reader: parts.accessibility, clipboard: clipboard)
        windowReader = parts.accessibility
        learning.isOn = settings.learnFromFixes
        learning.isTakeRunning = { [weak self] in !(self?.sessions.isEmpty ?? true) }
        learning.latestPaste = { [weak self] in self?.latestPaste }
        learning.outcomesChanged = { [weak history] in history?.reload() }
        preview.wentIdle = { [weak learning] in learning?.showWhenFree() }
        history.pasteAgainAction = { [weak self] id in
            await self?.pasteAgain(take: id) ?? .failed("awaaz is not ready to paste")
        }
        preview.carryDone = { [weak self] in self?.carrier.finish() }
    }

    private var session: Session? {
        currentID.flatMap { sessions[$0] }
    }

    private var phase: TakePhase {
        session?.machine.phase ?? .idle
    }

    private static func join(_ line: inout Task<Void, Never>?) -> Turn {
        let (signal, done) = AsyncStream<Void>.makeStream()
        let previous = line
        line = Task {
            for await _ in signal {}
        }
        return Turn(previous: previous, done: done)
    }

    private func holdRecognizer() {
        let holder: RecognizerHolder =
            if !sessions.isEmpty { .takes } else if remote != nil { .remote } else { .nobody }
        if holder != recognizerHolder { recognizerHolder = holder }
    }

    // ADR 0001 D75
    var acceptsRemoteRequest: Bool {
        recognizerHolder == .nobody && meetingsEnding == 0 && remotesPuttingAway.isEmpty
    }

    // ADR 0001 D75
    func hear(
        audio: Int32, locale: Locale, shaped: Bool,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async -> Result<FileFeed.Heard, TranscribeFailure> {
        // ADR 0001 D76
        guard !recognizerStuck else { return .failure(.stuck) }
        guard acceptsRemoteRequest else { return .failure(.busy) }
        let own = fcntl(audio, F_DUPFD_CLOEXEC, 0)
        guard own >= 0 else {
            let failed = errno
            guard failed != EBADF else { return .failure(.fileUnreadable) }
            logger.error(
                "remote request could not copy its file descriptor: errno \(failed, privacy: .public)"
            )
            return .failure(.internal)
        }
        let words = vocabulary.vocabulary.words
        let turn = Self.join(&recognizerLine)
        let (answers, answer) = AsyncStream.makeStream(
            of: Result<FileFeed.Heard, TranscribeFailure>.self)
        let (lengths, length) = AsyncStream.makeStream(of: Duration.self)
        let id = UUID()
        let hearing = Task { [recognizer] in
            // ADR 0001 D76
            let free = await recognizerFree(after: turn.previous)
            var heard = Result<FileFeed.Heard, TranscribeFailure>.failure(
                free ? .cancelled : .stuck)
            if free, !Task.isCancelled {
                heard = await FileFeed.hear(
                    audio: own, with: recognizer, locale: locale, vocabulary: words,
                    began: { length.yield($0) }, updates: updates)
            }
            length.finish()
            close(own)
            turn.done.finish()
            // ADR 0001 D77
            if remote?.id == id { remote = nil }
            answer.yield(heard)
            answer.finish()
        }
        let request = RemoteRequest(id: id, hearing: hearing, answer: answer)
        remote = request
        // ADR 0001 D77
        let deadline = Task { [clock, releaseDeadline, logger] in
            var opened = lengths.makeAsyncIterator()
            guard let audio = await opened.next() else { return }
            try? await clock.sleep(for: audio + releaseDeadline)
            guard !Task.isCancelled, remote?.id == request.id else { return }
            logger.error(
                "remote request \(request.id, privacy: .public) did not end \(releaseDeadline.seconds, format: .fixed(precision: 0), privacy: .public) s past its audio, cancelling it"
            )
            handOverRemote(answering: .stuck)
        }
        var answered: Result<FileFeed.Heard, TranscribeFailure>?
        for await first in answers {
            answered = first
            break
        }
        deadline.cancel()
        if answered == nil, remote?.id == request.id { handOverRemote() }
        let heard = answered ?? .failure(.cancelled)
        guard shaped, case .success(let raw) = heard else { return heard }
        let text = shaper(expandsSnippets: false).shapedWithProvenance(
            raw.text, mode: .dictate, dictionary: dictionary(for: locale, expandsSnippets: false)
        ).text
        return .success(FileFeed.Heard(text: text, duration: raw.duration))
    }

    // ADR 0001 D67
    // ADR 0001 D75
    // ADR 0001 D77
    @discardableResult
    private func handOverRemote(answering failure: TranscribeFailure = .cancelled) -> UUID? {
        guard let request = remote else { return nil }
        remote = nil
        request.hearing.cancel()
        request.answer.yield(.failure(failure))
        request.answer.finish()
        remotesPuttingAway.insert(request.id)
        let since = ContinuousClock.now
        let given = Task { [logger, hearing = request.hearing, id = request.id] in
            await hearing.value
            remotesPuttingAway.remove(id)
            logger.notice(
                "remote request \(id, privacy: .public) ended its turn \((ContinuousClock.now - since).milliseconds, privacy: .public) ms after it was cancelled"
            )
        }
        _ = puttingAway(request.id, of: "remote request", until: given)
        return request.id
    }

    // ADR 0001 D75
    func endingMeeting(_ hearRest: () async -> Void) async {
        meetingsEnding += 1
        defer { meetingsEnding -= 1 }
        if let request = handOverRemote() {
            logger.notice("a meeting's end cancels remote request \(request, privacy: .public)")
        }
        await hearRest()
    }

    // ADR 0001 D71
    // ADR 0001 D72
    func hear(piece samples: [Float]) async -> PieceOutcome {
        guard recognizerHolder == .nobody else { return .busy }
        guard let pieces else { return .preparing }
        if await allPutAway() == .stuck { return .stuck }
        guard !Task.isCancelled, recognizerHolder == .nobody else { return .busy }
        do {
            return .heard(try await pieces.hear(piece: samples))
        } catch RecognitionError.alreadyRunning {
            return .busy
        } catch RecognitionError.modelsPreparing {
            return .preparing
        } catch {
            return .failed(String(describing: error))
        }
    }

    // ADR 0001 D74
    private func allPutAway() async -> PutAway? {
        piecesAwaitingPutAway += 1
        defer { piecesAwaitingPutAway -= 1 }
        for await putAways in Observations({ self.putAways }) {
            if putAways.values.contains(.stuck) { return .stuck }
            if putAways.isEmpty { return nil }
        }
        return .running
    }

    // ADR 0001 D76
    private func recognizerFree(after earlier: Task<Void, Never>?) async -> Bool {
        turnsWaitingForRecognizer += 1
        defer { turnsWaitingForRecognizer -= 1 }
        guard let earlier, !recognizerStuck else { return !recognizerStuck }
        let waited = Task {
            let (ends, end) = AsyncStream.makeStream(of: Void.self)
            Task {
                await earlier.value
                end.finish()
            }
            let stuck = Task {
                for await stuck in Observations({ self.recognizerStuck }) where stuck { break }
                end.finish()
            }
            for await _ in ends {}
            stuck.cancel()
        }
        await waited.value
        return !recognizerStuck
    }

    // ADR 0001 D74
    private func puttingAway(
        _ id: UUID, of user: String, until end: Task<Void, Never>
    ) -> Task<Void, Never> {
        putAways[id] = .running
        let stuck = Task { [clock, releaseDeadline, logger] in
            try? await clock.sleep(for: releaseDeadline)
            guard !Task.isCancelled, putAways[id] == .running else { return }
            logger.error(
                "\(user, privacy: .public) \(id, privacy: .public) was not put away \(releaseDeadline.seconds, format: .fixed(precision: 0), privacy: .public) s after it ended: the recognizer is stuck, and meeting pieces stop waiting for it"
            )
            putAways[id] = .stuck
        }
        return Task { [logger] in
            await end.value
            stuck.cancel()
            if putAways[id] == .stuck {
                logger.notice(
                    "\(user, privacy: .public) \(id, privacy: .public) was put away after all")
            }
            putAways[id] = nil
        }
    }

    // ADR 0017 D16
    func piecesReady() async -> Bool {
        await pieces?.piecesReady() ?? false
    }

    // ADR 0017 D8
    func shapedLine(_ heard: String, dictionary: LineDictionary, meeting: UUID) -> String {
        var corrected = dictionary.plain?.correct(heard) ?? heard
        if let withScreen = dictionary.withScreen {
            // ADR 0017 D25
            let screened = withScreen.correct(heard) { heard, screen in
                !dictionary.given.contains(screen.lowercased())
                    && EverydayWords.contains(heard.lowercased())
            }
            let changed = Self.changedWords(corrected, screened)
            if changed > 0 {
                logger.notice(
                    "meeting \(meeting, privacy: .public) screen words changed \(changed, privacy: .public) words"
                )
            }
            corrected = screened
        }
        return shaper(expandsSnippets: false).shapedLine(corrected, dictionary: nil).text
    }

    // ADR 0017 D25
    func lineDictionary(
        locale: Locale, screen: ScreenWords, reusing built: LineDictionary?
    ) -> LineDictionary {
        let words = vocabulary.vocabulary
        let replacements = learning.matcherReplacements(words)
        // ADR 0008 D132
        let holding = words.replacements.map(\.spoken)
        if let built, built.locale == locale, built.screen == screen, built.vocabulary == words,
            built.replacements == replacements
        {
            return built
        }
        let applies = DictionaryMatcher.applies(to: locale)
        return LineDictionary(
            locale: locale, screen: screen, vocabulary: words, replacements: replacements,
            given: Set(screen.known.map { $0.lowercased() }),
            plain: applies
                ? DictionaryMatcher(
                    words: words.words, replacements: replacements, holding: holding) : nil,
            withScreen: applies && !screen.isEmpty
                ? DictionaryMatcher(
                    words: words.words, replacements: replacements, holding: holding,
                    screen: screen)
                : nil)
    }

    private func dictionary(
        for locale: Locale, screen: ScreenWords = ScreenWords(), expandsSnippets: Bool
    ) -> DictionaryMatcher? {
        guard DictionaryMatcher.applies(to: locale) else { return nil }
        let words = vocabulary.vocabulary
        // ADR 0008 D132
        let holding =
            words.replacements.map(\.spoken)
            + (expandsSnippets ? words.snippets.map(\.trigger) : [])
        return DictionaryMatcher(
            words: words.words, replacements: learning.matcherReplacements(words),
            holding: holding, screen: screen)
    }

    // ADR 0008 D123
    private func shaper(expandsSnippets: Bool) -> Shaper {
        Shaper(
            replacements: vocabulary.vocabulary.replacements,
            snippets: expandsSnippets ? vocabulary.vocabulary.snippets : [])
    }

    var isHotkeyActive: Bool {
        hotkey?.isActive ?? false
    }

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

    private func closeMicrophoneWindow() {
        microphoneWindow?.cancel()
        microphoneWindow = nil
        guard microphoneWanted else { return }
        microphoneWanted = false
        keepMicrophoneReady()
    }

    // ADR 0003 D9
    private func keepMicrophoneReady() {
        guard microphoneWatch != nil else { return }
        let device =
            settings.keepsMicrophoneReadyAfterTakes && microphoneWanted && !isPaused
            ? AudioDevices.pick(priority: settings.microphonePriority) : nil
        // ADR 0012 D65
        Task.detached(priority: .userInitiated) { [capture] in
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
        logger.info("hotkey monitor active for \(self.settings.hotkey.logName, privacy: .public)")
    }

    func stopHotkey() {
        hotkeyTask?.cancel()
        hotkeyTask = nil
        hotkey?.stop()
        hotkey = nil
        if let event = decoder.forgetPress() { hotkeyEvent(event) }
    }

    var canUndo: Bool {
        lastReceipt != nil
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
        guard !hasTakeOnItsWay else {
            logger.notice("undo refused: a take is still on its way to its field")
            preview.showAlone(.error(PreviewPhase.undoWaitsCaption))
            return
        }
        let receipt = lastReceipt
        lastReceipt = nil
        let outcome = await undoer.undo(receipt)
        switch outcome {
        case .undone:
            logger.info("undid the last take")
        case .nothingToUndo:
            logger.info("undo with nothing to undo")
        case .refused(let reason):
            logger.notice("undo refused: \(reason, privacy: .public)")
        }
        // ADR 0005 D253
        guard undoing == undo else {
            logger.info("undo outcome not shown: a newer take or undo started")
            return
        }
        preview.showAlone(PreviewPhase.afterUndo(outcome))
    }

    func startCopyShortcut() {
        KeyboardShortcuts.onKeyDown(for: .copyLastTake) { [weak self] in
            self?.copyLastTake()
        }
    }

    // ADR 0005 D23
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
            // ADR 0005 D24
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
        let focusReturned = sessions.isEmpty && pastes ? await focusReturn.returnFocus() : false
        let front = focusReturned ? frontApp() : nil
        let read = focusReturned ? await readTarget(in: front) : nil
        // ADR 0001 D30
        guard focusReturned, sessions.isEmpty, let read else {
            return pasteAgainCopy(text, take: id, focusReturned: focusReturned)
        }
        // ADR 0005 D254
        guard frontApp()?.pid == front?.pid else {
            return pasteAgainCopy(text, take: id, focusReturned: true)
        }
        let now = read.focus
        let outcome: PasteAgainOutcome
        switch InsertionPolicy.decide(now: now) {
        case .paste:
            var target = read.context
            target.focus = now
            do {
                let pasted = PastedText.of(text, mode: record.mode, around: read.around)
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
                // ADR 0005 D26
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
        // ADR 0001 D31
        if sessions.isEmpty, let pill = outcome.pill {
            preview.showAlone(pill)
        }
        return outcome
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
            guard !isPaused else { return }
            guard !AppFlavor.current.yieldsHotkey(settings.hotkey) else {
                logger.notice("hotkey down ignored: Awaaz is running on the same key")
                return
            }
            // ADR 0001 D32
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
            // ADR 0004 D22
            handle(.escape)
        }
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
        // ADR 0001 D34
        carrier.pause()
    }

    // ADR 0004 D23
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

    @discardableResult
    private func hotkeyDown(locked: Bool = false) -> UUID? {
        let pressedAt = keyTime(of: .down)
        // ADR 0001 D35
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
        case .finalizing, .shaping, .inserting, .storing:
            logger.info(
                "take \(self.currentID?.uuidString ?? "", privacy: .public) finishes in the background"
            )
        }
        if let request = handOverRemote() {
            logger.notice("hotkey down cancels remote request \(request, privacy: .public)")
        }
        // ADR 0009 D73
        learning.takeWillStart()
        undoing = nil
        preview.autoHides = true
        // ADR 0006 D46
        let givesWay = pressGivesWay()
        notePressRead("press, gives way: \(givesWay)")
        dictating?(.began(pressedAt))
        notePressRead("press, gave way")
        let captured = givesWay ? TakeContext() : context.snapshot(clipboardSince: nil)
        let rawHeld = rawShortcutHeld()
        let mode = Self.mode(for: captured, rawShortcutHeld: rawHeld)
        let id = UUID()
        let locale = settings.locale ?? .current
        let turns = Turns(
            capture: Self.join(&captureLine), recognizer: Self.join(&recognizerLine),
            insert: Self.join(&insertLine))
        var session = Session(
            id: id, mode: mode, locale: locale,
            dictionary: dictionary(for: locale, expandsSnippets: true),
            isLocked: locked,
            audioURL: store.map {
                StoreOpener.scratchDirectory(in: $0.directory).appending(
                    path: "\(id.uuidString).m4a")
            },
            interval: Signposts.takes.beginInterval("take"), pressedAt: pressedAt,
            // ADR 0001 D36
            machine: TakeMachine(vocabulary: vocabulary.vocabulary.words), turns: turns)
        // ADR 0003 D10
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
        // ADR 0006 D7
        if !givesWay, settings.usesScreenWords, session.dictionary != nil,
            captured.focus?.isSecure != true
        {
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
        if givesWay { readOnceTheKeysAreBack(take: id, rawShortcutHeld: rawHeld) }
        return id
    }

    // ADR 0006 D46
    private func readOnceTheKeysAreBack(take id: UUID, rawShortcutHeld rawHeld: Bool) {
        let reader = windowReader
        let own = getpid()
        let fronts = frontChanges()
        let context = context
        let landing = landing
        let started = ContinuousClock.now
        sessions[id]?.pressRead = Task { [weak self] in
            guard let self else { return }
            let front = await settled(hearing: fronts, within: Self.keysBackLimit) {
                reader.frontmostApp().map(\.pid).flatMap { $0 == own ? nil : $0 }
            }
            notePressRead(
                "front app \(front.map(String.init) ?? "still awaaz"), after \((ContinuousClock.now - started).milliseconds) ms"
            )
            var back: FocusSnapshot?
            if let front {
                let changes = await AccessibilityRequests.ask(front) {
                    landing.focusChanges(in: front)
                }
                back = await settledFocus(in: front, hearing: changes, within: Self.keysBackLimit) {
                    _ in true
                }
            }
            notePressRead(
                "keys back: \(back.map { "\($0.pid) \($0.role)" } ?? "no"), after \((ContinuousClock.now - started).milliseconds) ms"
            )
            let captured = await AccessibilityRequests.askFocused(back?.pid) {
                context.snapshot(clipboardSince: nil)
            }
            notePressRead(
                "read: app \(captured.appBundleID ?? "none"), window title \(captured.windowTitle == nil ? "none" : "read"), selection \(captured.selection?.count ?? 0) characters, focus \(captured.focus.map { "\($0.pid) \($0.role)" } ?? "none"), take \(sessions[id] == nil ? "gone" : Self.name(of: phase))"
            )
            guard let session = sessions[id] else { return }
            let mode = Self.mode(for: captured, rawShortcutHeld: rawHeld)
            sessions[id]?.mode = mode
            logger.notice(
                "take \(id, privacy: .public) read its press once the panel gave way, in \((ContinuousClock.now - started).milliseconds, privacy: .public) ms\(back == nil ? ", the keys not back" : "", privacy: .public)"
            )
            handle(.contextRead(captured, mode), take: id)
            // ADR 0006 D7
            if settings.usesScreenWords, session.dictionary != nil,
                captured.focus?.isSecure != true
            {
                readScreen(take: id)
            }
        }
    }

    private func lockLimitReached(take id: UUID) {
        guard currentID == id else { return }
        logger.notice("take \(id, privacy: .public) was locked for \(Self.lockLimit), stopping it")
        handle(.hotkeyUp, take: id)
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
        guard flags.isSuperset(of: shortcut.modifiers) else { return false }
        return CGEventSource.keyState(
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
        case .transcript: "transcript"
        case .transcriptFinished(let text): "transcript finished, \(text.count) characters"
        case .shaped(let text): "shaped, \(text.count) characters"
        case .inserted(let receipt): receipt == nil ? "inserted" : "inserted with a receipt"
        case .stored: "stored"
        case .failed(let failure): "failed (\(failure))"
        }
    }

    private static func streams(_ event: TakeEvent) -> Bool {
        switch event {
        case .transcript: true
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

    private func handle(_ event: TakeEvent) {
        guard let currentID else { return }
        handle(event, take: currentID)
    }

    private func handle(_ event: TakeEvent, take id: UUID) {
        guard let before = sessions[id]?.machine.phase else {
            logger.notice(
                "take \(id, privacy: .public) is over, \(Self.name(of: event), privacy: .public) dropped"
            )
            return
        }
        guard let effects = sessions[id]?.machine.handle(event) else { return }
        let after = sessions[id]?.machine.phase ?? .idle
        if Self.name(of: before) != Self.name(of: after) || !Self.streams(event) {
            logger.notice(
                "take \(id, privacy: .public) \(Self.name(of: event), privacy: .public): \(Self.name(of: before), privacy: .public) to \(Self.name(of: after), privacy: .public)\(id == self.currentID ? "" : ", in the background", privacy: .public)"
            )
        }
        if id == currentID {
            // ADR 0004 D24
            if sessions[id]?.isLocked == true, Self.records(before), !Self.records(after) {
                endLock()
            }
            reflect(event)
        }
        guard !effects.isEmpty else { return }
        Task { await perform(effects, take: id) }
    }

    // ADR 0001 D78
    private var hasTakeOnItsWay: Bool {
        sessions.values.contains { Self.isOnItsWay($0.machine.phase) }
    }

    private static func isOnItsWay(_ phase: TakePhase) -> Bool {
        switch phase {
        case .armed, .recording, .finalizing, .shaping, .inserting: true
        case .storing, .idle, .failed: false
        }
    }

    private static func records(_ phase: TakePhase) -> Bool {
        switch phase {
        case .armed, .recording: true
        default: false
        }
    }

    // ADR 0001 D38
    private func reflect(_ event: TakeEvent) {
        let text = session?.machine.previewText ?? (committed: "", volatile: "")
        switch phase {
        case .idle:
            // ADR 0001 D39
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
            // ADR 0008 D11
            let dictionary = session?.dictionary
            preview.setTranscript(
                committed: dictionary?.correct(text.committed) ?? text.committed,
                volatile: dictionary?.correct(text.volatile) ?? text.volatile)
            preview.phase = .listening
            activity = .listening
        case .finalizing:
            // ADR 0001 D40
            preview.phase = .finalizing
            activity = .writing
        case .shaping(_, _, let heard):
            let transcript = session?.dictionary?.correct(heard) ?? heard
            preview.setTranscript(committed: transcript, volatile: "")
            preview.phase = .finalizing
            activity = .writing
        case .inserting(_, let mode, let inserted):
            if mode == .raw {
                preview.setTranscript(committed: inserted, volatile: "")
            } else {
                preview.write(inserted, isFinal: true)
            }
            preview.phase = .writing
            activity = .writing
        case .storing:
            preview.phase = .delivered(session?.delivery ?? .pasted)
            activity = .writing
        case .failed:
            break
        }
    }

    private func perform(_ effects: [TakeEffect], take id: UUID) async {
        for effect in effects {
            // ADR 0001 D42
            guard let session = sessions[id] else { return }
            switch effect {
            case .showPreview:
                // ADR 0001 D43
                break
            case .hidePreview:
                // ADR 0001 D44
                if id == currentID, preview.phase.hold == nil {
                    preview.phase = .idle
                }
                // ADR 0001 D45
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
        // ADR 0003 D11
        let preRoll = !session.mutedOthers
        // ADR 0003 D12
        let opening = Task.detached(priority: .userInitiated) {
            [capture] () -> Result<AsyncStream<CapturedBuffer>, any Error>? in
            // ADR 0003 D13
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
            // ADR 0001 D46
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

    // ADR 0003 D14
    private func retryCapture(
        after error: any Error, on device: AudioDevice?, take id: UUID
    ) async throws -> AsyncStream<CapturedBuffer> {
        // ADR 0003 D15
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
        // ADR 0002 D16
        if let start = sessions[id]?.recognitionStart {
            Task { [recognizer] in
                if await start.value != nil { await recognizer.released() }
            }
        }
        await releaseCapture(take: id)?.value
        logRelease("capture stopped", take: id)
        // ADR 0001 D47
        _ = await sessions[id]?.captureTask?.value
        logRelease("audio complete", take: id)
    }

    private func logRelease(_ step: String, take id: UUID) {
        guard let released = sessions[id]?.releasedClock else { return }
        logger.notice(
            "take \(id, privacy: .public) \(step, privacy: .public) \((ContinuousClock.now - released).milliseconds, privacy: .public) ms after the release"
        )
    }

    // ADR 0003 D16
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
            // ADR 0003 D17
            if mutedOthers { otherAudio.unmute() }
            dictating?(.ended(.now))
            done.finish()
            // ADR 0003 D18
            openMicrophoneWindow()
        }
        sessions[id]?.captureStop = stop
        return stop
    }

    private func startRecognition(vocabulary words: [String], take id: UUID) {
        guard let session = sessions[id] else { return }
        let locale = session.locale
        sessions[id]?.words = words
        let earlier = session.turns.recognizer.previous
        let start = Task<AsyncThrowingStream<TranscriptUpdate, any Error>?, Never> {
            [recognizer, logger] in
            // ADR 0002 D17
            let free = await recognizerFree(after: earlier)
            guard sessions[id] != nil else { return nil }
            // ADR 0001 D76
            guard free else {
                logger.error("take \(id, privacy: .public) refused, the recognizer is stuck")
                handle(.failed(.recognizerStuck), take: id)
                return nil
            }
            do {
                return try await recognizer.start(locale: locale, vocabulary: words)
            } catch RecognitionError.modelsPreparing {
                // ADR 0002 D18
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
                    sessions[id]?.liveChanged?.yield()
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

    private func finishRecognition(take id: UUID) async {
        guard let session = sessions[id], session.recognizerEnd == nil,
            let start = session.recognitionStart
        else { return }
        let done = session.turns.recognizer.done
        // ADR 0002 D19
        let finishing = Task { [recognizer] () -> Result<String, any Error>? in
            guard await start.value != nil else { return nil }
            do {
                let text = try await recognizer.finish()
                // ADR 0001 D48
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
            // ADR 0002 D20
            guard sessions[id] != nil else { return }
            sessions[id]?.liveEnded = true
            sessions[id]?.liveChanged?.yield()
            done.finish()
        }
        guard let result = await liveFinish(take: id, finishing: finishing), sessions[id] != nil
        else { return }
        // ADR 0006 D46
        if sessions[id]?.pressRead != nil { notePressRead("transcript waits for the read") }
        await sessions[id]?.pressRead?.value
        guard sessions[id] != nil else { return }
        switch result {
        case .success(let text):
            handle(.transcriptFinished(text), take: id)
        case .failure(let error):
            logger.error("take \(id, privacy: .public) recognition did not finish: \(error)")
            handle(.failed(.recognitionFailed(String(describing: error))), take: id)
        }
    }

    // ADR 0002 D21
    static let quietLiveBudget: Duration = .milliseconds(1500)
    // ADR 0002 D22
    static let liveBudget: Duration = .seconds(8)
    // ADR 0002 D23
    static let liveLimit: Duration = .seconds(20)

    // ADR 0002 D24
    private func liveFinish(
        take id: UUID, finishing: Task<Result<String, any Error>?, Never>
    ) async -> Result<String, any Error>? {
        let samples = await sessions[id]?.captureTask?.value?.samples ?? []
        let quiet =
            AudioLevel.loudestWindow(of: samples, sampleRate: CaptureStream.format.sampleRate)
            < AudioLevel.speechFloor
        guard sessions[id] != nil else { return nil }
        let (changes, changed) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sessions[id]?.liveChanged = changed
        // ADR 0002 D178
        changed.yield()
        let budgets = [quiet ? liveBudgets.quiet : nil, liveBudgets.words, liveBudgets.limit]
        let elapsed = clock.stopwatch()
        let settled = await withDiscardingTaskGroup { group in
            for case let budget? in budgets {
                group.addTask { [clock] in
                    try? await clock.sleep(for: budget)
                    changed.yield()
                }
            }
            let settled = await settle(take: id, quiet: quiet, elapsed: elapsed, on: changes)
            group.cancelAll()
            return settled
        }
        sessions[id]?.liveChanged = nil
        if let settled { return settled }
        guard sessions[id] != nil else { return nil }
        return await finishing.value
    }

    private func settle(
        take id: UUID, quiet: Bool, elapsed: () -> Duration, on changes: AsyncStream<Void>
    ) async -> Result<String, any Error>? {
        for await _ in changes {
            guard let session = sessions[id], !session.liveEnded else { return nil }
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
        }
        return nil
    }

    // ADR 0008 D12
    private func shape(_ transcript: String, mode: TakeMode, take id: UUID) async {
        await sessions[id]?.screenRead?.value
        var dictionary = sessions[id]?.dictionary
        if let plain = dictionary, let session = sessions[id], !session.screen.isEmpty,
            let withScreen = self.dictionary(
                for: session.locale, screen: session.screen, expandsSnippets: true)
        {
            logScreenWords(
                before: plain.correct(transcript), after: withScreen.correct(transcript), take: id)
            dictionary = withScreen
        }
        let shaped = shaper(expandsSnippets: true).shapedWithProvenance(
            transcript, mode: mode, dictionary: dictionary)
        sessions[id]?.shaped = shaped
        handle(.shaped(shaped.text), take: id)
    }

    // ADR 0006 D8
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

    // ADR 0012 D65
    private nonisolated static func screenWords(
        _ reader: any AccessibilityReading
    ) async -> ScreenWords {
        await Blocking.run {
            guard let app = reader.frontmostApp() else { return ScreenWords() }
            return ScreenWords(text: reader.windowText(pid: app.pid))
        }
    }

    // ADR 0017 D25
    func windowWords(pid: pid_t) async -> ScreenWords {
        await Self.windowWords(windowReader, pid: pid)
    }

    // ADR 0012 D65
    private nonisolated static func windowWords(
        _ reader: any AccessibilityReading, pid: pid_t
    ) async -> ScreenWords {
        await Blocking.run {
            EverydayWords.load()
            return ScreenWords(text: reader.windowText(pid: pid))
        }
    }

    // ADR 0006 D9
    private func logScreenWords(before: String, after: String, take id: UUID) {
        let changed = Self.changedWords(before, after)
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

    private static func changedWords(_ before: String, _ after: String) -> Int {
        let words = { (text: String) in text.split(whereSeparator: \.isWhitespace) }
        let (old, new) = (words(before), words(after))
        return old.count == new.count
            ? zip(old, new).filter { $0 != $1 }.count : max(old.count, new.count)
    }

    // ADR 0001 D49
    private func insert(_ text: String, context: TakeContext, take id: UUID) async {
        guard let turn = sessions[id]?.turns.insert else { return }
        logRelease("ready to insert", take: id)
        await turn.previous?.value
        guard sessions[id] != nil else { return }
        defer { turn.done.finish() }
        guard pastes else {
            logger.notice("take \(id, privacy: .public) not inserted: pasting is off")
            sessions[id]?.delivery = .held
            handle(.inserted(nil), take: id)
            return
        }
        let front = frontApp()
        let focus = focus
        // ADR 0005 D254
        var now = await AccessibilityRequests.askFocused(front?.pid) { focus.snapshot() }
        guard sessions[id] != nil else {
            logger.notice(
                "take \(id, privacy: .public) not inserted: it ended while the field was read")
            return
        }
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
        if case .paste = decision {
            around = await AccessibilityRequests.askFocused(front?.pid) { focus.surroundings() }
        }
        // ADR 0005 D254
        if case .paste = decision, let front, frontApp()?.pid != front.pid {
            decision = .clipboardOnly(reason: "The app in front changed while its field was read.")
        }
        guard let mode = sessions[id]?.mode else {
            logger.notice(
                "take \(id, privacy: .public) not inserted: it ended while the field was read")
            return
        }
        // ADR 0001 D50
        var text = text
        var joined: [UUID] = []
        if carrier.isCarrying, let carried {
            text = carried.text + " " + text
            joined = carried.takes
            endCarry()
        }
        switch decision {
        case .paste:
            var refreshed = context
            refreshed.focus = now
            // ADR 0005 D28
            if let front {
                refreshed.appBundleID = front.bundleID
                refreshed.appName = front.name
            }
            do {
                let pasted = PastedText.of(text, mode: mode, around: around)
                let receipt = try paster.paste(pasted, context: refreshed)
                lastReceipt = receipt
                latestPaste = id
                // ADR 0009 D74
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
                // ADR 0005 D29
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
                    carry(text, mode: mode, takes: joined + [id])
                    sessions[id]?.delivery = .carried
                    handle(.inserted(nil), take: id)
                    return
                }
            } catch {
                // ADR 0005 D29
                logger.error("take \(id, privacy: .public) copy to the clipboard failed: \(error)")
                sessions[id]?.delivery = .rejected
                handle(.inserted(nil), take: id)
                return
            }
        case .refuse(let reason):
            // ADR 0005 D30
            logger.notice("take \(id, privacy: .public) not inserted: \(reason, privacy: .public)")
            sessions[id]?.delivery = .refused
            handle(.inserted(nil), take: id)
            return
        }
        sessions[id]?.delivery = .clipboard
        handle(.inserted(nil), take: id)
    }

    private enum Found {
        case landed(Landing, FocusSnapshot)
        // ADR 0005 D31
        case secure
        case nothing
    }

    static let landingChecks = 4
    // ADR 0006 D46
    static let keysBackLimit: Duration = .seconds(2)

    // ADR 0005 D32
    private func land(in front: FrontApp) async -> Found {
        var tries: [(Landing, @Sendable () -> LandingField?)] = []
        let memory = settings.remembersBoxes ? await memoryKey(for: front) : nil
        // ADR 0005 D255
        if settings.landsWherePointed, let point = pointer() {
            if ownWindowCovers(point) {
                logger.notice("landing: pointed: the pointer is on awaaz's own window")
            } else {
                tries.append((.pointed, { [landing] in landing.field(at: point, in: front.pid) }))
            }
        }
        if let memory {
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
        let landing = landing
        let focus = focus
        let pid = front.pid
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
            if let now = await editableFocus(in: pid, hearing: changes) {
                logger.info("landed with nothing focused: \(way.caption, privacy: .public)")
                return .landed(way, now)
            }
            let stayed = await AccessibilityRequests.askFocused(pid) { focus.snapshot()?.role }
            logger.notice(
                "landing: \(way.caption, privacy: .public): asked to focus \(field.print.role, privacy: .public), the focus stayed on \(stayed ?? "nothing", privacy: .public)"
            )
        }
        return .nothing
    }

    // ADR 0005 D32
    private func editableFocus(
        in pid: pid_t, hearing changes: AsyncStream<Void>
    ) async -> FocusSnapshot? {
        await settledFocus(in: pid, hearing: changes, within: landingSettle * Self.landingChecks) {
            $0.isEditable
        }
    }

    // ADR 0005 D32
    private func settledFocus(
        in pid: pid_t, hearing changes: AsyncStream<Void>, within deadline: Duration,
        where accepts: @escaping @Sendable (FocusSnapshot) -> Bool
    ) async -> FocusSnapshot? {
        await settled(hearing: changes, within: deadline) { [focus] () async -> FocusSnapshot? in
            guard let now = await AccessibilityRequests.askFocused(pid, { focus.snapshot() }),
                now.pid == pid, accepts(now)
            else { return nil }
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
            group.addTask { [clock] in
                try? await clock.sleep(for: deadline)
                wake.finish()
            }
            for await _ in wakes {
                if let now = await found() {
                    group.cancelAll()
                    return now
                }
            }
            group.cancelAll()
            return await found()
        }
    }

    private func rememberBox(in front: FrontApp?) {
        guard settings.remembersBoxes, let front else { return }
        let landing = landing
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
        let appName = front.name ?? "the app"
        guard await Browsers.contains(bundleID, at: front.url) else { return (bundleID, appName) }
        let landing = landing
        let pid = front.pid
        guard let host = await Blocking.run({ landing.site(in: pid) }) else {
            return nil
        }
        return (BoxesModel.key(bundleID: bundleID, site: host), BoxesModel.siteName(host))
    }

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
                // ADR 0001 D51
                self.preview.phase = ending == .pastedByHand ? .idle : .leftOnClipboard
            })
    }

    private func endCarry() {
        carrier.cancel()
        carried = nil
        outline.stop()
        if preview.phase.isCarrying {
            preview.phase = .leftOnClipboard
        }
    }

    // ADR 0005 D36
    private func resumeCarryIfIdle() {
        // ADR 0001 D52
        if sessions.isEmpty, carrier.resume() {
            preview.showAlone(.carrying)
        }
    }

    // ADR 0005 D37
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

    // ADR 0005 D38
    private func drop(
        _ text: String, mode: TakeMode, takes: [UUID], at point: CGPoint,
        isCurrent: @MainActor () -> Bool
    ) async
        -> Bool
    {
        // ADR 0005 D39
        guard !ownWindowCovers(point) else { return false }
        let landing = landing
        let clickedIn = await Blocking.run { landing.clickFocusedField(at: point) }
        guard clickedIn else {
            logger.notice("carried take not dropped: the click was not into a text field")
            return false
        }
        let front = frontApp()
        let read = await readTarget(in: front)
        // ADR 0001 D53
        guard isCurrent() else { return false }
        // ADR 0005 D254
        guard frontApp()?.pid == front?.pid else {
            logger.notice("carried take not dropped: the app in front changed while it was read")
            return false
        }
        let now = read.focus
        guard case .paste = InsertionPolicy.decide(now: now) else {
            logger.notice(
                "carried take not dropped: the focus is on \(now?.role ?? "nothing", privacy: .public)"
            )
            return false
        }
        var target = read.context
        target.focus = now
        do {
            let receipt = try paster.paste(
                PastedText.of(text, mode: mode, around: read.around), context: target)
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

    // ADR 0005 D254
    private func readTarget(
        in front: FrontApp?
    ) async -> (focus: FocusSnapshot?, context: TakeContext, around: CaretSurroundings?) {
        guard let front else {
            return (focus.snapshot(), context.snapshot(clipboardSince: nil), focus.surroundings())
        }
        let focus = focus
        let read = await AccessibilityRequests.askFocused(front.pid) {
            (focus: focus.snapshot(), around: focus.surroundings())
        }
        let context = TakeContext(
            appBundleID: front.bundleID, appName: front.name, focus: read.focus)
        return (read.focus, context, read.around)
    }

    // ADR 0001 D54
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
            // ADR 0007 D27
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
            // ADR 0007 D28
            if let late = sessions[id]?.latePaste, record.receipt == nil {
                try? store.update(id: id, receipt: late.receipt, landing: late.landing)
            }
            history.reload()
            if let shaped = session.shaped {
                learning.recordFirings(in: shaped)
            }
            // ADR 0001 D55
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

    // ADR 0012 D75
    private nonisolated static func save(
        _ record: TakeRecord, audio: URL?, to store: TakeStore
    )
        async throws
    {
        try await store.onQueue { store in try store.save(record, audio: audio) }
    }

    // ADR 0001 D56
    private func cancelSession(take id: UUID) {
        guard let session = sessions[id] else { return }
        logger.notice(
            "take \(id, privacy: .public) cancelled while \(Self.name(of: session.machine.phase), privacy: .public)"
        )
        session.recognitionTask?.cancel()
        session.captureTask?.cancel()
        session.captureOpening?.cancel()
        session.lockLimit?.cancel()
        session.deadline?.cancel()
        session.liveChanged?.finish()
        let captureStop = releaseCapture(take: id)
        // ADR 0002 D25
        let recognizerEnd = puttingAway(
            id, of: "take",
            until: session.liveEnded
                ? session.recognizerEnd ?? cancelRecognizer(of: session)
                : cancelRecognizer(of: session))
        sessions[id] = nil
        if currentID == id { currentID = nil }
        resumeCarryIfIdle()
        learning.showWhenFree()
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

    // ADR 0001 D57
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

    // ADR 0002 D26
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
        _ = releaseCapture(take: id)
        session.liveChanged?.finish()
        session.lockLimit?.cancel()
        session.deadline?.cancel()
        sessions[id] = nil
        if currentID == id { currentID = nil }
        resumeCarryIfIdle()
        learning.showWhenFree()
        let turns = session.turns
        turns.insert.done.finish()
        // ADR 0002 D27
        let recognizerEnd = puttingAway(
            id, of: "take",
            until: session.liveEnded
                ? session.recognizerEnd ?? cancelRecognizer(of: session)
                : cancelRecognizer(of: session))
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
