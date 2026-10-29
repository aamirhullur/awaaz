import AwaazCore

/// The focus guard: pure rules over the focus at release, where the text goes.
public enum InsertionPolicy {
    /// Pastes into whatever editable, non-secure element has focus at release, in whichever
    /// app: clicking into another field while holding the key is how a person picks where the
    /// text lands (2026-10-04). Until then the text went only into the app
    /// and kind of element focused at the press, and anywhere else onto the clipboard. A secure
    /// element gets nothing, not even a clipboard copy.
    public static func decide(now: FocusSnapshot?) -> InsertionDecision {
        guard let now else {
            return .clipboardOnly(reason: "No element has keyboard focus.")
        }
        guard !now.isSecure else {
            return .refuse(reason: "The focused field is a password field.")
        }
        guard now.isEditable else {
            return .clipboardOnly(
                reason: "The focused element (\(now.role)) does not accept typed text.")
        }
        return .paste
    }
}
