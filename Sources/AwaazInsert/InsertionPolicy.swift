import AwaazCore

/// The focus guard: pure rules over the focus at release, where the text goes.
public enum InsertionPolicy {
    // ADR 0005 D232
    /// Pastes into whatever editable, non-secure element has focus at release, in whichever app.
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
