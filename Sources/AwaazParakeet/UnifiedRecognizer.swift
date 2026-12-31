import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazSpeech
import Foundation
import os

extension Duration {
    fileprivate var seconds: Double { self / Duration.seconds(1) }
    fileprivate var milliseconds: Int { Int((self / Duration.milliseconds(1)).rounded()) }
}

// ADR 0002 D169
/// The live engine for English in both apps: Parakeet Unified 0.6B streaming on CoreML.
public actor UnifiedRecognizer: SpeechRecognizing, PieceHearing {
    /// Whether the streaming models are loaded: a take may start only when `ready`.
    public enum Readiness: Equatable, Sendable {
        case preparing
        case ready
        case failed(String)
    }

    /// The folder the models sit in, inside the app bundle's Resources/Models.
    public static let folderName = "parakeet-unified-en-0.6b"
    // ADR 0002 D37
    static func trailingSilence(for latency: UnifiedLatency) -> Double {
        latency == .millis320 ? 0.24 : 0.5
    }

    // ADR 0002 D38
    static let wholeTakeSilence = 0.3

    // ADR 0014 D100
    /// The recognizer for the models built into the app, or nil when the build has no Unified models.
    public static let bundled: UnifiedRecognizer? = ModelLocation.bundledDirectory().map {
        UnifiedRecognizer(modelsDirectory: $0)
    }

    /// Whether Unified hears `locale`: English only.
    public nonisolated static func hears(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    // ADR 0002 D39
    private final class Session {
        enum Phase {
            case hearing
            // ADR 0002 D194
            case answered
            // ADR 0002 D40
            case cancelled
        }

        var phase = Phase.hearing
        let continuation: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation
        let interval = Log.takes.beginInterval("unified")
        // ADR 0002 D41
        let engine: LiveUnifiedEngine
        let latency: UnifiedLatency
        var samples: [Float] = []
        // ADR 0002 D42
        var work: Task<Void, any Error>?
        var isWorking = false
        var fedEnds = [0]
        var worked = 0
        var lastText = ""
        // ADR 0002 D43
        var lastChange: (at: ContinuousClock.Instant, fed: Int)?
        // ADR 0002 D44
        var audioZero: ContinuousClock.Instant?
        // ADR 0002 D45
        var wordLags: [Double] = []
        // ADR 0002 D46
        var shownWords: Set<Int> = []
        // ADR 0002 D47
        var headStart: (heard: Int, pass: WholePass)?
        // ADR 0002 D180
        var finishPass: WholePass?
        var rolling: Rolling?
        // ADR 0002 D192
        var tokens: [RollingPass.Token] = []
        var isFinishing = false
        // ADR 0002 D82
        var putAway: Task<Void, Never>?

        init(
            continuation: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation,
            engine: LiveUnifiedEngine, latency: UnifiedLatency, rolling: Rolling?
        ) {
            self.continuation = continuation
            self.engine = engine
            self.latency = latency
            self.rolling = rolling
        }
    }

    private typealias WholePass = Task<RollingPass.Heard?, Never>

    private struct Rolling {
        // ADR 0002 D49
        var pass: Task<Void, Never>?
        var commit = RollingPass.Commit()
        // ADR 0002 D51
        var checkedAt = 0.0
        var triedAt = 0.0
        // ADR 0002 D195
        var next: Int?
    }

    // ADR 0002 D54
    private struct Load {
        let latency: UnifiedLatency
        let task: Task<LiveUnifiedEngine, any Error>
        var engine: LiveUnifiedEngine?
    }

    private let modelsDirectory: URL
    private var session: Session?
    var isHearingLive: Bool { session?.isWorking == true }
    // ADR 0002 D52
    private(set) var cancelCalls = 0
    /// For each live word of the last finished take, seconds from spoken to first shown.
    public private(set) var lastWordLags: [Double] = []
    // ADR 0002 D192
    /// The words of the last finished take, as the pass whose text it returned heard them; nil when it returned none.
    public private(set) var lastFinishWords: [HeardWord]?
    // ADR 0002 D53
    private var usesRollingPass = false
    private var load: Load?
    private var readiness = Followed(Readiness.preparing)
    // ADR 0002 D55
    private var wholeLoading: Task<any WholeTakeHearing, any Error>?
    // ADR 0002 D56
    private var whole: (any WholeTakeHearing)?
    // ADR 0002 D191
    private var wholeBusy = false
    // ADR 0002 D191
    private var wholeWaiting: [CheckedContinuation<Void, Never>] = []
    var wholeRunsWaiting: Int { wholeWaiting.count }
    var isRolling: Bool { session?.rolling?.pass != nil }
    // ADR 0002 D57
    private var usesWholeTake = true
    // ADR 0002 D58
    static let wholeTakeBudget: Duration = .milliseconds(1500)
    // ADR 0013 D453
    /// How long a take waits for the whole-take pass after capture ends; nil waits as long as the pass runs.
    public private(set) var wholeTakeWait: Duration? = UnifiedRecognizer.wholeTakeBudget
    // ADR 0013 D453
    /// Which pass's text the last finished take pasted.
    public private(set) var lastPasted: PastedPass?
    // ADR 0002 D59
    static let overNoise: Float = 12
    static let underVoice: Float = 15
    // ADR 0002 D60
    static let surelyVoice: Float = -40
    private var latency = UnifiedLatency.standard
    // ADR 0002 D93
    private var showsTail = false

    typealias LiveLoad =
        @Sendable @concurrent (URL, UnifiedLatency) async throws -> LiveUnifiedEngine
    private let loadLive: LiveLoad
    typealias WholeLoad = @Sendable @concurrent (URL) async throws -> any WholeTakeHearing
    private let loadWhole: WholeLoad

    public init(modelsDirectory: URL) {
        self.init(modelsDirectory: modelsDirectory, loadLive: Self.load, loadWhole: Self.loadWhole)
    }

    init(modelsDirectory: URL, loadLive: @escaping LiveLoad, loadWhole: @escaping WholeLoad) {
        self.modelsDirectory = modelsDirectory
        self.loadLive = loadLive
        self.loadWhole = loadWhole
    }

    public func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        // ADR 0002 D194
        if session?.phase == .answered { await untilPutAway() }
        guard session == nil else { throw RecognitionError.alreadyRunning }
        guard Self.hears(locale) else { throw RecognitionError.localeUnsupported(locale) }
        if load?.latency != latency { release() }
        beginLoads()
        guard let engine = load?.engine else {
            Log.parakeet.notice(
                "unified take refused, the \(self.latency.rawValue, privacy: .public) models are still loading"
            )
            throw RecognitionError.modelsPreparing
        }
        let (stream, continuation) = AsyncThrowingStream<TranscriptUpdate, any Error>.makeStream()
        Log.parakeet.info("unified take at \(self.latency.rawValue, privacy: .public)")
        session = Session(
            continuation: continuation, engine: engine, latency: latency,
            rolling: usesRollingPass && usesWholeTake && whole != nil ? Rolling() : nil)
        return stream
    }

    /// The streaming models' state now.
    public var currentReadiness: Readiness { readiness.value }

    /// The streaming models' state now and at every change, for the app to say when a take would be refused.
    public func readinessUpdates() -> AsyncStream<Readiness> { readiness.updates() }

    private static func seconds(_ samples: Int) -> Double {
        Double(samples) / SpeechAudio.sampleRate
    }

    private static func silence(_ seconds: Double) -> [Float] {
        [Float](repeating: 0, count: Int(seconds * SpeechAudio.sampleRate))
    }

    // ADR 0002 D61
    private func checkForCut(_ take: Session) {
        guard let rolling = take.rolling, !isRolling, take.headStart == nil else { return }
        let seconds = Self.seconds(take.samples.count)
        guard seconds - rolling.checkedAt >= 0.1 else { return }
        take.rolling?.checkedAt = seconds
        let isDue =
            if let next = rolling.next {
                next + RollingPass.windowSamples < take.samples.count
            } else {
                seconds - rolling.commit.until >= RollingPass.cutAfter
                    && seconds - rolling.triedAt >= RollingPass.cutRetry
            }
        if isDue {
            startRolling(take, after: rolling.commit, next: rolling.next)
        }
    }

    // ADR 0002 D62
    private func startRolling(_ take: Session, after commit: RollingPass.Commit, next: Int?) {
        let fed = take.samples.count
        // ADR 0002 D195
        let full = next ?? RollingPass.fullWindowStart(after: commit)
        let isFull = full + RollingPass.windowSamples < fed
        // ADR 0002 D63
        let first = isFull ? full : RollingPass.firstSample(ending: fed, after: commit)
        let end = min(fed, first + RollingPass.windowSamples)
        let window = Array(take.samples[first..<end])
        take.rolling?.triedAt = Self.seconds(fed)
        take.rolling?.pass = Task {
            let began = ContinuousClock.now
            let heard = try? await hearWhole(window, at: first) { try stillOwn(take) }
            absorb(heard, into: take, window: first..<end, isFull: isFull, began: began)
        }
    }

    // ADR 0002 D64
    private func absorb(
        _ heard: [RollingPass.Token]?, into take: Session, window: Range<Int>, isFull: Bool,
        began: ContinuousClock.Instant
    ) {
        guard owns(take), var rolling = take.rolling else { return }
        guard let heard else {
            // ADR 0002 D50
            take.rolling = nil
            Log.parakeet.error("unified rolling pass failed, the release hears the whole take")
            return
        }
        rolling.pass = nil
        let before = rolling.commit
        let end = Self.seconds(window.upperBound)
        if rolling.next == nil, let cut = RollingPass.cut(heard, ending: end, after: before) {
            rolling.commit = cut
        } else if isFull {
            // ADR 0002 D195
            let on = RollingPass.goOn(from: window.lowerBound, after: before, hearing: heard)
            rolling.commit = on.commit
            rolling.next = on.start
        }
        take.rolling = rolling
        Log.parakeet.notice(
            "unified rolling pass heard \(Self.seconds(window.count), format: .fixed(precision: 1), privacy: .public) s in \((ContinuousClock.now - began).milliseconds) ms, committed to \(rolling.commit.until, format: .fixed(precision: 2), privacy: .public) s: \(rolling.commit.text.count - before.text.count) characters"
        )
    }

    public func feed(_ buffer: CapturedBuffer) async {
        // ADR 0002 D66
        guard let take = session, take.phase != .cancelled,
            let channel = buffer.buffer.floatChannelData?[0]
        else { return }
        let count = Int(buffer.buffer.frameLength)
        // ADR 0002 D67
        take.samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: count))
        if take.audioZero == nil {
            take.audioZero = .now - .seconds(Self.seconds(count))
        }
        take.fedEnds.append(take.samples.count)
        if !isHearingLive {
            let previous = take.work
            take.isWorking = true
            take.work = Task {
                try await previous?.value
                while let samples = try nextFed(of: take) {
                    try await hearLive(samples, of: take)
                }
            }
        }
        checkForCut(take)
    }

    // ADR 0002 D179
    private func nextFed(of take: Session) throws -> [Float]? {
        try stillHears(take)
        guard take.worked + 1 < take.fedEnds.count else {
            take.isWorking = false
            return nil
        }
        take.worked += 1
        return Array(take.samples[take.fedEnds[take.worked - 1]..<take.fedEnds[take.worked]])
    }

    private func hearLive(_ samples: [Float], of take: Session) async throws {
        guard !samples.isEmpty else { return }
        await take.engine.appendAudio(samples)
        try await take.engine.processBufferedAudio()
        let timings = await take.engine.consumeTokenTimings()
        // ADR 0002 D192
        take.tokens += timings
        // ADR 0002 D194
        try stillHears(take)
        let tail = showsTail ? (try? await take.engine.peek()) ?? [] : []
        publish(
            await take.engine.getPartialTranscript(), tail: tail, new: timings + tail, to: take)
    }

    // ADR 0002 D68
    public func released() async {
        guard let take = session, take.headStart == nil,
            Self.voice(in: take.samples) != .faint || !take.shownWords.isEmpty,
            let pass = wholeTakePass(of: take, over: take.samples)
        else { return }
        take.headStart = (take.samples.count, pass)
    }

    // ADR 0002 D69
    static func isQuiet(_ tail: ArraySlice<Float>, after body: ArraySlice<Float>) -> Bool {
        guard !tail.isEmpty else { return true }
        let loudest = AudioLevel.loudestWindow(of: Array(tail), sampleRate: SpeechAudio.sampleRate)
        if loudest < AudioLevel.speechFloor { return true }
        // ADR 0002 D70
        let frame = Int(SpeechAudio.sampleRate / 50)
        var levels: [Float] = []
        for start in stride(from: body.startIndex, through: body.endIndex - frame, by: frame) {
            let power = body[start..<(start + frame)].reduce(0) { $0 + $1 * $1 } / Float(frame)
            if power > 1e-10 { levels.append(10 * log10(power)) }
        }
        guard levels.count >= 10 else { return false }
        levels.sort()
        let noise = levels[levels.count / 10]
        let voice = levels[min(levels.count - 1, levels.count * 95 / 100)]
        return loudest < noise + overNoise && loudest < voice - underVoice
    }

    enum Voice: Equatable {
        // ADR 0002 D71
        case faint
        // ADR 0002 D72
        case unsure
        case clear
    }

    static func voice(in samples: [Float]) -> Voice {
        let loudest = AudioLevel.loudestWindow(of: samples, sampleRate: SpeechAudio.sampleRate)
        if loudest < AudioLevel.tapCeiling { return .faint }
        return loudest < surelyVoice ? .unsure : .clear
    }

    // ADR 0002 D73
    private func owns(_ take: Session) -> Bool {
        session === take && take.phase != .cancelled
    }

    // ADR 0002 D74
    private func stillOwn(_ take: Session) throws {
        guard owns(take) else { throw CancellationError() }
    }

    // ADR 0002 D194
    private func stillHears(_ take: Session) throws {
        guard session === take, take.phase == .hearing else { throw CancellationError() }
    }

    public func finish() async throws -> String {
        guard let take = session, take.phase != .cancelled else {
            throw RecognitionError.notStarted
        }
        lastPasted = nil
        lastFinishWords = nil
        take.isFinishing = true
        defer {
            take.isFinishing = false
            // ADR 0002 D180
            take.headStart?.pass.cancel()
            take.finishPass?.cancel()
            Log.takes.endInterval("unified", take.interval)
        }
        do {
            return try await answer(to: take)
        } catch {
            // ADR 0002 D78
            guard owns(take) else {
                Log.parakeet.notice("unified finish abandoned: its take was cancelled")
                throw RecognitionError.analyzerFailed(String(describing: error))
            }
            take.continuation.finish(throwing: error)
            session = nil
            loadAgain()
            Log.parakeet.error("unified recognition failed: \(error)")
            throw RecognitionError.analyzerFailed(String(describing: error))
        }
    }

    private func answer(to take: Session) async throws -> String {
        let called = ContinuousClock.now
        let samples = take.samples
        let live = take.work
        let voice = Self.voice(in: samples)
        let early = take.headStart.flatMap {
            Self.isQuiet(samples[$0.heard...], after: samples[..<$0.heard])
                ? $0.pass : nil
        }
        // ADR 0002 D191
        if early == nil { take.headStart?.pass.cancel() }
        let pasted = early == nil ? PastedPass.wholeTake : .headStart
        // ADR 0002 D194
        if voice == .clear || !take.shownWords.isEmpty,
            let pass = early ?? wholeTakePass(of: take, over: samples)
        {
            take.finishPass = pass
            let heard = await Race.value(of: pass) {
                if case .failure? = await live?.result { false } else { true }
            }
            if let heard {
                try stillOwn(take)
                Log.parakeet.notice(
                    "unified whole take: used before the live words caught up, ready \((ContinuousClock.now - called).milliseconds) ms after capture ended"
                )
                take.phase = .answered
                return await end(take, with: heard, by: pasted)
            }
        }
        try await live?.value
        try stillOwn(take)
        // ADR 0002 D75
        let trusted = voice == .clear || !take.shownWords.isEmpty
        if voice == .faint, !trusted {
            Log.parakeet.notice(
                "unified heard no voice, loudest \(AudioLevel.loudestWindow(of: samples, sampleRate: SpeechAudio.sampleRate), format: .fixed(precision: 1), privacy: .public) dBFS and no words live: the take ends with nothing"
            )
            return await end(take, with: nil, by: .quiet)
        }
        take.finishPass = take.finishPass ?? early ?? wholeTakePass(of: take, over: samples)
        // ADR 0002 D76
        if trusted, let early,
            let heard = await Self.value(
                of: early, within: Self.budgetLeft(wholeTakeWait, since: called))
        {
            try stillOwn(take)
            Log.parakeet.notice(
                "unified whole take: head start used, ready \((ContinuousClock.now - called).milliseconds) ms after capture ended"
            )
            return await end(take, with: heard, by: .headStart)
        }
        try stillOwn(take)
        let caughtUp = ContinuousClock.now
        await take.engine.appendAudio(Self.silence(Self.trailingSilence(for: take.latency)))
        try stillOwn(take)
        try await take.engine.processBufferedAudio()
        try stillOwn(take)
        let text = try await take.engine.finish()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        try stillOwn(take)
        // ADR 0002 D192
        let last = await take.engine.consumeTokenTimings()
        take.tokens += last
        let streamed = ContinuousClock.now
        Log.parakeet.notice(
            "unified finish: caught up in \((caughtUp - called).milliseconds) ms, silence and last window in \((streamed - caughtUp).milliseconds) ms"
        )
        if let pass = take.finishPass {
            let heard = await Self.value(
                of: pass, within: Self.budgetLeft(wholeTakeWait, since: called))
            try stillOwn(take)
            Log.parakeet.notice(
                "unified whole take: \(heard == nil ? "not used" : "used", privacy: .public), waited \((ContinuousClock.now - streamed).milliseconds) ms past the streaming finish, \((ContinuousClock.now - called).milliseconds) ms since release"
            )
            // ADR 0002 D77
            if let heard, trusted || !text.isEmpty {
                return await end(take, with: heard, by: pasted)
            }
        }
        let words = RollingPass.heardWords(of: take.tokens)
        return await end(take, with: .init(text: text, words: words), by: .streaming)
    }

    // ADR 0002 D79
    private func end(
        _ take: Session, with heard: RollingPass.Heard?, by pass: PastedPass
    ) async -> String {
        let text = heard?.text ?? ""
        lastPasted = pass
        if pass != .quiet {
            lastWordLags = take.wordLags
            logLags(of: take)
        }
        guard owns(take) else { return text }
        lastFinishWords = heard?.words
        // ADR 0002 D192
        Log.parakeet.info(
            "unified finish words: \(heard.map { String($0.words.count) } ?? "none", privacy: .public)"
        )
        if pass == .headStart || pass == .wholeTake { logDrift(text, of: take, source: pass) }
        publish(text, to: take)
        take.continuation.finish()
        let away = putAway(take)
        // ADR 0002 D194
        if take.phase == .hearing { await away.value }
        return text
    }

    // ADR 0002 D168
    /// Ends the take without its words, cancelling a finish still in flight.
    public func cancel() async {
        cancelCalls += 1
        guard let take = session else { return }
        // ADR 0002 D80
        if take.phase != .cancelled, take.putAway == nil {
            take.phase = .cancelled
            take.work?.cancel()
            // ADR 0002 D180
            take.headStart?.pass.cancel()
            take.finishPass?.cancel()
            take.continuation.finish()
            // ADR 0002 D81
            if !take.isFinishing {
                Log.takes.endInterval("unified", take.interval)
            }
        }
        await putAway(take).value
    }

    // ADR 0002 D194
    /// Waits for the engine of a take whose text `finish` gave before the live words caught up.
    public func untilPutAway() async {
        await session?.putAway?.value
    }

    // ADR 0002 D82
    private func putAway(_ take: Session) -> Task<Void, Never> {
        if let putting = take.putAway { return putting }
        let done = Task {
            let live = await take.work?.result
            // ADR 0002 D194
            if owns(take), case .failure(let error)? = live, !(error is CancellationError) {
                Log.parakeet.error("unified live words failed after the answer: \(error)")
                loadAgain()
            } else {
                await take.engine.reset()
            }
            if session === take { session = nil }
        }
        take.putAway = done
        return done
    }

    // ADR 0002 D167
    /// Loads the current latency's models and the whole-take pass's, and waits for both.
    public func warmUp() async {
        beginLoads()
        // ADR 0002 D83
        if let task = load?.task, let loaded = try? await task.value {
            adopt(loaded, from: task)
        }
        _ = await piecesReady()
    }

    /// Turns the whole-take pass on or off from the next take, loading its models when on.
    public func setWholeTake(_ uses: Bool) {
        usesWholeTake = uses
        if uses { beginWholeLoad() }
    }

    /// Turns the rolling pass on or off from the next take.
    public func setRollingPass(_ uses: Bool) {
        usesRollingPass = uses
    }

    /// Turns the greyed words on or off from the next update.
    public func setShowsTail(_ shows: Bool) {
        showsTail = shows
    }

    private func beginLoads() {
        if load == nil { beginLoad() }
        if usesWholeTake { beginWholeLoad() }
    }

    // ADR 0002 D84
    private func beginWholeLoad() {
        let encoder = modelsDirectory.appending(path: UnifiedModels.offlineEncoderFile)
        guard wholeLoading == nil,
            FileManager.default.fileExists(atPath: encoder.path(percentEncoded: false))
        else { return }
        let directory = modelsDirectory
        let streaming = load?.task
        let loadWhole = self.loadWhole
        // ADR 0002 D4
        let task = Task(priority: .userInitiated) {
            _ = try? await streaming?.value
            return try await loadWhole(directory)
        }
        wholeLoading = task
        Task {
            do {
                whole = try await task.value
            } catch {
                Log.parakeet.error("unified whole-take models failed to load: \(error)")
                if wholeLoading == task { wholeLoading = nil }
            }
        }
    }

    // ADR 0002 D85
    private func wholeTakePass(of take: Session, over samples: [Float]) -> WholePass? {
        guard usesWholeTake, whole != nil, !samples.isEmpty else { return nil }
        let samples = samples + Self.silence(Self.wholeTakeSilence)
        return Task {
            let started = ContinuousClock.now
            do {
                var commit = RollingPass.Commit()
                var first = 0
                // ADR 0002 D86
                await take.rolling?.pass?.value
                if let rolling = take.rolling {
                    commit = rolling.commit
                    // ADR 0002 D195
                    first =
                        rolling.next
                        ?? RollingPass.firstSample(ending: samples.count, after: commit)
                }
                // ADR 0002 D87
                let heard = try await RollingPass.hear(
                    from: first, to: samples.count, after: commit
                ) { range in
                    try Task.checkCancellation()
                    return try await self.hearWhole(Array(samples[range]), at: range.lowerBound) {
                        try Task.checkCancellation()
                    }
                }
                Log.parakeet.notice(
                    "unified whole take heard \(Self.seconds(samples.count - first), format: .fixed(precision: 1), privacy: .public) s of \(Self.seconds(samples.count), format: .fixed(precision: 1), privacy: .public) in \((ContinuousClock.now - started).milliseconds) ms"
                )
                return heard.text.isEmpty ? nil : heard
            } catch is CancellationError {
                Log.parakeet.notice(
                    "unified whole take stopped \((ContinuousClock.now - started).milliseconds) ms in: its take was cancelled"
                )
                return nil
            } catch {
                Log.parakeet.error("unified whole take failed: \(error)")
                return nil
            }
        }
    }

    // ADR 0002 D181
    /// Waits for the whole-take engine's load when one runs, never starting one, and returns whether a piece can be heard.
    public func piecesReady() async -> Bool {
        if whole == nil, let wholeLoading, let loaded = try? await wholeLoading.value {
            whole = loaded
        }
        return whole != nil
    }

    // ADR 0002 D181
    /// Hears one piece of audio, 16 kHz mono and at most `RollingPass.windowSamples` long, on the loaded whole-take engine, with each word's emission time, after waiting for its turn on that engine; refuses while a take runs (at once, or when its turn comes) or before that engine is loaded, and throws `CancellationError` once its task is cancelled.
    public func hear(piece samples: [Float]) async throws -> HeardPiece {
        let mayRun: () throws -> Void = {
            try Task.checkCancellation()
            guard self.session == nil else { throw RecognitionError.alreadyRunning }
        }
        try mayRun()
        let seconds = Self.seconds(samples.count)
        let room = RollingPass.windowSamples - samples.count
        guard room >= 0 else { throw RecognitionError.pieceTooLong(seconds: seconds) }
        guard whole != nil else { throw RecognitionError.modelsPreparing }
        guard !samples.isEmpty else { return HeardPiece(words: []) }
        let padded: [Float] = samples + Self.silence(Self.wholeTakeSilence).prefix(room)
        do {
            let heard = try await onWhole(padded, when: mayRun)
            try Task.checkCancellation()
            return Self.piece(of: heard, lasting: seconds)
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    // ADR 0002 D65
    private func hearWhole(
        _ samples: [Float], at first: Int, when mayRun: () throws -> Void
    ) async throws -> [RollingPass.Token] {
        let start = Self.seconds(first)
        let tokens = try await onWhole(samples, when: mayRun)
            .map { $0.moved(by: start) }
        if ProcessInfo.processInfo.environment["AWAAZ_ROLLING_DEBUG"] != nil {
            let heard = tokens.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }.joined()
            let line = "whole window \(start)..\(Self.seconds(first + samples.count)): \(heard)\n"
            FileHandle.standardError.write(Data(line.utf8))
        }
        return tokens
    }

    // ADR 0002 D191
    private func onWhole(
        _ samples: [Float], when mayRun: () throws -> Void
    ) async throws -> [RollingPass.Token] {
        guard let whole else { throw RecognitionError.modelsPreparing }
        if wholeBusy {
            await withCheckedContinuation { wholeWaiting.append($0) }
        } else {
            wholeBusy = true
        }
        defer {
            if wholeWaiting.isEmpty {
                wholeBusy = false
            } else {
                wholeWaiting.removeFirst().resume()
            }
        }
        try mayRun()
        return try await whole.transcribeWithTimings(samples)
    }

    // ADR 0002 D182
    static func piece(of timings: [RollingPass.Token], lasting seconds: Double) -> HeardPiece {
        HeardPiece(
            words: RollingPass.heardWords(of: timings.map { $0.moved(until: seconds) })
        )
    }

    // ADR 0002 D88
    static func budgetLeft(_ budget: Duration?, since called: ContinuousClock.Instant) -> Duration?
    {
        budget.map { max(.zero, $0 - (ContinuousClock.now - called)) }
    }

    // ADR 0013 D453
    /// Has every take wait for the whole-take pass however long it runs, for the cleanup eval; the app never calls it.
    public func waitForWholeTake() {
        wholeTakeWait = nil
    }

    static func value<Value: Sendable>(
        of task: Task<Value?, Never>, within budget: Duration?,
        clock: any Clock<Duration> = ContinuousClock()
    ) async -> Value? {
        // ADR 0013 D453
        guard let budget else { return await task.value }
        return await Race.value(of: task) {
            try? await clock.sleep(for: budget)
            return true
        }
    }

    // ADR 0002 D166
    /// Sets the latency the next take starts with; a take in progress keeps its own.
    public func setLatency(_ latency: UnifiedLatency) {
        guard
            LiveUnifiedEngine.streamingEncoder(in: modelsDirectory, contextSuffix: latency.rawValue)
                != nil
        else { return }
        self.latency = latency
        if session == nil, let load, load.latency != latency { loadAgain() }
    }

    private func loadAgain() {
        release()
        beginLoad()
    }

    // ADR 0002 D89
    private func beginLoad() {
        let directory = modelsDirectory
        let latency = self.latency
        let loadLive = self.loadLive
        let task = Task(priority: .userInitiated) {
            try await loadLive(directory, latency)
        }
        load = Load(latency: latency, task: task)
        readiness.set(.preparing)
        Task {
            do {
                adopt(try await task.value, from: task)
            } catch {
                Log.parakeet.error("unified models failed to load: \(error)")
                guard load?.task == task else { return }
                load = nil
                readiness.set(.failed(String(describing: error)))
            }
        }
    }

    // ADR 0002 D90
    private func adopt(_ loaded: LiveUnifiedEngine, from task: Task<LiveUnifiedEngine, any Error>) {
        guard load?.task == task else { return }
        load?.engine = loaded
        readiness.set(.ready)
    }

    // ADR 0002 D95
    private func release() {
        guard let task = load?.task else { return }
        load = nil
        readiness.set(.preparing)
        Task.detached(priority: .utility) { _ = try? await task.value }
    }

    // ADR 0002 D91
    private func publish(
        _ text: String, tail: [RollingPass.Token] = [], new: [RollingPass.Token] = [],
        to take: Session
    ) {
        let now = ContinuousClock.now
        if let zero = take.audioZero {
            for word in new where word.text.hasPrefix(" ") {
                let frame = Int((word.start / 0.08).rounded())
                guard take.shownWords.insert(frame).inserted else { continue }
                take.wordLags.append((now - zero).seconds - word.start)
            }
        }
        let volatile = tail.map(\.text).joined()
        guard text + volatile != take.lastText else { return }
        take.lastText = text + volatile
        logStall(of: take, until: now)
        take.lastChange = (now, take.samples.count)
        var confidence: [Float] = []
        for token in tail {
            if token.text.hasPrefix(" ") || confidence.isEmpty {
                confidence.append(token.confidence)
            } else {
                confidence[confidence.count - 1] = min(
                    confidence[confidence.count - 1], token.confidence)
            }
        }
        take.continuation.yield(
            TranscriptUpdate(committed: text, volatile: volatile, volatileConfidence: confidence))
    }

    // ADR 0002 D43
    private func logStall(of take: Session, until now: ContinuousClock.Instant) {
        guard let last = take.lastChange, now - last.at > .milliseconds(1500) else { return }
        let loudest = AudioLevel.loudestWindow(
            of: Array(take.samples[last.fed...]), sampleRate: SpeechAudio.sampleRate)
        guard loudest >= AudioLevel.speechFloor else { return }
        Log.parakeet.notice(
            "unified live words held \((now - last.at).milliseconds) ms over a voice at \(loudest, format: .fixed(precision: 1), privacy: .public) dBFS, \(Self.seconds(take.samples.count), format: .fixed(precision: 1), privacy: .public) s into the take"
        )
    }

    // ADR 0002 D92
    private func logDrift(_ final: String, of take: Session, source: PastedPass) {
        let words = [take.lastText, final].map {
            $0.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        let lost = Set(words[0]).subtracting(words[1]).count
        let added = Set(words[1]).subtracting(words[0]).count
        guard lost + added > 0 else { return }
        Log.parakeet.notice(
            "unified \(source.rawValue, privacy: .public) text strays from the live words: \(lost) of \(words[0].count) live words gone, \(added) new"
        )
    }

    private func logLags(of take: Session) {
        let sorted = take.wordLags.sorted()
        guard !sorted.isEmpty else { return }
        let median = Int(sorted[sorted.count / 2] * 1000)
        let p90 = Int(sorted[sorted.count * 9 / 10] * 1000)
        Log.parakeet.notice(
            "unified \(take.latency.rawValue, privacy: .public) showed \(sorted.count) words a median \(median) ms after they were spoken, p90 \(p90) ms"
        )
    }

    // ADR 0002 D97
    @concurrent
    private static func loadWhole(from bundled: URL) async throws -> WholeUnifiedEngine {
        let started = ContinuousClock.now
        let engine = try await LoadRetry.standard.run(on: ContinuousClock()) {
            let engine = WholeUnifiedEngine()
            try await engine.loadModels(from: await ModelHome.settled(bundled))
            return engine
        }
        // ADR 0002 D98
        let loaded = ContinuousClock.now
        do {
            _ = try await engine.transcribeWithTimings(silence(1))
        } catch {
            Log.parakeet.error("unified whole-take warm-up failed: \(error)")
        }
        Log.parakeet.notice(
            "unified whole-take models loaded in \((loaded - started).milliseconds) ms, warm in \((ContinuousClock.now - loaded).milliseconds) ms"
        )
        return engine
    }

    // ADR 0002 D99
    @concurrent
    private static func load(
        from bundled: URL, latency: UnifiedLatency
    ) async throws -> LiveUnifiedEngine {
        let interval = Log.takes.beginInterval("unified load")
        defer { Log.takes.endInterval("unified load", interval) }
        let started = ContinuousClock.now
        let engine = try await LoadRetry.standard.run(on: ContinuousClock()) {
            let engine = LiveUnifiedEngine(config: latency.config)
            try await engine.loadModels(from: await ModelHome.settled(bundled))
            return engine
        }
        Log.parakeet.notice(
            "unified \(latency.rawValue, privacy: .public) loaded in \((ContinuousClock.now - started).milliseconds) ms"
        )
        return engine
    }
}

// ADR 0002 D165
/// How far behind the voice Unified commits words.
public enum UnifiedLatency: String, CaseIterable, Sendable {
    case seconds2 = "70_13_13"
    case seconds1 = "70_7_7"
    case millis640 = "70_7_1"
    case millis320 = "70_2_2"

    // ADR 0002 D164
    /// The default latency.
    public static let standard = UnifiedLatency.seconds1

    var config: UnifiedConfig {
        let frames = rawValue.split(separator: "_").compactMap { Int($0) }
        return UnifiedConfig(leftFrames: frames[0], chunkFrames: frames[1], rightFrames: frames[2])
    }
}

// ADR 0013 D453
/// Which pass's text a finished take pasted.
public enum PastedPass: String, Sendable {
    /// The whole-take pass started at release, over the audio up to then.
    case headStart = "head start"
    /// The whole-take pass over the whole take.
    case wholeTake = "whole take"
    /// The streaming pass, when no whole-take text came in time or none was heard.
    case streaming
    /// No voice and no live words, so the take pasted nothing.
    case quiet
}
