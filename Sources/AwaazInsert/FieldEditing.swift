/// The reads and writes an undo makes on the focused text field; the real one goes through the
/// Accessibility API, tests answer with a fake.
public protocol FieldEditing: Sendable {
    /// The bundle identifier of the frontmost app.
    func frontmostBundleID() -> String?
    /// The element with keyboard focus, or nil when nothing is focused.
    func focusedField() -> EditableField?
    /// Selects the UTF-16 `range` in the focused element; false when it refused.
    func select(_ range: Range<Int>) -> Bool
    /// Replaces the focused element's selection through its selected text attribute; false when
    /// the write failed.
    func replaceSelection(with text: String) -> Bool
}
