import AwaazCore

/// Reports the element that has keyboard focus; the real reader asks the Accessibility API.
public protocol FocusReading: Sendable {
    // ADR 0005 D46
    /// The focused element right now, or nil when nothing text-like is focused. Only a caller that uses `insertionPoint` passes locatingCaret: finding the caret on screen can hold a browser for seconds in a long text. Without it `caretFrame` is nil.
    func snapshot(locatingCaret: Bool) -> FocusSnapshot?
    /// The characters around the focused element's caret right now, or nil when it cannot say.
    func surroundings() -> CaretSurroundings?
    // ADR 0005 D258
    /// The web class names on the focused element and its nearest ancestors, empty for a native one; nil when it cannot say.
    func classNames() -> [String]?
}

extension FocusReading {
    /// A reader that knows nothing of the text: the paste is spaced as if it could not be read.
    public func surroundings() -> CaretSurroundings? { nil }

    /// A reader that knows nothing of the element: a list stays on one line.
    public func classNames() -> [String]? { nil }
}
