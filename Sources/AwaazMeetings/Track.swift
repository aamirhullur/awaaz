/// Which recording of a call something came from.
public enum Track: String, Sendable, Hashable {
    /// The person's microphone.
    case you
    /// The call app's audio.
    case call
}
