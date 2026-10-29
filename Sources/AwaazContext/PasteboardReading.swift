/// The two things the clipboard watcher asks a pasteboard.
public protocol PasteboardReading: Sendable {
    /// Moves on every write to the pasteboard.
    var changeCount: Int { get }
    /// The plain text on the pasteboard, if any.
    func string() -> String?
}
