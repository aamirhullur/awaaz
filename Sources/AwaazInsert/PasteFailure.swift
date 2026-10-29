/// Why a paste did not happen.
public enum PasteFailure: Error, Sendable, Equatable {
    /// The pasteboard refused the items.
    case pasteboardRejected(itemCount: Int)
    /// The key stroke could not be synthesized, usually for want of Accessibility.
    case keyEventUnavailable(KeyStroke)
}
