/// Something that happened to a take, fed to `TakeMachine.handle(_:)`.
public enum TakeEvent: Sendable, Equatable {
    /// The push-to-talk key went down with this context and mode.
    case hotkeyDown(TakeContext, TakeMode)
    /// The push-to-talk key was released.
    case hotkeyUp
    /// Escape was pressed while the take was in flight.
    case escape
    /// The recognizer produced text; `volatile` may still change.
    case transcript(committed: String, volatile: String)
    /// The recognizer flushed and this is the whole raw transcript.
    case transcriptFinished(String)
    /// The shaping pass produced this text.
    case shaped(String)
    /// The writer streamed one more token.
    case writerToken(String)
    /// The writer finished with this text.
    case writerFinished(String)
    /// The paste happened, with a receipt when the target could be identified.
    case inserted(Receipt?)
    /// The take was saved to history.
    case stored
    /// A stage failed.
    case failed(TakeFailure)
}
