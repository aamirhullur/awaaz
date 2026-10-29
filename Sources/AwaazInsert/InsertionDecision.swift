/// Whether the text goes into the focused field, stays on the clipboard, or goes nowhere, and why.
public enum InsertionDecision: Sendable, Equatable {
    case paste
    case clipboardOnly(reason: String)
    /// Neither pasted nor copied: the focused field is secure, and a copy of what was said into
    /// it would sit where every clipboard reader could see it.
    case refuse(reason: String)
}
