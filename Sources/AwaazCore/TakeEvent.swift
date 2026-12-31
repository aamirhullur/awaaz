/// Something that happened to a take, fed to `TakeMachine.handle(_:)`.
public enum TakeEvent: Sendable, Equatable {
    /// The push-to-talk key went down with this context and mode.
    case hotkeyDown(TakeContext, TakeMode)
    /// The press's context and mode, read once Awaaz's own panel gave the keys back after the take began.
    case contextRead(TakeContext, TakeMode)
    /// The push-to-talk key was released.
    case hotkeyUp
    /// The person cancelled the take: nothing is pasted, and it is saved when words were heard.
    case escape
    /// The take was never meant or never ended: it goes with nothing pasted or saved.
    case discard
    /// The recognizer produced text; `volatile` may still change.
    case transcript(committed: String, volatile: String)
    /// The recognizer flushed and this is the whole raw transcript.
    case transcriptFinished(String)
    /// The shaping pass produced this text.
    case shaped(String)
    /// The list in the text went on lines of its own for the field it is about to be pasted into.
    case laidOut(String)
    /// The paste happened, with a receipt when the target could be identified.
    case inserted(Receipt?)
    /// The take was saved to history.
    case stored
    // ADR 0001 D81
    /// The microphone went away with none to carry the take on, for this reason; `heard` when it had delivered audio.
    case captureEnded(String, heard: Bool)
    /// A stage failed.
    case failed(TakeFailure)
}
