/// Whether an undo may delete, and what: the pasted text's UTF-16 range in the field, or why not.
public enum UndoDecision: Sendable, Equatable {
    case delete(Range<Int>)
    case refuse(reason: String)
}
