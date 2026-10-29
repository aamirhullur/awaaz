/// Where a take is, from the hotkey going down to the text being stored.
public enum TakePhase: Sendable, Equatable {
    /// Nothing is happening.
    case idle
    /// The hotkey is down and capture is starting; no words yet.
    case armed(TakeContext, TakeMode)
    /// Words are streaming in; `volatile` is the tail that may still change.
    case recording(TakeContext, TakeMode, committed: String, volatile: String)
    /// The hotkey is up and the recognizer is flushing its final results.
    case finalizing(TakeContext, TakeMode, committed: String)
    /// The deterministic shaping pass is running on the raw transcript.
    case shaping(TakeContext, TakeMode, transcript: String)
    /// The writer is streaming tokens; `partial` is what it has produced so far.
    case writing(TakeContext, TakeMode, shaped: String, partial: String)
    /// The final text is being pasted.
    case inserting(TakeContext, TakeMode, text: String)
    /// The take is being saved to history.
    case storing(TakeContext, TakeMode, text: String, receipt: Receipt?)
    /// The take stopped short; the coordinator decides what to show.
    case failed(TakeFailure)
}
