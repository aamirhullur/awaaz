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
        let running = output.withLock { output -> Bool in
            guard output == nil else { return true }
            output = continuation
            return false
        }
        if running { throw RecognitionError.alreadyRunning }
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
