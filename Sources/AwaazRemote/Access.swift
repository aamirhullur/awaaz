/// What a request needs the app to allow before it is served.
public enum Access: Sendable, Hashable {
    case readMeetings
    /// Hearing a file the caller sends.
    case transcribe
    /// Taking what the Meet extension saw on a call.
    case meetNames
}
