/// How an undo of the last take ended.
public enum UndoOutcome: Sendable, Equatable {
    /// The pasted text was found where it went and deleted.
    case undone
    /// There is no paste to undo.
    case nothingToUndo
    /// Nothing was touched: the text could not be proven still there, or the field refused.
    case refused(reason: String)
}
