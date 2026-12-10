import AwaazCore

/// Reports the element that has keyboard focus; the real reader asks the Accessibility API.
public protocol FocusReading: Sendable {
    /// The focused element right now, or nil when nothing text-like is focused.
    func snapshot() -> FocusSnapshot?
    /// The characters around the focused element's caret right now, or nil when it cannot say.
    func surroundings() -> CaretSurroundings?
}

extension FocusReading {
    /// A reader that knows nothing of the text: the paste is spaced as if it could not be read.
    public func surroundings() -> CaretSurroundings? { nil }
}
