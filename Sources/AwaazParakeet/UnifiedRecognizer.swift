import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import os

extension Duration {
    fileprivate var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// The live engine for English in both apps: Parakeet Unified 0.6B streaming on CoreML,
/// hearing the take as capture delivers it, so the preview and the pasted text come from one
/// model. On 537 real takes it missed 4.2 percent of words to the shipped pipeline's 5.5, and
/// 12.6 percent on takes of 3 s or less to 27.3.
///
/// Words are committed `latency` behind the voice, 1.12 s by default; the menu switches it
/// for the next take. At release it pads a little silence (`trailingSilence(for:)`) and finishes
/// the last window, about 60 ms at real time pace whatever the take's length. English only.
///
/// A take with no voice in it ends with nothing: both passes hear a word or two in a silent
/// take, "Yeah." or "Uh", and that was pasted. How loud a take got (`voice(in:)`) and whether
/// streaming showed words live decide: a whisper is as quiet as a tap, but shows its words.
///
/// At release the whole take is heard once more, by the same model's full-attention encoder,
/// and that is the take's text: streaming hears each word with the 80 ms after it at the
/// standard latency, the whole-take pass with all the take around it. On 120 real takes
/// (2026-10-07, against Whisper large v3) it got 4.0 percent of words wrong to streaming's
/// 5.0, and wrote "and productionalizing" where streaming wrote "unproductionalizing". It runs
/// beside the streaming finish, and the streaming text stands when the pass is not loaded yet,
/// fails, hears nothing or is not done `wholeTakeBudget` after capture ends.
///
/// The pass starts at the release, on what was heard by then, while capture still hears the
/// take's tail. When that tail turns out quiet, as it is when the voice stopped before the key
/// did, the early pass heard every word and is the take's text the moment capture ends, with no
/// streaming finish to wait for. Quiet is judged against the take itself (`isQuiet`): on the
/// same 120 takes, cut 190 ms short, that held for 90 of them and got the same 4.0 percent of
/// words wrong. A tail with a voice in it is heard again whole.
///
/// The "Hear long takes as you go" setting hears a long take whole as it goes instead
/// (`RollingPass`): every 12 s the last 15 s are heard and the words up to a gap committed, so
/// the release hears one window whatever the take's length. On the same 120 takes, released at
/// the last buffer as a settled voice is, it got the same 3.9 percent wrong, the same words on
/// every take under 12 s, and on takes over 20 s waited at most 202 ms after the release to the
/// whole-take pass's 349 (2026-10-08). On by default since 2026-10-27,
/// after weeks of it in Awaaz Dev.
///
/// The models stay loaded between takes, reset after each, and load again only when the latency
/// changes or a take failed. Loading them for every take, as v3's final pass did, cost 0.2 s when
/// the system kept their compiled form, but macOS purges that cache when the disk runs low, and
/// then the press that loads them waits 8 to 20 s for the Neural Engine to compile the encoder
/// again (2026-10-04, with 16 GB free). Loaded, they cost the app little memory: the weights are
/// mapped from disk.
///
/// A take starts only on loaded models. One that arrives while they load is refused with
/// `RecognitionError.modelsPreparing`, and the app says so, rather than waiting: ten takes once
/// waited up to six minutes on a first compile of new models (2026-10-20, the pill stuck on
/// Writing, every word lost). `readinessUpdates()` tells the app when the models are ready, and
/// script/run.sh and script/release.sh prewarm them (`--prewarm`) before the app opens, so the
/// wait is seen only after a macOS update or a purge of the compile cache.
public actor UnifiedRecognizer: SpeechRecognizing {
    /// Whether the streaming models are loaded: a take may start only when `ready`.
    public enum Readiness: Equatable, Sendable {
        case preparing
        case ready
        case failed(String)
    }

    /// The folder the models sit in, inside the app bundle's Resources/Models.
    public static let folderName = "parakeet-unified-en-0.6b"
    /// Seconds of silence after the take so the decoder hears its last word out, each 160 ms
    /// of it one more encoder step at release. On 99 takes cut where the release now ends them,
    /// the fastest encoder kept every word of every take of more than one word with 0.16 s and
    /// 0.24 s, and lost the end of a last word with 0.08 s ("work tree" as "work t") and with
    /// none ("Merge it" as "Merge"); 0.24 s keeps a margin. The slower encoders hold more
    /// look-ahead back for the last window and keep the 0.5 s they were measured with.
    static func trailingSilence(for latency: UnifiedLatency?) -> Double {
        latency == .millis320 ? 0.24 : 0.5
    }

    /// Seconds of silence after the audio the whole-take pass hears, for the same reason: with
    /// none it dropped a short last word ending right at the release ("Catch me up" as "Catch
    /// me", 4 of 8 takes on 2026-10-27), and 0.3 s heard it on all 6 recordings that lost it.
    static let wholeTakeSilence = 0.3

    /// The recognizer for the models built into the app, or nil when the build has no Unified
    /// models (a build made with AWAAZ_NO_MODELS=1).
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
        /// Tells the take apart from the next: a finish the coordinator abandoned ends only
        /// its own.
        let id = UUID()
        /// Set by `cancel` while the session is still being put away.
        var isCancelled = false
        let continuation: AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation
        let interval: OSSignpostIntervalState
        /// The loaded models the take runs on, held by the take so a release or a latency change
        /// meanwhile never pulls them from under it.
        let engine: LiveUnifiedEngine
        /// The take's audio, for the whole-take pass and its level.
        var samples: [Float] = []
        /// The work fed so far, chained so buffers reach the engine in the order they came.
        var work: Task<Void, any Error>?
        var lastText = ""
        /// When the shown words last changed, and how much of the take had been fed then: a
        /// long gap with a voice in it is the live words stalling.
        var lastChange: (at: ContinuousClock.Instant, fed: Int)?
        /// When the take's first audio was spoken: its first buffer's arrival less its length.
        var audioZero: ContinuousClock.Instant?
        /// For each word shown live, seconds from when it was spoken to when it was first shown,
        /// greyed or committed.
        var wordLags: [Double] = []
        /// The words already counted in `wordLags`, by their start in 80 ms frames.
        var shownWords: Set<Int> = []
        /// The whole-take pass begun at the release, and how many samples it heard.
        var headStart: (heard: Int, pass: Task<String?, Never>)?
        /// The rolling pass's state; nil when the take runs without it.
        var rolling: Rolling?
    }

    /// A long take heard whole as it goes (`RollingPass`).
    private struct Rolling {
        var commit = RollingPass.Commit()
        /// The passes so far, chained so each window joins the commit of the one before.
        var chain: Task<Void, Never>?
        /// Whether a pass is running: one at a time.
        var inFlight = false
        /// Whether a pass failed: the take then falls back to the whole-take pass at release.
        var failed = false
        /// Seconds into the take the cut check last ran, and the last pass began.
        var checkedAt = 0.0
        var triedAt = 0.0
    }

    private let modelsDirectory: URL
    private var session: Session?
    /// The session whose `finish` is in flight, if one is.
    private var finishing: UUID?
    /// The session, ended or cancelled, whose models are being put away, and the work doing it.
    private var puttingAway: (take: UUID, done: Task<Void, Never>)?
    /// How many times `cancel` was called, for tests to know one is under way.
    private(set) var cancelCalls = 0
    /// For each live word of the last finished take, seconds from spoken to first shown.
    public private(set) var lastWordLags: [Double] = []
    /// Whether a long take is heard whole as it goes (`RollingPass`), so the release hears
    /// only its last stretch; the app turns it on from Settings.
    private var usesRollingPass = false
    private var loading: Task<LiveUnifiedEngine, any Error>?
    /// The streaming models once `loading` finished, which is when a take may start.
    private var engine: LiveUnifiedEngine?
    /// The latency the loaded or loading models were built for.
    private var loadedLatency: UnifiedLatency?
    private var readiness = Readiness.preparing
    private var readinessWatchers: [UUID: AsyncStream<Readiness>.Continuation] = [:]
    /// The whole-take pass's models, loading or loaded; nil in a build without its encoder.
    private var wholeLoading: Task<any WholeTakeHearing, any Error>?
    /// The whole-take pass once its models are loaded, which is when a take may use it.
    private var whole: (any WholeTakeHearing)?
    /// Whether a take's text is the whole-take pass's; off to compare it with streaming alone.
    private var usesWholeTake = true
    /// How long after capture ends a take waits for the whole-take pass; past it the streaming
    /// text is pasted. At 250 ms most takes over 15 s pasted streaming's text, 4.3 percent of
    /// words wrong to the pass's 2.8 on real takes (2026-10-18), so a long take waits longer.
    static let wholeTakeBudget: Duration = .milliseconds(1500)
    /// A tail no louder than this many dB over the take's room noise holds no voice, when it is
    /// also `underVoice` dB under the take's voice.
    static let overNoise: Float = 12
    static let underVoice: Float = 15
    /// A take whose loudest tenth of a second reaches this, in dBFS, held a voice for certain;
    /// under `AudioLevel.tapCeiling` it held none.
    static let surelyVoice: Float = -40
    /// The latency the next take starts with.
    private var latency = UnifiedLatency.standard

    /// Loads the streaming models for a latency from the bundled folder.
    typealias LiveLoad =
        @Sendable @concurrent (URL, UnifiedLatency) async throws -> LiveUnifiedEngine
    private let loadLive: LiveLoad
    /// Loads the whole-take pass's models from the bundled folder.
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

    /// The streaming models' state now and at every change, for the app to say when a take
    /// would be refused.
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

    /// Every 100 ms of a rolling take: starts a pass once the uncommitted stretch has run
    /// `RollingPass.cutAfter` seconds, and again `cutRetry` seconds later when it found no gap
    /// to cut at. Nothing starts once the key is released or a pass is running or failed.
    private func checkForCut() {
        guard var current = session, var rolling = current.rolling, current.headStart == nil,
            !rolling.inFlight, !rolling.failed
        else { return }
        let seconds = Double(current.samples.count) / SpeechAudio.sampleRate
        guard seconds - rolling.checkedAt >= 0.1 else { return }
        rolling.checkedAt = seconds
        current.rolling = rolling
        session = current
        if seconds - rolling.commit.until >= RollingPass.cutAfter,
            seconds - rolling.triedAt >= RollingPass.cutRetry
        {
            startRolling(end: current.samples.count)
        }
    }

    /// Hears the window ending at sample `end` whole, after the passes before it, and commits
    /// its words up to a gap.
    private func startRolling(end: Int) {
        guard var current = session, var rolling = current.rolling, let whole else { return }
        rolling.triedAt = Double(end) / SpeechAudio.sampleRate
        // One encoder run: a stretch longer than the window is cut in its first window, and
        // the next pass hears on from there.
        let first = Int(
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
            let heard = try? await whole.transcribeWithTimings(slice)
            self.absorb(
                heard, into: take, windowStart: startSeconds, end: endSeconds, began: started)
        }
        current.rolling = rolling
        session = current
    }

    /// Joins what a rolling pass heard to the commit of `take`. A pass that outlived its take,
    /// which a cancel does not wait for, is dropped: the session now may be the next take's.
    private func absorb(
        _ heard: WholeUnifiedEngine.TranscriptionWithTimings?, into take: UUID,
        windowStart: Double, end: Double, began: ContinuousClock.Instant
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
        let tokens = heard.tokenTimings.map {
            RollingPass.Token(
                text: $0.token, start: $0.startTime + windowStart, end: $0.endTime + windowStart)
        }
        let before = rolling.commit
        Self.debug(
            "rolling window \(windowStart)..\(end) boundary \(before.boundary): "
                + tokens.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }.joined())
        if let cut = RollingPass.cut(tokens, ending: end, after: before) {
            rolling.commit = cut
        }
        Log.parakeet.notice(
            "unified rolling pass heard \(end - windowStart, format: .fixed(precision: 1), privacy: .public) s in \((ContinuousClock.now - began).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, committed to \(rolling.commit.until, format: .fixed(precision: 2), privacy: .public) s: \(rolling.commit.text.count - before.text.count) characters"
        )
    }

    /// Writes `line` to standard error when AWAAZ_ROLLING_DEBUG is set, for a replay: the
    /// windows of the rolling pass and what each heard.
    private static func debug(_ line: @autoclosure () -> String) {
        guard ProcessInfo.processInfo.environment["AWAAZ_ROLLING_DEBUG"] != nil else { return }
        FileHandle.standardError.write(Data((line() + "\n").utf8))
    }

    public func feed(_ buffer: CapturedBuffer) async {
        // A cancel waiting for the fed work neither cancels nor waits for work chained after it,
        // which would reach the models after their reset, under the next take.
        guard let manager = session?.engine, session?.isCancelled == false else { return }
        let pcm = buffer.buffer
        guard let channel = pcm.floatChannelData?[0] else { return }
        let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
        // Through the session itself: appending to a copy of it copies the whole take's samples
        // for every buffer, 4 ms each ten minutes into a locked take.
        session?.samples.append(contentsOf: chunk)
        if session?.audioZero == nil {
            session?.audioZero = .now - .seconds(Double(chunk.count) / SpeechAudio.sampleRate)
        }
        let previous = session?.work
        session?.work = Task {
            try await previous?.value
            guard let audio = Self.buffer(of: chunk) else { return }
            try await manager.appendAudio(audio)
            try await manager.processBufferedAudio()
            let spoken = await manager.consumeTokenTimings().filter { $0.token.hasPrefix(" ") }
            let none: (text: String, wordStarts: [Double], confidence: [Float]) = ("", [], [])
            let peeked = await self.showsTail ? (try? await manager.peek()) ?? none : none
            await self.publish(
                await manager.getPartialTranscript(), tail: peeked.text,
                confidence: peeked.confidence,
                words: spoken.map(\.startTime) + peeked.wordStarts)
        }
        if session?.rolling != nil {
            checkForCut()
        }
    }

    // Async as the protocol asks, or a caller holding the actor itself gets the protocol's
    // empty default: Swift prefers an async overload in an async context.
    public func released() async {
        guard var current = session, current.headStart == nil,
            Self.voice(in: current.samples) != .faint || !current.shownWords.isEmpty,
            let pass = wholeTakePass(over: current.samples)
        else { return }
        current.headStart = (current.samples.count, pass)
        session = current
    }

    /// Whether `tail`, the audio a take heard after its head start began, holds no voice, so
    /// the head start heard every word of `body`. Its loudest tenth of a second is under the
    /// speech floor, or close to the room noise under the take and well under its voice: the
    /// Mac's microphone in a quiet room sits near the speech floor, where the floor alone
    /// called 66 of 120 quiet tails quiet and the take's own levels 90.
    static func isQuiet(_ tail: ArraySlice<Float>, after body: ArraySlice<Float>) -> Bool {
        guard !tail.isEmpty else { return true }
        let loudest = AudioLevel.loudestWindow(of: Array(tail), sampleRate: SpeechAudio.sampleRate)
        if loudest < AudioLevel.speechFloor { return true }
        // The take's 20 ms frames, without the exact zeros a microphone waking up delivers.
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

    /// Whether a take held a voice, by how loud it got.
    enum Voice: Equatable {
        /// As quiet as a tap, or a whisper: its words stand only when streaming showed some live.
        /// A whispered sentence at -47 dBFS showed 7 words live; the taps around it showed none.
        case faint
        /// Quiet enough to be a tap in a noisy room: its words stand when streaming showed some
        /// live or heard some at its finish.
        case unsure
        case clear
    }

    static func voice(in samples: [Float]) -> Voice {
        let loudest = AudioLevel.loudestWindow(of: samples, sampleRate: SpeechAudio.sampleRate)
        if loudest < AudioLevel.tapCeiling { return .faint }
        return loudest < surelyVoice ? .unsure : .clear
    }

    /// Whether `take` is still the session in use and not cancelled. A finish that outlives its
    /// take, cancelled while it waited, must leave the models and the next take's session alone.
    private func owns(_ take: Session) -> Bool {
        session?.id == take.id && session?.isCancelled == false
    }

    /// Throws when `take` was cancelled under its finish.
    private func stillOwn(_ take: Session) throws {
        guard owns(take) else { throw CancellationError() }
    }

    public func finish() async throws -> String {
        guard let current = session, !current.isCancelled else {
            throw RecognitionError.notStarted
        }
        finishing = current.id
        defer {
            if finishing == current.id { finishing = nil }
            Log.takes.endInterval("unified", current.interval)
        }
        do {
            let called = ContinuousClock.now
            let voice = Self.voice(in: current.samples)
            let early = current.headStart.flatMap {
                Self.isQuiet(current.samples[$0.heard...], after: current.samples[..<$0.heard])
                    ? $0 : nil
            }
            try await current.work?.value
            try stillOwn(current)
            // Read now: the words shown live land as the fed work finishes, after `current`.
            let shownLive = !(session?.shownWords.isEmpty ?? true)
            let trusted = voice == .clear || shownLive
            let wholeTake =
                voice == .faint && !shownLive
                ? nil : early?.pass ?? wholeTakePass(over: current.samples)
            let manager = current.engine
            if voice == .faint, !shownLive {
                Log.parakeet.notice(
                    "unified heard no voice, loudest \(AudioLevel.loudestWindow(of: current.samples, sampleRate: SpeechAudio.sampleRate), format: .fixed(precision: 1), privacy: .public) dBFS and no words live: the take ends with nothing"
                )
                return await end("", of: current)
            }
            if trusted, let early,
                let text = await Self.value(of: early.pass, within: Self.budgetLeft(since: called))
            {
                try stillOwn(current)
                // The head start heard every word: nothing waits for the streaming finish.
                Log.parakeet.notice(
                    "unified whole take: head start used, \(Double(current.samples.count - early.heard) / SpeechAudio.sampleRate * 1000, format: .fixed(precision: 0), privacy: .public) ms of quiet tail, ready \((ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms after capture ended"
                )
                lastWordLags = session?.wordLags ?? current.wordLags
                Self.logLags(session?.wordLags ?? current.wordLags, latency: loadedLatency)
                logDrift(text, source: "head start")
                return await end(text, of: current)
            }
            try stillOwn(current)
            let caughtUp = ContinuousClock.now
            if let silence = Self.silence(seconds: Self.trailingSilence(for: loadedLatency)) {
                try await manager.appendAudio(silence)
                try stillOwn(current)
                try await manager.processBufferedAudio()
                try stillOwn(current)
            }
            let padded = ContinuousClock.now
            var text = try await manager.finish().trimmingCharacters(in: .whitespacesAndNewlines)
            try stillOwn(current)
            Log.parakeet.notice(
                "unified finish: caught up in \((caughtUp - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, silence in \((padded - caughtUp).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms, last window in \((ContinuousClock.now - padded).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
            )
            lastWordLags = session?.wordLags ?? current.wordLags
            Self.logLags(session?.wordLags ?? current.wordLags, latency: loadedLatency)
            if let wholeTake {
                let streamed = ContinuousClock.now
                let heard = await Self.value(of: wholeTake, within: Self.budgetLeft(since: called))
                try stillOwn(current)
                Log.parakeet.notice(
                    "unified whole take: \(heard == nil ? "not used" : "used", privacy: .public), waited \((ContinuousClock.now - streamed).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms past the streaming finish, \((ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms since release"
                )
                // An unsure take nobody heard live is a tap, unless streaming heard words too.
                if let heard, trusted || !text.isEmpty {
                    logDrift(heard, source: "whole take")
                    text = heard
                }
            }
            return await end(text, of: current)
        } catch {
            // Cancelled while it waited: the cancel puts the session and the models away, and
            // the session here may be the next take's.
            guard owns(current) else {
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

    /// Ends `take` with `text`, resetting the models before the session ends, so the next take
    /// never shares them with it. A take cancelled meanwhile is left to its cancel.
    private func end(_ text: String, of take: Session) async -> String {
        guard owns(take) else { return text }
        publish(text)
        session?.continuation.finish()
        await putAway(take)
        return text
    }

    /// Ends the take without its words. One whose finish is still in flight is cancelled too:
    /// the finish is left to return on its own and finds the take gone (`owns`).
    public func cancel() async {
        cancelCalls += 1
        guard let current = session else { return }
        // Already being put away, by its end or a first cancel: only wait for that.
        if !current.isCancelled, puttingAway?.take != current.id {
            session?.isCancelled = true
            current.work?.cancel()
            current.continuation.finish()
            // A finish in flight ends the take's interval itself.
            if finishing != current.id {
                Log.takes.endInterval("unified", current.interval)
            }
        }
        await putAway(current)
    }

    /// Waits for `take`'s fed work and resets the models once, however many ends and cancels
    /// ask: a later one only waits for the first. The session ends only after the reset, so a
    /// next take never starts on models a reset of this take is still to clear.
    private func putAway(_ take: Session) async {
        if let putting = puttingAway, putting.take == take.id {
            await putting.done.value
        } else {
            let done = Task {
                _ = try? await take.work?.value
                await recycle(take.engine)
            }
            puttingAway = (take.id, done)
            await done.value
            if puttingAway?.take == take.id { puttingAway = nil }
        }
        if session?.id == take.id { session = nil }
    }

    /// Loads the current latency's models and the whole-take pass's, so the compile a new model
    /// needs happens at launch (or in `--prewarm`, before the app opens), not on a take, and
    /// waits for both. A take that starts meanwhile is refused until the streaming models are
    /// loaded. Only the models a take uses: Dev's other latencies load when the menu picks one.
    public func warmUp() async {
        if loading == nil {
            beginLoad(latency)
        }
        if usesWholeTake {
            beginWholeLoad()
        }
        // The engine is taken here, not left to beginLoad's own task: that task resumes after
        // this one, so a take started right after warming up found no engine and was refused
        // as still preparing, one cold start in fifteen (2026-10-29).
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

    /// Loads the whole-take pass's models once, after the streaming ones: both settle the same
    /// folder, and a take waits only for the streaming load. A load that failed is tried again
    /// the next time the pass is wanted.
    private func beginWholeLoad() {
        guard wholeLoading == nil, hasWholeTakeModels else { return }
        let directory = modelsDirectory
        let streaming = loading
        let load = loadWhole
        let task = Task {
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

    /// The whole-take pass over `samples`, started now so it runs beside the streaming finish;
    /// nil when it is off or not loaded. Its value is nil when it failed or heard nothing.
    private func wholeTakePass(over samples: [Float]) -> Task<String?, Never>? {
        guard usesWholeTake, let whole, !samples.isEmpty else { return nil }
        let samples =
            samples
            + [Float](repeating: 0, count: Int(Self.wholeTakeSilence * SpeechAudio.sampleRate))
        let rolling = session?.rolling
        return Task {
            let started = ContinuousClock.now
            do {
                // A rolling take hears only the stretch after its last cut, joined to the
                // words committed before it; one whose pass failed is heard whole.
                await rolling?.chain?.value
                let hear: (Range<Int>) async throws -> [RollingPass.Token] = { range in
                    let offset = Double(range.lowerBound) / SpeechAudio.sampleRate
                    let heard = try await whole.transcribeWithTimings(Array(samples[range]))
                    let tokens = heard.tokenTimings.map {
                        RollingPass.Token(
                            text: $0.token, start: $0.startTime + offset, end: $0.endTime + offset)
                    }
                    Self.debug(
                        "whole window \(offset)..\(Double(range.upperBound) / SpeechAudio.sampleRate): "
                            + tokens.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }
                            .joined())
                    return tokens
                }
                let end = Double(samples.count) / SpeechAudio.sampleRate
                if let rolling = self.session?.rolling, !rolling.failed {
                    let start = RollingPass.windowStart(ending: end, after: rolling.commit)
                    let text = try await RollingPass.hear(
                        from: Int((start * SpeechAudio.sampleRate).rounded(.down)),
                        to: samples.count,
                        after: rolling.commit, window: hear)
                    Log.parakeet.notice(
                        "unified rolling release heard \(end - start, format: .fixed(precision: 1), privacy: .public) s of \(end, format: .fixed(precision: 1), privacy: .public) in \((ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
                    )
                    return text.isEmpty ? nil : text
                }
                // Heard in windows Awaaz lays out, never FluidAudio's grid (`RollingPass.windowSamples`).
                let text = try await RollingPass.hear(
                    from: 0, to: samples.count, after: RollingPass.Commit(), window: hear)
                Log.parakeet.notice(
                    "unified whole take heard \(end, format: .fixed(precision: 1), privacy: .public) s in \((ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0), privacy: .public) ms"
                )
                return text.isEmpty ? nil : text
            } catch {
                Log.parakeet.error("unified whole take failed: \(error)")
                return nil
            }
        }
    }

    /// `task`'s value, or nil when it takes longer than `budget`; the task runs on either way.
    /// Not a task group: one waits for every child, and a child awaiting `task` ignores the
    /// cancel, so the budget held nothing back.
    /// What is left of `wholeTakeBudget` since capture ended at `called`, so the head start's
    /// wait and the wait past the streaming finish share one budget.
    static func budgetLeft(since called: ContinuousClock.Instant) -> Duration {
        max(.zero, wholeTakeBudget - (ContinuousClock.now - called))
    }

    static func value(of task: Task<String?, Never>, within budget: Duration) async -> String? {
        await withCheckedContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<String?, Never>?>(
                initialState: continuation)
            let resume: @Sendable (String?) -> Void = { value in
                pending.withLock { waiting in
                    waiting?.resume(returning: value)
                    waiting = nil
                }
            }
            Task { resume(await task.value) }
            Task {
                try? await Task.sleep(for: budget)
                resume(nil)
            }
        }
    }

    /// Sets the latency the next take starts with; a take in progress keeps its own. Between
    /// takes the loaded models are swapped for the new latency's right away.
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

    /// Begins loading `latency`'s models, at user-initiated priority: the Neural Engine
    /// compiler runs at its client's priority, and a first compile at utility took 5m39s where
    /// the same one took 20 to 30 s at user-initiated (2026-10-20). `engine` is set once they
    /// are loaded, unless they were released meanwhile.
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

    /// Takes `loaded` as the engine when `task` is still the load the recognizer wants.
    private func adopt(_ loaded: LiveUnifiedEngine, from task: Task<LiveUnifiedEngine, any Error>) {
        guard loading == task else { return }
        engine = loaded
        setReadiness(.ready)
    }

    /// Sends the committed transcript and its greyed `tail` to the take when they changed,
    /// noting how long after it was spoken each new word (by its start in the audio, in
    /// seconds) was first shown.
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

    /// How long the shown words may go unchanged over a voice before the log calls it a stall.
    static let stallAfter: Duration = .milliseconds(1500)

    /// Logs how far `final` strays from the words shown live, by `source`, so a word the pill
    /// showed and the paste lost can be found afterwards. Counts only, never the words.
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

    /// Whether the not yet committed words show greyed after the committed ones: Dev's lab.
    private var showsTail = false

    /// Turns the greyed words on or off from the next update.
    public func setShowsTail(_ shows: Bool) {
        showsTail = shows
    }

    /// Clears what the take left in the loaded models for the next take, or loads them fresh
    /// when that fails.
    private func recycle(_ manager: LiveUnifiedEngine) async {
        do {
            try await manager.reset()
        } catch {
            Log.parakeet.error("unified reset failed, loading again: \(error)")
            release()
            beginLoad(latency)
        }
    }

    /// Drops the models: after a failed take, or to load another latency's. The cleanup runs
    /// on its own: a take that switches latency while the launch warm-up is still compiling
    /// another must not wait for that compile to end.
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

    /// One line per take: how long after they were spoken its live words were shown.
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

    /// A fresh buffer in the capture format holding `samples`, owned by its caller alone.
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

    /// Loads the whole-take pass's models from the settled copy of `bundled`, off the actor.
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
            try await manager.loadModels(from: ModelHome.settle(bundled))
            return manager
        }
        // The first run specializes the encoder for the Neural Engine and would hold the
        // streaming engine up while it does: on a replay the first take waited 9.6 s
        // (2026-10-08). A second of silence pays that here, at launch or in the prewarm.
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

    /// Loads the models from the settled copy of `bundled`, off the actor.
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
                try await manager.loadModels(from: ModelHome.settle(bundled))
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

/// How far behind the voice Unified commits words: each is its own streaming encoder, chunk and
/// look-ahead in 80 ms frames. Accuracy on 537 real takes (words missed, all takes and takes
/// of 3 s or less): 4.0 and 12.6 percent at 2.08 s, 4.2 and 12.6 at 1.12 s, 5.5 and 15.4 at
/// 0.64 s, 6.2 and 14.9 at 0.32 s.
public enum UnifiedLatency: String, CaseIterable, Sendable {
    case seconds2 = "70_13_13"
    case seconds1 = "70_7_7"
    case millis640 = "70_7_1"
    case millis320 = "70_2_2"

    /// The default. 0.64 s was, on its accuracy over 118 takes (3.5 percent wrong to 3.7 at
    /// 1.12 s, 2026-10-03), but its 80 ms of look-ahead hears nothing of many a phrase that
    /// follows a pause of a few seconds: the live words stopped mid-speech 512 times in a day,
    /// and a 119 s take lost two whole phrases. The same encoder steps with 1.12 s, which looks
    /// 0.56 s ahead, kept both, and so did 2.08 s (2026-10-22). The half second more was worth
    /// live words that do not drop.
    public static let standard = UnifiedLatency.seconds1

    var config: UnifiedConfig {
        let frames = rawValue.split(separator: "_").compactMap { Int($0) }
        return UnifiedConfig(leftFrames: frames[0], chunkFrames: frames[1], rightFrames: frames[2])
    }
}
