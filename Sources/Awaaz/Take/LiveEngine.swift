import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import Foundation

// ADR 0002 D10
actor RoutedRecognizer: SpeechRecognizing, PieceHearing {
    private let apple: any SpeechRecognizing
    private var unified: (any SpeechRecognizing & PieceHearing)?
    private var active: (any SpeechRecognizing)?
    private var finished: (any SpeechRecognizing)?
    // ADR 0002 D11
    private var finishing: (turn: Int, engine: any SpeechRecognizing)?
    private var finishes = 0

    init(apple: any SpeechRecognizing, unified: (any SpeechRecognizing & PieceHearing)?) {
        self.apple = apple
        self.unified = unified
    }

    // ADR 0002 D12
    nonisolated static func hearsWithApple(_ locale: Locale, unified: Bool) -> Bool {
        !(unified && UnifiedRecognizer.hears(locale))
    }

    // ADR 0002 D13
    func use(_ unified: any SpeechRecognizing & PieceHearing) {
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
            // ADR 0002 D14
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

    // ADR 0002 D184
    func hear(piece samples: [Float]) async throws -> HeardPiece {
        guard let unified else { throw RecognitionError.modelsPreparing }
        return try await unified.hear(piece: samples)
    }

    // ADR 0002 D184
    func piecesReady() async -> Bool {
        await unified?.piecesReady() ?? false
    }

    var lastFinishUsedFallback: Bool {
        get async { await finished?.lastFinishUsedFallback ?? false }
    }

    var lastFinishWords: [HeardWord]? {
        get async { await finished?.lastFinishWords }
    }

    // ADR 0002 D194
    func untilPutAway() async {
        await finished?.untilPutAway()
    }

    func cancel() async {
        guard let target = active ?? finishing?.engine else {
            // ADR 0002 D194
            await untilPutAway()
            return
        }
        active = nil
        finishing = nil
        await target.cancel()
    }
}
