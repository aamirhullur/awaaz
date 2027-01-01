import AVFAudio
import AwaazAudio
import AwaazCore
import AwaazSpeech
import Foundation
import os

extension Duration {
    fileprivate var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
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
    static func trailingSilence(for latency: UnifiedLatency?) -> Double {
        latency == .millis320 ? 0.24 : 0.5
    }

    // ADR 0002 D38
    static let wholeTakeSilence = 0.3

    // ADR 0014 D100
    /// The recognizer for the models built into the app, or nil when the build has no Unified models.
    public static let bundled: UnifiedRecognizer? = {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let directory = resources.appending(path: "Models").appending(path: folderName)
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return nil
        }
        return UnifiedRecognizer(modelsDirectory: directory)
    }()

    /// Whether Unified hears `locale`: English only.
    public nonisolated static func hears(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    private struct Session {
        // ADR 0002 D39
        let id = UUID()
        // ADR 0002 D40
        var isCancelled = false
        // ADR 0002 D194
        var isHeard = false
        let continuation: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation
        let interval: OSSignpostIntervalState
        // ADR 0002 D41
        let engine: LiveUnifiedEngine
        var samples: [Float] = []
        // ADR 0002 D42
        var work: Task<Void, any Error>?
        var isWorking = false
        var fedEnds: [Int] = []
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
        var headStart: (heard: Int, pass: Task<RollingPass.Heard?, Never>)?
        var finishPass: Task<RollingPass.Heard?, Never>?
        var rolling: Rolling?
        // ADR 0002 D192
        var tokens: [RollingPass.Token] = []
    }

    private struct Rolling {
        var commit = RollingPass.Commit()
        // ADR 0002 D48
        var chain: Task<Void, Never>?
        // ADR 0002 D49
        var inFlight = false
        // ADR 0002 D50
        var failed = false
        // ADR 0002 D51
        var checkedAt = 0.0
        var triedAt = 0.0
        // ADR 0002 D195
        var next: Int?
    }

    private let modelsDirectory: URL
    private var session: Session?
    var isHearingLive: Bool { session?.isWorking == true }
    private var finishing: UUID?
    private var puttingAway: (take: UUID, done: Task<Void, Never>)?
    // ADR 0002 D52
    private(set) var cancelCalls = 0
    /// For each live word of the last finished take, seconds from spoken to first shown.
    public private(set) var lastWordLags: [Double] = []
    // ADR 0002 D192
    /// The words of the last finished take, as the pass whose text it returned heard them; nil when it returned none.
    public private(set) var lastFinishWords: [HeardWord]?
    // ADR 0002 D53
    private var usesRollingPass = false
    private var loading: Task<LiveUnifiedEngine, any Error>?
    // ADR 0002 D54
    private var engine: LiveUnifiedEngine?
    private var loadedLatency: UnifiedLatency?
    private var readiness = Readiness.preparing
    private var readinessWatchers: [UUID: AsyncStream<Readiness>.Continuation] = [:]
    // ADR 0002 D55
    private var wholeLoading: Task<any WholeTakeHearing, any Error>?
    // ADR 0002 D56
    private var whole: (any WholeTakeHearing)?
    // ADR 0002 D191
    private var wholeBusy = false
    // ADR 0002 D191
    private var wholeWaiting: [CheckedContinuation<Void, Never>] = []
    var wholeRunsWaiting: Int { wholeWaiting.count }
    var isRolling: Bool { session?.rolling?.inFlight == true }
    // ADR 0002 D57
    private var usesWholeTake = true
    // ADR 0013 D452
    private var listening: (sink: any ListenSink, clip: String)?
    // ADR 0013 D452
    private var listenedPasses: [Task<RollingPass.Heard?, Never>: ListenedPass] = [:]
    private var listened: [UUID: [(window: ListenWindow, from: Double)]] = [:]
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
        if session?.isHeard == true { await untilPutAway() }
        guard session == nil else { throw RecognitionError.alreadyRunning }
        guard Self.hears(locale) else { throw RecognitionError.localeUnsupported(locale) }
        if loadedLatency != latency {
            release()
        }
        if loading == nil {
            beginLoad(latency)
        }
        if usesWholeTake {
            beginWholeLoad()
        }
        guard let engine else {
            Log.parakeet.notice(
                "unified take refused, the \(self.latency.rawValue, privacy: .public) models are \(self.readiness == .preparing ? "still loading" : "not loaded", privacy: .public)"
            )
            throw RecognitionError.modelsPreparing
        }
        let (stream, continuation) = AsyncThrowingStream<TranscriptUpdate, any Error>.makeStream()
        Log.parakeet.info("unified take at \(self.latency.rawValue, privacy: .public)")
        session = Session(
            continuation: continuation,
            interval: Log.takes.beginInterval("unified"), engine: engine,
            rolling: usesRollingPass && usesWholeTake && whole != nil ? Rolling() : nil)
        return stream
    }

    /// The streaming models' state now.
    public var currentReadiness: Readiness { readiness }

    /// The streaming models' state now and at every change, for the app to say when a take would be refused.
    public func readinessUpdates() -> AsyncStream<Readiness> {
        let (stream, continuation) = AsyncStream<Readiness>.makeStream()
        let id = UUID()
        continuation.yield(readiness)
        readinessWatchers[id] = continuation
        continuation.onTermination = { _ in
            Task { await self.forgetReadinessWatcher(id) }
        }
        return stream
    }

    private func forgetReadinessWatcher(_ id: UUID) {
        readinessWatchers[id] = nil
    }

    private func setReadiness(_ state: Readiness) {
        guard state != readiness else { return }
        readiness = state
        for watcher in readinessWatchers.values {
            watcher.yield(state)
        }
    }

    // ADR 0002 D61
    private func checkForCut() {
        guard var current = session, var rolling = current.rolling, current.headStart == nil,
            !isRolling, !rolling.failed
        else { return }
        let seconds = Double(current.samples.count) / SpeechAudio.sampleRate
        guard seconds - rolling.checkedAt >= 0.1 else { return }
        rolling.checkedAt = seconds
        current.rolling = rolling
        session = current
        let isDue =
            if let next = rolling.next {
                next + RollingPass.windowSamples < current.samples.count
            } else {
                seconds - rolling.commit.until >= RollingPass.cutAfter
                    && seconds - rolling.triedAt >= RollingPass.cutRetry
            }
        if isDue {
            startRolling(end: current.samples.count)
        }
    }

    // ADR 0002 D62
    private func startRolling(end: Int) {
        guard var current = session, var rolling = current.rolling, let whole else { return }
        rolling.triedAt = Double(end) / SpeechAudio.sampleRate
        // ADR 0002 D195
        let full = rolling.next ?? RollingPass.fullWindowStart(after: rolling.commit)
        let isFull = full + RollingPass.windowSamples < end
        // ADR 0002 D63
        let first =
            isFull
            ? full
            : Int(
                (RollingPass.windowStart(ending: rolling.triedAt, after: rolling.commit)
                    * SpeechAudio.sampleRate)
                    .rounded(.down))
        let end = min(end, first + RollingPass.windowSamples)
        let startSeconds = Double(first) / SpeechAudio.sampleRate
        let endSeconds = Double(end) / SpeechAudio.sampleRate
        let slice = Array(current.samples[first..<end])
        rolling.inFlight = true
        let previous = rolling.chain
        let take = current.id
        rolling.chain = Task {
            await previous?.value
            let started = ContinuousClock.now
            let heard = try? await self.onWhole {
                try self.stillOwn(take)
                return try await whole.transcribeWithTimings(slice)
            }
            self.absorb(
                heard, into: take, windowStart: startSeconds, end: endSeconds,
                full: isFull ? first : nil, began: started)
        }
        current.rolling = rolling
        session = current
    }

    // ADR 0002 D64
    private func absorb(
        _ heard: WholeUnifiedEngine.TranscriptionWithTimings?, into take: UUID,
        windowStart: Double, end: Double, full: Int?, began: ContinuousClock.Instant
    ) {
        guard var current = session, current.id == take, !current.isCancelled,
            var rolling = current.rolling
        else { return }
        rolling.inFlight = false
        defer {
            current.rolling = rolling
            session = current
        }
        guard let heard else {
            rolling.failed = true
            Log.parakeet.error("unified rolling pass failed, the release hears the whole take")
            return
        }
        let tokens = heard.tokenTimings.map { RollingPass.Token($0, offset: windowStart) }
        let before = rolling.commit
        Self.debug(
            "rolling window \(windowStart)..\(end) boundary \(before.boundary): "
                + tokens.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }.joined())
        if rolling.next == nil, let cut = RollingPass.cut(tokens, ending: end, after: before) {
            rolling.commit = cut
        } else if let full {
            // ADR 0002 D195
            let (commit, next) = RollingPass.goOn(from: full, after: before, hearing: tokens)
            rolling.commit = commit
            rolling.next = next
        }
        Log.parakeet.notice(
            "unified rolling pass heard \(end - windowStart, format: .fixed(precision: 1), privacy: .public) s in \((ContinuousClock.now - began).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, committed to \(rolling.commit.until, format: .fixed(precision: 2), privacy: .public) s: \(rolling.commit.text.count - before.text.count) characters"
        )
    }

    // ADR 0002 D65
    private static func debug(_ line: @autoclosure () -> String) {
        guard ProcessInfo.processInfo.environment["AWAAZ_ROLLING_DEBUG"] != nil else { return }
        FileHandle.standardError.write(Data((line() + "\n").utf8))
    }

    public func feed(_ buffer: CapturedBuffer) async {
        // ADR 0002 D66
        guard let manager = session?.engine, let take = session?.id, session?.isCancelled == false
        else { return }
        let pcm = buffer.buffer
        guard let channel = pcm.floatChannelData?[0] else { return }
        let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
        // ADR 0002 D67
        session?.samples.append(contentsOf: chunk)
        if session?.audioZero == nil {
            session?.audioZero = .now - .seconds(Double(chunk.count) / SpeechAudio.sampleRate)
        }
        let end = session?.samples.count ?? 0
        session?.fedEnds.append(end)
        if !isHearingLive {
            let previous = session?.work
            session?.isWorking = true
            session?.work = Task {
                try await previous?.value
                while let samples = try self.nextFed(of: take) {
                    try await self.hearLive(samples, of: take, on: manager)
                }
            }
        }
        if session?.rolling != nil {
            checkForCut()
        }
    }

    // ADR 0002 D179
    private func nextFed(of take: UUID) throws -> [Float]? {
        try stillHears(take)
        guard let current = session, current.worked < current.fedEnds.count else {
            session?.isWorking = false
            return nil
        }
        let start = current.worked == 0 ? 0 : current.fedEnds[current.worked - 1]
        session?.worked += 1
        return Array(current.samples[start..<current.fedEnds[current.worked]])
    }

    private func hearLive(
        _ samples: [Float], of take: UUID, on manager: LiveUnifiedEngine
    ) async throws {
        guard let audio = Self.buffer(of: samples) else { return }
        try await manager.appendAudio(audio)
        try await manager.processBufferedAudio()
        let timings = await manager.consumeTokenTimings()
        // ADR 0002 D192
        keep(timings, of: take)
        // ADR 0002 D194
        try stillHears(take)
        let spoken = timings.filter { $0.token.hasPrefix(" ") }
        let none: (text: String, wordStarts: [Double], confidence: [Float]) = ("", [], [])
        let peeked = showsTail ? (try? await manager.peek()) ?? none : none
        publish(
            await manager.getPartialTranscript(), tail: peeked.text,
            confidence: peeked.confidence,
            words: spoken.map(\.startTime) + peeked.wordStarts)
    }

    // ADR 0002 D68
    public func released() async {
        guard var current = session, current.headStart == nil,
            Self.voice(in: current.samples) != .faint || !current.shownWords.isEmpty,
            let pass = wholeTakePass(over: current.samples)
        else { return }
        current.headStart = (current.samples.count, pass)
        session = current
    }

    // ADR 0002 D69
    static func isQuiet(_ tail: ArraySlice<Float>, after body: ArraySlice<Float>) -> Bool {
        guard !tail.isEmpty else { return true }
        let loudest = AudioLevel.loudestWindow(of: Array(tail), sampleRate: SpeechAudio.sampleRate)
        if loudest < AudioLevel.speechFloor { return true }
        // ADR 0002 D70
        let frame = Int(SpeechAudio.sampleRate / 50)
        var levels: [Float] = []
        var start = body.startIndex
        while start + frame <= body.endIndex {
            let power = body[start..<(start + frame)].reduce(0) { $0 + $1 * $1 } / Float(frame)
            if power > 1e-10 { levels.append(10 * log10(power)) }
            start += frame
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

    private func keep(_ timings: [TokenTiming], of take: UUID) {
        guard owns(take) else { return }
        session?.tokens += timings.map { RollingPass.Token($0) }
    }

    // ADR 0002 D73
    private func owns(_ take: UUID) -> Bool {
        session?.id == take && session?.isCancelled == false
    }

    // ADR 0002 D74
    private func stillOwn(_ take: UUID) throws {
        guard owns(take) else { throw CancellationError() }
    }

    // ADR 0002 D194
    private func stillHears(_ take: UUID) throws {
        guard owns(take), session?.isHeard == false else { throw CancellationError() }
    }

    public func finish() async throws -> String {
        guard let current = session, !current.isCancelled else {
            throw RecognitionError.notStarted
        }
        lastPasted = nil
        finishing = current.id
        lastFinishWords = nil
        var wholeTake: Task<RollingPass.Heard?, Never>?
        defer {
            if finishing == current.id { finishing = nil }
            // ADR 0002 D180
            current.headStart?.pass.cancel()
            wholeTake?.cancel()
            Log.takes.endInterval("unified", current.interval)
        }
        do {
            let called = ContinuousClock.now
            let voice = Self.voice(in: current.samples)
            let early = current.headStart.flatMap {
                Self.isQuiet(current.samples[$0.heard...], after: current.samples[..<$0.heard])
                    ? $0 : nil
            }
            // ADR 0002 D191
            if early == nil { current.headStart?.pass.cancel() }
            // ADR 0002 D194
            if voice == .clear || !current.shownWords.isEmpty,
                let pass = early?.pass ?? wholeTakePass(over: current.samples)
            {
                wholeTake = pass
                // ADR 0002 D180
                session?.finishPass = pass
                let live = current.work
                let heard = await Self.value(of: pass) {
                    if case .failure? = await live?.result { false } else { true }
                }
                if let heard {
                    try stillOwn(current.id)
                    Log.parakeet.notice(
                        "unified whole take: used before the live words caught up, ready \((ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms after capture ended"
                    )
                    lastWordLags = session?.wordLags ?? current.wordLags
                    Self.logLags(session?.wordLags ?? current.wordLags, latency: loadedLatency)
                    logDrift(heard.text, source: "whole take")
                    lastPasted = early == nil ? .wholeTake : .headStart
                    session?.isHeard = true
                    return await end(heard.text, of: current, words: heard.words)
                }
            }
            try await current.work?.value
            try stillOwn(current.id)
            // ADR 0002 D75
            let shownLive = !(session?.shownWords.isEmpty ?? true)
            let trusted = voice == .clear || shownLive
            wholeTake =
                voice == .faint && !shownLive
                ? nil : wholeTake ?? early?.pass ?? wholeTakePass(over: current.samples)
            // ADR 0002 D180
            session?.finishPass = wholeTake
            let manager = current.engine
            if voice == .faint, !shownLive {
                Log.parakeet.notice(
                    "unified heard no voice, loudest \(AudioLevel.loudestWindow(of: current.samples, sampleRate: SpeechAudio.sampleRate), format: .fixed(precision: 1), privacy: .public) dBFS and no words live: the take ends with nothing"
                )
                lastPasted = .quiet
                await fileListened(nil)
                return await end("", of: current)
            }
            if trusted, let early,
                let heard = await Self.value(
                    of: early.pass, within: Self.budgetLeft(wholeTakeWait, since: called))
            {
                try stillOwn(current.id)
                // ADR 0002 D76
                Log.parakeet.notice(
                    "unified whole take: head start used, \(Double(current.samples.count - early.heard) / SpeechAudio.sampleRate * 1000, format: .fixed(precision: 0), privacy: .public) ms of quiet tail, ready \((ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms after capture ended"
                )
                lastWordLags = session?.wordLags ?? current.wordLags
                Self.logLags(session?.wordLags ?? current.wordLags, latency: loadedLatency)
                logDrift(heard.text, source: "head start")
                lastPasted = .headStart
                await fileListened(early.pass)
                return await end(heard.text, of: current, words: heard.words)
            }
            try stillOwn(current.id)
            let caughtUp = ContinuousClock.now
            if let silence = Self.silence(seconds: Self.trailingSilence(for: loadedLatency)) {
                try await manager.appendAudio(silence)
                try stillOwn(current.id)
                try await manager.processBufferedAudio()
                try stillOwn(current.id)
            }
            let padded = ContinuousClock.now
            var text = try await manager.finish().trimmingCharacters(in: .whitespacesAndNewlines)
            try stillOwn(current.id)
            // ADR 0002 D192
            keep(await manager.consumeTokenTimings(), of: current.id)
            var words: [HeardWord]?
            Log.parakeet.notice(
                "unified finish: caught up in \((caughtUp - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, silence in \((padded - caughtUp).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, last window in \((ContinuousClock.now - padded).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
            )
            lastWordLags = session?.wordLags ?? current.wordLags
            Self.logLags(session?.wordLags ?? current.wordLags, latency: loadedLatency)
            var pasted = PastedPass.streaming
            if let wholeTake {
                let streamed = ContinuousClock.now
                let heard = await Self.value(
                    of: wholeTake, within: Self.budgetLeft(wholeTakeWait, since: called))
                try stillOwn(current.id)
                Log.parakeet.notice(
                    "unified whole take: \(heard == nil ? "not used" : "used", privacy: .public), waited \((ContinuousClock.now - streamed).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms past the streaming finish, \((ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms since release"
                )
                // ADR 0002 D77
                if let heard, trusted || !text.isEmpty {
                    logDrift(heard.text, source: "whole take")
                    text = heard.text
                    words = heard.words
                    pasted = early == nil ? .wholeTake : .headStart
                }
            }
            lastPasted = pasted
            await fileListened(pasted == .streaming ? nil : wholeTake)
            return await end(
                text, of: current,
                words: words ?? RollingPass.heardWords(of: session?.tokens ?? []))
        } catch {
            // ADR 0002 D78
            guard owns(current.id) else {
                Log.parakeet.notice("unified finish abandoned: its take was cancelled")
                throw RecognitionError.analyzerFailed(String(describing: error))
            }
            current.continuation.finish(throwing: error)
            session = nil
            release()
            beginLoad(latency)
            Log.parakeet.error("unified recognition failed: \(error)")
            throw RecognitionError.analyzerFailed(String(describing: error))
        }
    }

    // ADR 0002 D79
    private func end(_ text: String, of take: Session, words: [HeardWord]? = nil) async -> String {
        guard owns(take.id) else { return text }
        lastFinishWords = words
        // ADR 0002 D192
        Log.parakeet.info(
            "unified finish words: \(words.map { String($0.count) } ?? "none", privacy: .public)")
        publish(text)
        session?.continuation.finish()
        let away = putAway(take)
        // ADR 0002 D194
        if session?.isHeard == false { await away.value }
        return text
    }

    // ADR 0002 D168
    /// Ends the take without its words, cancelling a finish still in flight.
    public func cancel() async {
        cancelCalls += 1
        guard let current = session else { return }
        // ADR 0002 D80
        if !current.isCancelled, puttingAway?.take != current.id {
            session?.isCancelled = true
            current.work?.cancel()
            // ADR 0002 D180
            current.headStart?.pass.cancel()
            current.finishPass?.cancel()
            current.continuation.finish()
            // ADR 0002 D81
            if finishing != current.id {
                Log.takes.endInterval("unified", current.interval)
            }
        }
        await putAway(current).value
    }

    // ADR 0002 D194
    /// Waits for the engine of a take whose text `finish` gave before the live words caught up.
    public func untilPutAway() async {
        await puttingAway?.done.value
    }

    // ADR 0002 D82
    private func putAway(_ take: Session) -> Task<Void, Never> {
        if let putting = puttingAway, putting.take == take.id { return putting.done }
        let done = Task {
            let live = await take.work?.result
            // ADR 0002 D194
            if owns(take.id), case .failure(let error)? = live, !(error is CancellationError) {
                Log.parakeet.error("unified live words failed after the answer: \(error)")
                release()
                beginLoad(latency)
            } else {
                await recycle(take.engine)
            }
            if puttingAway?.take == take.id { puttingAway = nil }
            if session?.id == take.id { session = nil }
        }
        puttingAway = (take.id, done)
        return done
    }

    // ADR 0002 D167
    /// Loads the current latency's models and the whole-take pass's, and waits for both.
    public func warmUp() async {
        if loading == nil {
            beginLoad(latency)
        }
        if usesWholeTake {
            beginWholeLoad()
        }
        // ADR 0002 D83
        if let task = loading, let loaded = try? await task.value {
            adopt(loaded, from: task)
        }
        if let wholeLoading, let loaded = try? await wholeLoading.value {
            whole = loaded
        }
    }

    /// Turns the whole-take pass on or off from the next take, loading its models when on.
    public func setWholeTake(_ uses: Bool) {
        usesWholeTake = uses
        if uses {
            beginWholeLoad()
        }
    }

    /// Turns the rolling pass on or off from the next take.
    public func setRollingPass(_ uses: Bool) {
        usesRollingPass = uses
    }

    /// Whether the build carries the whole-take pass's encoder.
    public nonisolated var hasWholeTakeModels: Bool {
        let encoder = modelsDirectory.appending(
            path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8))
        return FileManager.default.fileExists(atPath: encoder.path(percentEncoded: false))
    }

    // ADR 0002 D84
    private func beginWholeLoad() {
        guard wholeLoading == nil, hasWholeTakeModels else { return }
        let directory = modelsDirectory
        let streaming = loading
        let load = loadWhole
        // ADR 0002 D4
        let task = Task(priority: .userInitiated) {
            _ = try? await streaming?.value
            return try await load(directory)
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
    private func wholeTakePass(over samples: [Float]) -> Task<RollingPass.Heard?, Never>? {
        guard usesWholeTake, let whole, !samples.isEmpty else { return nil }
        let samples =
            samples
            + [Float](repeating: 0, count: Int(Self.wholeTakeSilence * SpeechAudio.sampleRate))
        let rolling = session?.rolling
        let listening = listening
        let pass = UUID()
        let task = Task {
            let started = ContinuousClock.now
            do {
                // ADR 0002 D86
                await rolling?.chain?.value
                let hear: (Range<Int>) async throws -> [RollingPass.Token] = { range in
                    try Task.checkCancellation()
                    let offset = Double(range.lowerBound) / SpeechAudio.sampleRate
                    let heard = try await self.onWhole {
                        try Task.checkCancellation()
                        // ADR 0013 D452
                        if listening != nil { return try await whole.listen(Array(samples[range])) }
                        return try await whole.transcribeWithTimings(Array(samples[range]))
                    }
                    if listening != nil, let window = heard.listened {
                        await self.keepListened(window, from: offset, pass: pass)
                    }
                    let tokens = heard.tokenTimings.map { RollingPass.Token($0, offset: offset) }
                    Self.debug(
                        "whole window \(offset)..\(Double(range.upperBound) / SpeechAudio.sampleRate): "
                            + tokens.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }
                            .joined())
                    return tokens
                }
                let end = Double(samples.count) / SpeechAudio.sampleRate
                if let rolling = self.session?.rolling, !rolling.failed {
                    // ADR 0002 D195
                    let first =
                        rolling.next
                        ?? Int(
                            (RollingPass.windowStart(ending: end, after: rolling.commit)
                                * SpeechAudio.sampleRate).rounded(.down))
                    let start = Double(first) / SpeechAudio.sampleRate
                    let heard = try await RollingPass.hear(
                        from: first, to: samples.count,
                        after: rolling.commit, window: hear)
                    Log.parakeet.notice(
                        "unified rolling release heard \(end - start, format: .fixed(precision: 1), privacy: .public) s of \(end, format: .fixed(precision: 1), privacy: .public) in \((ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
                    )
                    return heard.text.isEmpty ? nil : heard
                }
                // ADR 0002 D87
                let heard = try await RollingPass.hear(
                    from: 0, to: samples.count, after: RollingPass.Commit(), window: hear)
                Log.parakeet.notice(
                    "unified whole take heard \(end, format: .fixed(precision: 1), privacy: .public) s in \((ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
                )
                return heard.text.isEmpty ? nil : heard
            } catch is CancellationError {
                Log.parakeet.notice(
                    "unified whole take stopped \((ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms in: its take was cancelled"
                )
                return nil
            } catch {
                Log.parakeet.error("unified whole take failed: \(error)")
                return nil
            }
        }
        if let listening {
            listenedPasses[task] = ListenedPass(
                id: pass, sink: listening.sink, clip: listening.clip)
        }
        return task
    }

    // ADR 0013 D452
    private struct ListenedPass {
        let id: UUID
        let sink: any ListenSink
        let clip: String
    }

    // ADR 0013 D452
    private func keepListened(_ window: ListenWindow, from start: Double, pass: UUID) {
        listened[pass, default: []].append((window, start))
    }

    // ADR 0013 D452
    private func fileListened(_ pasted: Task<RollingPass.Heard?, Never>?) async {
        let kept = pasted.flatMap { listenedPasses[$0] }
        let windows = kept.flatMap { listened[$0.id] } ?? []
        listenedPasses = [:]
        listened = [:]
        guard let kept else { return }
        for entry in windows {
            await kept.sink.heard(entry.window, clip: kept.clip, from: entry.from)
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
        try Task.checkCancellation()
        guard session == nil else { throw RecognitionError.alreadyRunning }
        let seconds = Double(samples.count) / SpeechAudio.sampleRate
        guard samples.count <= RollingPass.windowSamples else {
            throw RecognitionError.pieceTooLong(seconds: seconds)
        }
        guard let whole else { throw RecognitionError.modelsPreparing }
        guard !samples.isEmpty else { return HeardPiece(words: []) }
        let padding = min(
            Int(Self.wholeTakeSilence * SpeechAudio.sampleRate),
            RollingPass.windowSamples - samples.count)
        let padded = samples + [Float](repeating: 0, count: padding)
        let heard: WholeUnifiedEngine.TranscriptionWithTimings
        do {
            heard = try await onWhole {
                try Task.checkCancellation()
                guard session == nil else { throw RecognitionError.alreadyRunning }
                return try await whole.transcribeWithTimings(padded)
            }
        } catch {
            try Task.checkCancellation()
            throw error
        }
        try Task.checkCancellation()
        return Self.piece(of: heard.tokenTimings, lasting: seconds)
    }

    // ADR 0002 D191
    private func onWhole(
        _ run: () async throws -> WholeUnifiedEngine.TranscriptionWithTimings
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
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
        return try await run()
    }

    // ADR 0002 D182
    static func piece(of timings: [TokenTiming], lasting seconds: Double) -> HeardPiece {
        HeardPiece(
            words: RollingPass.heardWords(of: timings.map { RollingPass.Token($0, until: seconds) })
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
        return await value(of: task) {
            try? await clock.sleep(for: budget)
            return true
        }
    }

    // ADR 0002 D194
    static func value<Value: Sendable>(
        of task: Task<Value?, Never>, orUntil ends: @escaping @Sendable () async -> Bool
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Value?, Never>?>(
                initialState: continuation)
            let resume: @Sendable (Value?) -> Void = { value in
                pending.withLock { waiting in
                    waiting?.resume(returning: value)
                    waiting = nil
                }
            }
            Task { resume(await task.value) }
            Task {
                if await ends() { resume(nil) }
            }
        }
    }

    // ADR 0002 D166
    /// Sets the latency the next take starts with; a take in progress keeps its own.
    public func setLatency(_ latency: UnifiedLatency) {
        guard hasModels(for: latency) else { return }
        self.latency = latency
        if session == nil, loading != nil, loadedLatency != latency {
            release()
            beginLoad(latency)
        }
    }

    /// Whether the build carries the encoder for `latency`.
    public nonisolated func hasModels(for latency: UnifiedLatency) -> Bool {
        LiveUnifiedEngine.streamingEncoder(in: modelsDirectory, contextSuffix: latency.rawValue)
            != nil
    }

    // ADR 0002 D89
    @discardableResult
    private func beginLoad(_ latency: UnifiedLatency) -> Task<LiveUnifiedEngine, any Error> {
        let directory = modelsDirectory
        let load = loadLive
        let task = Task(priority: .userInitiated) {
            try await load(directory, latency)
        }
        loading = task
        loadedLatency = latency
        setReadiness(.preparing)
        Task {
            do {
                adopt(try await task.value, from: task)
            } catch {
                guard loading == task else { return }
                loading = nil
                loadedLatency = nil
                setReadiness(.failed(String(describing: error)))
            }
        }
        return task
    }

    // ADR 0002 D90
    private func adopt(_ loaded: LiveUnifiedEngine, from task: Task<LiveUnifiedEngine, any Error>) {
        guard loading == task else { return }
        engine = loaded
        setReadiness(.ready)
    }

    // ADR 0002 D91
    private func publish(
        _ text: String, tail: String = "", confidence: [Float] = [], words: [TimeInterval] = []
    ) {
        guard var current = session else { return }
        if let zero = current.audioZero {
            let now = (ContinuousClock.now - zero).seconds
            for start in words {
                let frame = Int((start / 0.08).rounded())
                guard current.shownWords.insert(frame).inserted else { continue }
                current.wordLags.append(now - start)
            }
        }
        let shown = text + tail
        guard shown != current.lastText else {
            session = current
            return
        }
        current.lastText = shown
        if let last = current.lastChange, ContinuousClock.now - last.at > Self.stallAfter {
            let gap = current.samples[min(last.fed, current.samples.count)...]
            let loudest = AudioLevel.loudestWindow(
                of: Array(gap), sampleRate: SpeechAudio.sampleRate)
            if loudest >= AudioLevel.speechFloor {
                Log.parakeet.notice(
                    "unified live words held \((ContinuousClock.now - last.at).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms over a voice at \(loudest, format: .fixed(precision: 1), privacy: .public) dBFS, \(Double(current.samples.count) / SpeechAudio.sampleRate, format: .fixed(precision: 1), privacy: .public) s into the take"
                )
            }
        }
        current.lastChange = (ContinuousClock.now, current.samples.count)
        session = current
        current.continuation.yield(
            TranscriptUpdate(committed: text, volatile: tail, volatileConfidence: confidence))
    }

    static let stallAfter: Duration = .milliseconds(1500)

    // ADR 0002 D92
    private func logDrift(_ final: String, source: String) {
        guard let shown = session?.lastText else { return }
        let live = shown.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let pasted = final.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let lost = Set(live).subtracting(pasted).count
        let added = Set(pasted).subtracting(live).count
        guard lost + added > 0 else { return }
        Log.parakeet.notice(
            "unified \(source, privacy: .public) text strays from the live words: \(lost) of \(live.count) live words gone, \(added) new"
        )
    }

    // ADR 0002 D93
    private var showsTail = false

    /// Turns the greyed words on or off from the next update.
    public func setShowsTail(_ shows: Bool) {
        showsTail = shows
    }

    // ADR 0013 D452
    /// Hands the whole-take pass's per-word numbers to `sink` under `clip`, until set to nil.
    public func setListening(_ sink: (any ListenSink)?, clip: String) {
        listening = sink.map { ($0, clip) }
    }

    // ADR 0002 D94
    private func recycle(_ manager: LiveUnifiedEngine) async {
        do {
            try await manager.reset()
        } catch {
            Log.parakeet.error("unified reset failed, loading again: \(error)")
            release()
            beginLoad(latency)
        }
    }

    // ADR 0002 D95
    private func release() {
        guard let loading else { return }
        self.loading = nil
        engine = nil
        loadedLatency = nil
        setReadiness(.preparing)
        Task.detached(priority: .utility) {
            if let manager = try? await loading.value {
                await manager.cleanup()
            }
        }
    }

    private static func logLags(_ lags: [Double], latency: UnifiedLatency?) {
        guard !lags.isEmpty else { return }
        let sorted = lags.sorted()
        let median = Int(sorted[sorted.count / 2] * 1000)
        let p90 = Int(sorted[min(sorted.count - 1, sorted.count * 9 / 10)] * 1000)
        Log.parakeet.notice(
            "unified \(latency?.rawValue ?? "?", privacy: .public) showed \(lags.count) words a median \(median) ms after they were spoken, p90 \(p90) ms"
        )
    }

    private static func silence(seconds: Double) -> AVAudioPCMBuffer? {
        buffer(of: [Float](repeating: 0, count: Int(seconds * SpeechAudio.sampleRate)))
    }

    // ADR 0002 D96
    private static func buffer(of samples: [Float]) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(samples.count)
        guard frames > 0,
            let buffer = AVAudioPCMBuffer(pcmFormat: CaptureStream.format, frameCapacity: frames),
            let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        samples.withUnsafeBufferPointer {
            guard let base = $0.baseAddress else { return }
            channel.update(from: base, count: samples.count)
        }
        return buffer
    }

    // ADR 0002 D97
    @concurrent
    private static func loadWhole(from bundled: URL) async throws -> WholeUnifiedEngine {
        let started = ContinuousClock.now
        let manager = try await LoadRetry.standard.run(
            on: ContinuousClock(),
            failed: { error, attempt in
                Log.parakeet.error(
                    "unified whole-take models failed to load, attempt \(attempt), trying again: \(error)"
                )
            }
        ) {
            let manager = WholeUnifiedEngine()
            try await manager.loadModels(from: await ModelHome.settled(bundled))
            return manager
        }
        // ADR 0002 D98
        let loaded = ContinuousClock.now
        do {
            _ = try await manager.transcribe(
                [Float](repeating: 0, count: Int(SpeechAudio.sampleRate)))
        } catch {
            Log.parakeet.error("unified whole-take warm-up failed: \(error)")
        }
        Log.parakeet.notice(
            "unified whole-take models loaded in \((loaded - started).seconds, format: .fixed(precision: 1), privacy: .public) s, warm in \((ContinuousClock.now - loaded).seconds, format: .fixed(precision: 1), privacy: .public) s"
        )
        return manager
    }

    // ADR 0002 D99
    @concurrent
    private static func load(
        from bundled: URL, latency: UnifiedLatency
    ) async throws -> LiveUnifiedEngine {
        let interval = Log.takes.beginInterval("unified load")
        defer { Log.takes.endInterval("unified load", interval) }
        let started = ContinuousClock.now
        do {
            let manager = try await LoadRetry.standard.run(
                on: ContinuousClock(),
                failed: { error, attempt in
                    Log.parakeet.error(
                        "unified models failed to load, attempt \(attempt), trying again: \(error)"
                    )
                }
            ) {
                let manager = LiveUnifiedEngine(config: latency.config)
                try await manager.loadModels(from: await ModelHome.settled(bundled))
                return manager
            }
            Log.parakeet.notice(
                "unified \(latency.rawValue, privacy: .public) loaded in \((ContinuousClock.now - started).seconds, format: .fixed(precision: 1), privacy: .public) s"
            )
            return manager
        } catch {
            Log.parakeet.error("unified models failed to load: \(error)")
            throw error
        }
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
