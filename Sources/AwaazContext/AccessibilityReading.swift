import Darwin

/// The system reads a context snapshot needs; the real one asks NSWorkspace and the
/// Accessibility API, tests answer with canned values.
public protocol AccessibilityReading: Sendable {
    /// The frontmost application, if any.
    func frontmostApp() -> FrontmostApp?
    /// The title of the process's focused window.
    func windowTitle(pid: pid_t) -> String?
    /// The selection and value of the element with keyboard focus; nothing for a secure field.
    func focusedText() -> FocusedText
}
