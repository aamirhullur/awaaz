import AwaazCore
import Darwin

/// Reports the element that has keyboard focus; the real reader asks the Accessibility API.
public protocol FocusReading: Sendable {
    /// The focused element right now, or nil when nothing text-like is focused.
    func snapshot() -> FocusSnapshot?
    /// The focused element a take reads at its press, `front` being the app in front: the one with keyboard focus, unless Awaaz holds the keys while another app is in front.
    func snapshot(front: pid_t?) -> FocusSnapshot?
    /// The characters around the focused element's caret right now, or nil when it cannot say.
    func surroundings() -> CaretSurroundings?
}

extension FocusReading {
    /// A reader with no own panel to look past reads the focus as it is.
    public func snapshot(front: pid_t?) -> FocusSnapshot? { snapshot() }

    /// A reader that knows nothing of the text: the paste is spaced as if it could not be read.
    public func surroundings() -> CaretSurroundings? { nil }
}
