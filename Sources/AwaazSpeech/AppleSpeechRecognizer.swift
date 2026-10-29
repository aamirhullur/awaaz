import AVFAudio
import AwaazAudio
import Foundation
import Speech
import Synchronization
import os

/// Streams `SpeechTranscriber` results from a `SpeechAnalyzer`, with volatile results on and the vocabulary as contextual strings.
///
/// The analyzer format is chosen at `start` from `preferredFormat` when one was given; each fed buffer is then converted from its own format, so a capture format that differs from the preference still works.
public actor AppleSpeechRecognizer: SpeechRecognizing {
    /// The committed text so far, written by the drain and read by `finish`, so `finish` never depends on a results sequence ending to return what it has.
    private final class Committed: Sendable {
        private let text = Mutex("")

        func append(_ more: String) -> String {
            text.withLock {
                $0 += more
                return $0
            }
        }

        var value: String {
            text.withLock { $0 }
        }
    }

    /// A one-shot gate for the first of two racing tasks.
    private final class Latch: Sendable {
        private let taken = Mutex(false)

        func take() -> Bool {
            taken.withLock { taken in
                defer { taken = true }
                return !taken
            }
        }
    }

    private struct Session {
        let analyzer: SpeechAnalyzer
        let converter: AnalyzerInputConverter
        let input: AsyncStream<AnalyzerInput>.Continuation
        let drain: Task<Void, any Error>
        let committed: Committed
        let interval: OSSignpostIntervalState
        /// How many inputs reached the analyzer. With none, its results never end, not even after a cancel.
        var fed = 0
    }

    /// How long `finish` waits for the results to end once the analyzer has finished them; they end within a fraction of a second when they end at all.
    static let drainGrace: Duration = .seconds(3)

    private let preferredFormat: AVAudioFormat?
    private var session: Session?

    /// `preferredFormat` is the capture format the analyzer should stay close to, typically the input node's; nil lets the analyzer choose.
    public init(preferredFormat: AVAudioFormat? = nil) {
        self.preferredFormat = preferredFormat
    }

    public func start(
        locale: Locale, vocabulary: [String]
    ) async throws
        -> AsyncThrowingStream<TranscriptUpdate, Error>
    {
        guard session == nil else {
            throw RecognitionError.alreadyRunning
        }
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw RecognitionError.localeUnsupported(locale)
        }
        let transcriber = SpeechAssets.transcriber(for: resolved)
        let status = await SpeechAssets.status(locale: resolved)
        guard status == .installed else {
            throw RecognitionError.assetsMissing(resolved, status)
        }
        try await SpeechAssets.ensureReserved(resolved)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            do {
                try await analyzer.setContext(context)
            } catch {
                throw RecognitionError.analyzerFailed("context: \(error)")
            }
        }
        guard
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(
                compatibleWith: [transcriber], considering: preferredFormat)
        else {
            throw RecognitionError.formatUnavailable
        }
        let (inputs, input) = AsyncStream<AnalyzerInput>.makeStream()
        let (updates, output) = AsyncThrowingStream<TranscriptUpdate, Error>.makeStream()
        let committed = Committed()
        let drain = Self.drain(transcriber.results, into: output, committed: committed)
        do {
            try await analyzer.start(inputSequence: inputs)
        } catch {
            input.finish()
            drain.cancel()
            throw RecognitionError.analyzerFailed(String(describing: error))
        }
        Log.speech.info(
            "recognition started locale=\(resolved.identifier) vocabulary=\(vocabulary.count) rate=\(format.sampleRate)"
        )
        session = Session(
            analyzer: analyzer, converter: AnalyzerInputConverter(analyzerFormat: format),
            input: input, drain: drain, committed: committed,
            interval: Log.takes.beginInterval("recognition"))
        return updates
    }

    public func feed(_ buffer: CapturedBuffer) async {
        guard let converter = session?.converter else { return }
        do {
            // The analyzer traps on a time without a sample position; such a buffer is
            // placed right after the last one instead.
            let time = buffer.time.isSampleTimeValid ? buffer.time : nil
            for input in try converter.convert(buffer.buffer, at: time) {
                yield(input)
            }
        } catch {
            Log.speech.error("dropping a buffer the converter refused: \(error)")
        }
    }

    /// Ends the input and returns the committed text. A session that was fed nothing is cancelled instead of finalized, and a results sequence that stays open after the analyzer finished is given `drainGrace`, then abandoned for the text that came.
    public func finish() async throws -> String {
        guard var session else {
            throw RecognitionError.notStarted
        }
        self.session = nil
        defer { Log.takes.endInterval("recognition", session.interval) }
        if let tail = try? session.converter.flush() {
            for input in tail {
                session.input.yield(input)
                session.fed += 1
            }
        }
        session.input.finish()
        guard session.fed > 0 else {
            await session.analyzer.cancelAndFinishNow()
            session.drain.cancel()
            Log.speech.info("recognition finished without audio")
            return ""
        }
        do {
            try await session.analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            session.drain.cancel()
            throw RecognitionError.analyzerFailed(String(describing: error))
        }
        if await Self.ended(session.drain, within: Self.drainGrace) {
            try await session.drain.value
        } else {
            Log.speech.error("results still open \(Self.drainGrace) after the analyzer finished")
            await session.analyzer.cancelAndFinishNow()
            session.drain.cancel()
        }
        let committed = session.committed.value
        Log.speech.info("recognition finished characters=\(committed.count)")
        return committed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func yield(_ input: AnalyzerInput) {
        session?.input.yield(input)
        session?.fed += 1
    }

    /// Whether `drain` completes within `grace`. Waits for the first of the two, never for a drain that does not end.
    private static func ended(_ drain: Task<Void, any Error>, within grace: Duration) async -> Bool
    {
        await withCheckedContinuation { continuation in
            let latch = Latch()
            Task {
                _ = try? await drain.value
                if latch.take() { continuation.resume(returning: true) }
            }
            Task {
                try? await Task.sleep(for: grace)
                if latch.take() { continuation.resume(returning: false) }
            }
        }
    }

    public func cancel() async {
        guard let session else { return }
        self.session = nil
        session.input.finish()
        await session.analyzer.cancelAndFinishNow()
        session.drain.cancel()
        Log.takes.endInterval("recognition", session.interval)
        Log.speech.info("recognition cancelled")
    }

    /// The module a file pass runs: the SpeechTranscriber every live session uses, with or
    /// without its fast results option, or the older DictationTranscriber, with or without its
    /// hint for a heavy accent; both for comparing engines on the same audio.
    public enum FilePassEngine: Sendable {
        case transcriber(fastResults: Bool)
        case dictation(atypicalSpeech: Bool)
    }

    /// Transcribes a whole audio file in one pass, for replay and for checking the module without
    /// a microphone. `vocabulary` goes to the analyzer as contextual strings, as a live take's
    /// dictionary does.
    public func transcribe(
        file url: URL, locale: Locale, engine: FilePassEngine = .transcriber(fastResults: true),
        vocabulary: [String] = []
    ) async throws -> String {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw RecognitionError.fileUnreadable(url, String(describing: error))
        }
        let interval = Log.takes.beginInterval("recognition")
        defer { Log.takes.endInterval("recognition", interval) }
        let analyzer: SpeechAnalyzer
        let collected: Task<String, any Error>
        switch engine {
        case .transcriber(let fastResults):
            guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
            else {
                throw RecognitionError.localeUnsupported(locale)
            }
            let transcriber = SpeechAssets.transcriber(for: resolved, fastResults: fastResults)
            let status = await SpeechAssets.status(locale: resolved)
            guard status == .installed else {
                throw RecognitionError.assetsMissing(resolved, status)
            }
            try await SpeechAssets.ensureReserved(resolved)
            Log.speech.info(
                "file pass transcriber locale=\(resolved.identifier, privacy: .public) asked=\(locale.identifier, privacy: .public)"
            )
            analyzer = SpeechAnalyzer(modules: [transcriber])
            collected = Self.collect(transcriber.results)
        case .dictation(let atypicalSpeech):
            guard let resolved = await DictationTranscriber.supportedLocale(equivalentTo: locale)
            else {
                throw RecognitionError.localeUnsupported(locale)
            }
            let transcriber = DictationTranscriber(
                locale: resolved, contentHints: atypicalSpeech ? [.atypicalSpeech] : [],
                transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [])
            var status = await AssetInventory.status(forModules: [transcriber])
            if status == .supported {
                // The dictation model is a system asset like the transcriber's: fetched by the
                // OS on request, once.
                do {
                    if let request = try await AssetInventory.assetInstallationRequest(
                        supporting: [transcriber])
                    {
                        try await request.downloadAndInstall()
                    }
                } catch {
                    throw RecognitionError.analyzerFailed("dictation assets: \(error)")
                }
                status = await AssetInventory.status(forModules: [transcriber])
            }
            guard status == .installed else {
                throw RecognitionError.analyzerFailed("dictation assets \(status)")
            }
            Log.speech.info("file pass dictation locale=\(resolved.identifier, privacy: .public)")
            analyzer = SpeechAnalyzer(modules: [transcriber])
            collected = Self.collect(transcriber.results)
        }
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            do {
                try await analyzer.setContext(context)
            } catch {
                collected.cancel()
                throw RecognitionError.analyzerFailed("context: \(error)")
            }
        }
        do {
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            collected.cancel()
            throw RecognitionError.analyzerFailed(String(describing: error))
        }
        return try await collected.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Forwards every result as an update, adding the final ones to `committed`, until the results end.
    private static func drain(
        _ results: some AsyncSequence<SpeechTranscriber.Result, any Error> & Sendable,
        into output: AsyncThrowingStream<TranscriptUpdate, Error>.Continuation,
        committed: Committed
    ) -> Task<Void, any Error> {
        Task {
            do {
                for try await result in results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        output.yield(
                            TranscriptUpdate(committed: committed.append(text), volatile: ""))
                    } else {
                        output.yield(TranscriptUpdate(committed: committed.value, volatile: text))
                    }
                }
                output.finish()
            } catch is CancellationError {
                output.finish()
            } catch {
                let failure = RecognitionError.analyzerFailed(String(describing: error))
                output.finish(throwing: failure)
                throw failure
            }
        }
    }

    /// Concatenates the final results of a file pass.
    private static func collect(
        _ results: some AsyncSequence<SpeechTranscriber.Result, any Error> & Sendable
    ) -> Task<String, any Error> {
        Task {
            var committed = ""
            for try await result in results where result.isFinal {
                committed += String(result.text.characters)
            }
            return committed
        }
    }

    /// The same for the dictation module's results.
    private static func collect(
        _ results: some AsyncSequence<DictationTranscriber.Result, any Error> & Sendable
    ) -> Task<String, any Error> {
        Task {
            var committed = ""
            for try await result in results where result.isFinal {
                committed += String(result.text.characters)
            }
            return committed
        }
    }
}
