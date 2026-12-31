import AVFAudio
import AwaazAudio
import Foundation
import Speech
import os

// ADR 0002 D172
/// Streams SpeechTranscriber results from a SpeechAnalyzer, with volatile results on and the vocabulary as contextual strings.
public actor AppleSpeechRecognizer: SpeechRecognizing {
    private struct Session {
        let analyzer: SpeechAnalyzer
        let converter: AnalyzerInputConverter
        let input: AsyncStream<AnalyzerInput>.Continuation
        let drain: Task<Void, any Error>
        // ADR 0002 D100
        let committed: OSAllocatedUnfairLock<String>
        let interval: OSSignpostIntervalState
        // ADR 0002 D102
        var fed = 0

        mutating func hear(_ inputs: some Sequence<AnalyzerInput>) {
            for input in inputs {
                self.input.yield(input)
                fed += 1
            }
        }
    }

    // ADR 0002 D103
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
        let (transcriber, resolved) = try await SpeechAssets.readyTranscriber(for: locale)
        let analyzer = try await Self.analyzer(for: [transcriber], vocabulary: vocabulary)
        guard
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(
                compatibleWith: [transcriber], considering: preferredFormat)
        else {
            throw RecognitionError.formatUnavailable
        }
        let (inputs, input) = AsyncStream<AnalyzerInput>.makeStream()
        let (updates, output) = AsyncThrowingStream<TranscriptUpdate, Error>.makeStream()
        let committed = OSAllocatedUnfairLock(initialState: "")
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
            // ADR 0002 D104
            let time = buffer.time.isSampleTimeValid ? buffer.time : nil
            session?.hear(try converter.convert(buffer.buffer, at: time))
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
            session.hear(tail)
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
        let drain = session.drain
        let drained = Task<Bool?, Never> {
            _ = await drain.result
            return true
        }
        let endedInTime = await Race.value(of: drained) {
            try? await Task.sleep(for: Self.drainGrace)
            return true
        }
        if endedInTime == true {
            try await drain.value
        } else {
            Log.speech.error("results still open \(Self.drainGrace) after the analyzer finished")
            await session.analyzer.cancelAndFinishNow()
            drain.cancel()
        }
        let committed = session.committed.withLock { $0 }
        Log.speech.info("recognition finished characters=\(committed.count)")
        return committed.trimmingCharacters(in: .whitespacesAndNewlines)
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

    // ADR 0002 D171
    /// The module a file pass runs, for comparing engines on the same audio.
    public enum FilePassEngine: Sendable {
        case transcriber(fastResults: Bool)
        case dictation(atypicalSpeech: Bool)
    }

    // ADR 0002 D170
    /// Transcribes a whole audio file in one pass, for replay and for checking the module without a microphone.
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
            let (transcriber, resolved) = try await SpeechAssets.readyTranscriber(
                for: locale, fastResults: fastResults)
            Log.speech.info(
                "file pass transcriber locale=\(resolved.identifier, privacy: .public) asked=\(locale.identifier, privacy: .public)"
            )
            analyzer = try await Self.analyzer(for: [transcriber], vocabulary: vocabulary)
            collected = Self.collect(transcriber.results) {
                $0.isFinal ? String($0.text.characters) : ""
            }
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
                // ADR 0002 D106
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
            analyzer = try await Self.analyzer(for: [transcriber], vocabulary: vocabulary)
            collected = Self.collect(transcriber.results) {
                $0.isFinal ? String($0.text.characters) : ""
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

    private static func drain(
        _ results: some AsyncSequence<SpeechTranscriber.Result, any Error> & Sendable,
        into output: AsyncThrowingStream<TranscriptUpdate, Error>.Continuation,
        committed: OSAllocatedUnfairLock<String>
    ) -> Task<Void, any Error> {
        Task {
            do {
                for try await result in results {
                    let text = String(result.text.characters)
                    let isFinal = result.isFinal
                    let soFar = committed.withLock { soFar in
                        if isFinal { soFar += text }
                        return soFar
                    }
                    output.yield(
                        TranscriptUpdate(committed: soFar, volatile: isFinal ? "" : text))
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

    private static func collect<Heard>(
        _ results: some AsyncSequence<Heard, any Error> & Sendable,
        text: @escaping @Sendable (Heard) -> String
    ) -> Task<String, any Error> {
        Task {
            var committed = ""
            for try await result in results {
                committed += text(result)
            }
            return committed
        }
    }

    // ADR 0002 D170
    private static func analyzer(
        for modules: [any SpeechModule], vocabulary: [String]
    ) async throws -> SpeechAnalyzer {
        let analyzer = SpeechAnalyzer(modules: modules)
        guard !vocabulary.isEmpty else { return analyzer }
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        do {
            try await analyzer.setContext(context)
        } catch {
            throw RecognitionError.analyzerFailed("context: \(error)")
        }
        return analyzer
    }
}
