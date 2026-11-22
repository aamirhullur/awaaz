/// Whether the text goes into the focused field, stays on the clipboard, or goes nowhere, and why.
public enum InsertionDecision: Sendable, Equatable {
    case paste
    case clipboardOnly(reason: String)
    // ADR 0005 D231
    /// Neither pasted nor copied: the focused field is secure.
    case refuse(reason: String)
}
