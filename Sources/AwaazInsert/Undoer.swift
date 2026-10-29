import AwaazCore
import os

/// Removes the last paste, and only when `UndoPolicy` proves it is still there: selects exactly
/// the pasted range, then deletes it by setting the selected text to nothing, or with one Delete
/// key stroke where that attribute is not settable. Any failed check touches nothing.
public struct Undoer: Sendable {
    private let field: any FieldEditing
    private let events: any KeyEventPosting
    private let writes: (any OwnWriteObserving)?

    /// The production undoer: the Accessibility API and CGEvent key strokes. `writes` hears of
    /// each deletion just before it is made.
    public init(writes: (any OwnWriteObserving)? = nil) {
        self.init(field: AccessibilityFieldEditor(), events: SystemKeyEvents(), writes: writes)
    }

    /// An undoer over the given seams; tests pass fakes.
    public init(
        field: some FieldEditing, events: some KeyEventPosting,
        writes: (any OwnWriteObserving)? = nil
    ) {
        self.field = field
        self.events = events
        self.writes = writes
    }

    /// Undoes the paste `receipt` records; nil is nothing to undo.
    public func undo(_ receipt: Receipt?) -> UndoOutcome {
        guard let receipt else { return .nothingToUndo }
        let interval = Log.takes.beginInterval("undo")
        defer { Log.takes.endInterval("undo", interval) }
        let focused = field.focusedField()
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: field.frontmostBundleID(), field: focused)
        guard case .delete(let range) = decision, let focused else {
            if case .refuse(let reason) = decision {
                Log.insert.notice("undo refused: \(reason, privacy: .public)")
                return .refused(reason: reason)
            }
            return .refused(reason: "No element has keyboard focus.")
        }
        writes?.awaazWillWrite(pid: receipt.pid)
        guard field.select(range) else {
            Log.insert.notice("undo refused: the field would not select the pasted text")
            return .refused(reason: "The field would not select the pasted text.")
        }
        if focused.isSelectedTextSettable {
            // A failed write is not retried with Delete: the app may still apply it late.
            guard field.replaceSelection(with: "") else {
                Log.insert.error("undo failed: the field refused the deletion")
                return .refused(reason: "The field refused the deletion.")
            }
        } else {
            do {
                try events.post(.delete)
            } catch {
                Log.insert.error("undo failed: the Delete key could not be sent: \(error)")
                return .refused(reason: "The Delete key could not be sent.")
            }
        }
        Log.insert.info("undid a paste of \(receipt.text.count) characters")
        return .undone
    }
}
