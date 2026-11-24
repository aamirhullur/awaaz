import AwaazCore

/// The reads and writes an undo makes on the focused text field.
public protocol FieldEditing: Sendable {
    /// The bundle identifier of the frontmost app.
    func frontmostBundleID() -> String?
    /// The element with keyboard focus, or nil when nothing is focused.
    func focusedField() -> EditableField?
    /// Selects the UTF-16 `range` in the focused element; false when it refused.
    func select(_ range: Range<Int>) -> Bool
    /// The focused element's selected UTF-16 range now, then after each change to it, nil when unreadable; the stream ends when the element cannot be watched.
    func selections() -> AsyncStream<Range<Int>?>
    /// Replaces the focused element's selection through its selected text attribute; false when the write failed.
    func replaceSelection(with text: String) -> Bool
}

extension FieldEditing {
    // ADR 0005 D254
    /// The focused field an undo of receipt acts on, asked of the receipt's app once it is in front; nil while another app is.
    public func focusedField(for receipt: Receipt) async -> EditableField? {
        guard let bundleID = receipt.bundleID, bundleID == frontmostBundleID() else { return nil }
        return await AccessibilityRequests.ask(receipt.pid) { focusedField() }
    }
}
