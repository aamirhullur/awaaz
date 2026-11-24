/// Posts synthesized key strokes to the session; the real one goes through CGEvent.
public protocol KeyEventPosting: Sendable {
    /// Presses and releases the stroke, on the main actor where the key layout is read.
    @MainActor func post(_ stroke: KeyStroke) throws
}
