import AwaazAudio
import Foundation

/// A streaming recognizer: `AppleSpeechRecognizer` in the app, fakes in tests.
public protocol SpeechRecognizing: Sendable {
    /// Starts a session for `locale`, biased toward `vocabulary`, and streams every transcript change until `finish` or `cancel`.
    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, Error>
    /// Feeds one captured buffer to the session; buffers fed before `start` or after `finish` are dropped.
    func feed(_ buffer: CapturedBuffer) async
    /// Tells the session the key was let go, while capture still hears the take's tail, so a
    /// recognizer may begin its last work on what it has; `finish` still follows.
    func released() async
    /// Ends the input, waits for the recognizer to flush, and returns the full committed transcript.
    func finish() async throws -> String
    /// Abandons the session without waiting for results.
    func cancel() async
    /// Whether the last `finish` returned words another engine heard, because this one heard
    /// none; learning from fixes never learns from them.
    var lastFinishUsedFallback: Bool { get async }
}

extension SpeechRecognizing {
    /// A recognizer with nothing to begin early waits for `finish`.
    public func released() async {}

    /// A recognizer without a fallback engine never uses one.
    public var lastFinishUsedFallback: Bool {
        get async { false }
    }
}
