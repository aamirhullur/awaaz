/// Posts synthesized key strokes to the session; the real one goes through CGEvent.
public protocol KeyEventPosting: Sendable {
    /// Presses and releases the stroke.
    func post(_ stroke: KeyStroke) throws
}
