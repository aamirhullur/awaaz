import AwaazAudio
import AwaazCore
import Foundation

/// A streaming recognizer: `AppleSpeechRecognizer` in the app, fakes in tests.
public protocol SpeechRecognizing: Sendable {
    /// Starts a session for `locale`, biased toward `vocabulary`, and streams every transcript change until `finish` or `cancel`.
    func start(
        locale: Locale, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<TranscriptUpdate, Error>
    /// Feeds one captured buffer to the session; buffers fed before `start` or after `finish` are dropped.
    func feed(_ buffer: CapturedBuffer) async
    // ADR 0002 D175
    /// Tells the session the key was let go, so a recognizer may begin its last work; `finish` still follows.
    func released() async
    /// Ends the input, waits for the recognizer to flush, and returns the full committed transcript.
    func finish() async throws -> String
    // ADR 0002 D194
    /// Returns once the engine the last `finish` used is free again; `finish` may give its text before that.
    func untilPutAway() async
    /// Abandons the session without waiting for results.
    func cancel() async
    // ADR 0009 D175
    /// Whether the last `finish` returned words another engine heard, because this one heard none.
    var lastFinishUsedFallback: Bool { get async }
    // ADR 0002 D192
    /// The words the last `finish` returned, as the engine heard them, or nil when the engine keeps no word evidence.
    var lastFinishWords: [HeardWord]? { get async }
}

extension SpeechRecognizing {
    /// A recognizer with nothing to begin early waits for `finish`.
    public func released() async {}

    /// A recognizer whose `finish` returns with its engine free has nothing to wait for.
    public func untilPutAway() async {}

    /// A recognizer without a fallback engine never uses one.
    public var lastFinishUsedFallback: Bool {
        get async { false }
    }

    /// A recognizer that keeps no word evidence has none to give.
    public var lastFinishWords: [HeardWord]? {
        get async { nil }
    }
}
