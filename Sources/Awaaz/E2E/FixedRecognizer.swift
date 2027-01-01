import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization

// ADR 0013 D44
nonisolated final class FixedRecognizer: SpeechRecognizing {
    let words: String
    private let output = Mutex<AsyncThrowingStream<TranscriptUpdate, any Error>.Continuation?>(nil)

    init(words: String) {
        self.words = words
    }

    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, any Error> {
        let (updates, continuation) = AsyncThrowingStream<TranscriptUpdate, any Error>
            .makeStream()
        try output.withLock { output in
            guard output == nil else { throw RecognitionError.alreadyRunning }
            output = continuation
        }
        continuation.yield(TranscriptUpdate(committed: words, volatile: ""))
        return updates
    }

    func feed(_ buffer: CapturedBuffer) async {}

    func finish() async throws -> String {
        end()
        return words
    }

    func cancel() async {
        end()
    }

    private func end() {
        output.withLock { output in
            output?.finish()
            output = nil
        }
    }
}
