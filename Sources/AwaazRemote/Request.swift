/// A request a client sends, one JSON line each; replies carry no request id and can come in either order, so read a request's last event before sending another that is answered (a cancel may go while a request runs, and a Meet signal is answered only when refused).
public enum Request: Sendable, Equatable {
    case status
    case transcribe(TranscribeRequest)
    case cancel
    case meetings(MeetingsRequest)
    /// Something the Meet extension saw on a call; answered only when the app refuses it.
    case meet(MeetSignal)
}

/// Asks the app to hear the audio file sent with the request as an open file descriptor.
public struct TranscribeRequest: Sendable, Equatable, Encodable {
    /// A locale identifier such as en-US, or nil for the app's own choice.
    public let locale: String?
    /// True for text with the dictionary, replacements and snippets applied, false for raw text.
    public let shaped: Bool
    /// True to receive update events while the file is heard.
    public let live: Bool

    /// Makes a request; the file goes with it as a descriptor.
    public init(locale: String? = nil, shaped: Bool = true, live: Bool = false) {
        self.locale = locale
        self.shaped = shaped
        self.live = live
    }
}
