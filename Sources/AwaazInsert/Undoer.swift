import AwaazCore
import os

// ADR 0005 D250
/// Removes the last paste, and only when UndoPolicy proves it is still there.
public struct Undoer: Sendable {
    private let field: any FieldEditing
    private let events: any KeyEventPosting
    private let writes: (any OwnWriteObserving)?
    private let clock: any Clock<Duration>

    /// How long the field may take to show the pasted text selected before the undo is refused.
    public static let selectionDeadline: Duration = .milliseconds(500)

    /// The production undoer: the Accessibility API and CGEvent key strokes; writes hears of each deletion before it.
    public init(writes: (any OwnWriteObserving)? = nil) {
        self.init(field: AccessibilityFieldEditor(), events: SystemKeyEvents(), writes: writes)
    }

    /// An undoer over the given seams; tests pass fakes.
    public init(
        field: some FieldEditing, events: some KeyEventPosting,
        writes: (any OwnWriteObserving)? = nil, clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.field = field
        self.events = events
        self.writes = writes
        self.clock = clock
    }

    /// Undoes the paste `receipt` records; nil is nothing to undo.
    @MainActor public func undo(_ receipt: Receipt?) async -> UndoOutcome {
        await undoNamingField(receipt).outcome
    }

    /// Undoes the paste `receipt` records, and names the field it deleted from when it did.
    @MainActor public func undoNamingField(
        _ receipt: Receipt?
    ) async -> (outcome: UndoOutcome, field: FieldElement?) {
        guard let receipt else { return (.nothingToUndo, nil) }
        let interval = Log.takes.beginInterval("undo")
        defer { Log.takes.endInterval("undo", interval) }
        let focused = await field.focusedField(for: receipt)
        let range: Range<Int>
        switch UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: field.frontmostBundleID(), field: focused)
        {
        case .refuse(let reason): return refused(reason)
        case .delete(let found): range = found
        }
        // ADR 0005 D254
        guard let focused, let target = focused.element else { return refused(Self.changed) }
        writes?.awaazWillWrite(pid: receipt.pid)
        guard
            await AccessibilityRequests.ask(target.pid, { field.select(range, in: target) })
        else { return refused("The field would not select the pasted text.") }
        let selections = await AccessibilityRequests.ask(target.pid) {
            field.selections(of: target)
        }
        guard await shows(range, in: selections) else {
            return refused("The field did not show the pasted text selected.")
        }
        // ADR 0005 D253
        if focused.isSelectedTextSettable, !focused.isWebContent {
            // ADR 0005 D145
            let deleted = await AccessibilityRequests.askFocused(target.pid) { () -> Bool? in
                guard stillSelects(range, in: target, for: receipt) else { return nil }
                return field.replaceSelection(with: "", in: target)
            }
            guard let deleted else { return refused(Self.changed) }
            guard deleted else {
                Log.insert.error("undo failed: the field refused the deletion")
                return (.refused(reason: "The field refused the deletion."), nil)
            }
        } else {
            // ADR 0005 D254
            guard
                await AccessibilityRequests.askFocused(
                    target.pid, { stillSelects(range, in: target, for: receipt) }),
                field.frontmostBundleID() == receipt.bundleID
            else { return refused(Self.changed) }
            do {
                try events.post(.delete)
            } catch {
                Log.insert.error("undo failed: the Delete key could not be sent: \(error)")
                return (.refused(reason: "The Delete key could not be sent."), nil)
            }
        }
        Log.insert.info("undid a paste of \(receipt.text.count) characters")
        return (.undone, target)
    }

    private static let changed = "The field changed before the deletion."

    private func refused(_ reason: String) -> (outcome: UndoOutcome, field: FieldElement?) {
        Log.insert.notice("undo refused: \(reason, privacy: .public)")
        return (.refused(reason: reason), nil)
    }

    // ADR 0005 D253
    private func stillSelects(
        _ range: Range<Int>, in target: FieldElement, for receipt: Receipt
    ) -> Bool {
        guard let bundleID = receipt.bundleID, bundleID == field.frontmostBundleID(),
            let now = field.focusedField(), now.element == target, now.selection == range
        else { return false }
        return UndoPolicy.decide(receipt: receipt, frontmostBundleID: bundleID, field: now)
            == .delete(range)
    }

    // ADR 0005 D253
    private func shows(_ range: Range<Int>, in selections: AsyncStream<Range<Int>?>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await selection in selections where selection == range { return true }
                return false
            }
            group.addTask { [clock] in
                try? await clock.sleep(for: Self.selectionDeadline)
                return false
            }
            let shown = await group.next() ?? false
            group.cancelAll()
            return shown
        }
    }
}
