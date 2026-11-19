import AwaazAudio
import AwaazParakeet
import AwaazSpeech
import Foundation

/// Which engine hears a take live, chosen at each take's start by its language: Parakeet Unified
/// for English when the build carries its models (both apps) or has downloaded them, Apple's
/// SpeechTranscriber for every other take and in a build without them. The engine a take
/// starts on hears it to the end, whatever the next take picks.
actor RoutedRecognizer: SpeechRecognizing {
    private let apple: any SpeechRecognizing
    private var unified: (any SpeechRecognizing)?
    /// The engine hearing the current take.
    private var active: (any SpeechRecognizing)?
    /// The engine that heard the last finished take.
    private var finished: (any SpeechRecognizing)?
    /// The engine whose finish is still in flight, and which finish it is: a take the
    /// coordinator gives up on is cancelled there, or the engine keeps its session open and
    /// refuses the next take.
    private var finishing: (turn: Int, engine: any SpeechRecognizing)?
    private var finishes = 0

    init(apple: any SpeechRecognizing, unified: (any SpeechRecognizing)?) {
        self.apple = apple
        self.unified = unified
    }

    /// Whether a take in `locale` goes to Apple's recognizer: every language but English, and
    /// English too in a build without Unified's models or before a downloaded one has loaded.
    nonisolated static func hearsWithApple(_ locale: Locale, unified: Bool) -> Bool {
        !(unified && UnifiedRecognizer.hears(locale))
    }

    /// Hears English with `unified` from the next take: a downloaded model, once it has loaded.
    func use(_ unified: any SpeechRecognizing) {
        self.unified = unified
    }

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        let chosen =
            if let unified, !Self.hearsWithApple(locale, unified: true) { unified } else { apple }
        do {
            let updates = try await chosen.start(locale: locale, vocabulary: vocabulary)
            active = chosen
            return updates
        } catch {
            // An English take refused while Unified's models load stays refused: Apple's
            // recognizer hears English differently, and a quiet swap would surprise.
            active = nil
            throw error
        }
    }

    func feed(_ buffer: CapturedBuffer) async {
        await active?.feed(buffer)
    }

    func released() async {
        await active?.released()
    }

    func finish() async throws -> String {
        guard let active else { throw RecognitionError.notStarted }
        self.active = nil
        finished = active
        finishes += 1
        let turn = finishes
        finishing = (turn, active)
        defer {
            if finishing?.turn == turn { finishing = nil }
        }
        return try await active.finish()
    }

    var lastFinishUsedFallback: Bool {
        get async { await finished?.lastFinishUsedFallback ?? false }
    }

    func cancel() async {
        let target = active ?? finishing?.engine
        active = nil
        finishing = nil
        await target?.cancel()
    }
}
