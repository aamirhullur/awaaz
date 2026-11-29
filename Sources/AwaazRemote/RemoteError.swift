/// Why the server could not start or a client could not connect.
public enum RemoteError: Error, Sendable, Equatable {
    case pathTooLong
    case alreadyRunning
    case notRunning
    /// The path holds something that is not this server's socket; it is left alone.
    case occupied(String)
    /// The socket's folder is missing, a link, not the user's own, or open to others.
    case unsafeFolder(String)
    /// The client was sent more events than it took, so the connection was closed.
    case tooManyEvents
    case system(call: String, errno: Int32)
}
