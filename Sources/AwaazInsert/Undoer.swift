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
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: field.frontmostBundleID(), field: focused)
        guard case .delete(let range) = decision, let focused else {
            if case .refuse(let reason) = decision {
                Log.insert.notice("undo refused: \(reason, privacy: .public)")
                return (.refused(reason: reason), nil)
            }
            return (.refused(reason: "No element has keyboard focus."), nil)
        }
        // ADR 0005 D254
        guard let target = focused.element else {
            Log.insert.notice("undo refused: the field cannot be named")
            return (.refused(reason: "The field changed before the deletion."), nil)
        }
        writes?.awaazWillWrite(pid: receipt.pid)
        guard await ask(target, { $0.select(range, in: target) }) else {
            Log.insert.notice("undo refused: the field would not select the pasted text")
            return (.refused(reason: "The field would not select the pasted text."), nil)
        }
        guard await shows(range, in: await ask(target, { $0.selections(of: target) })) else {
            Log.insert.notice("undo refused: the field did not show the pasted text selected")
            return (.refused(reason: "The field did not show the pasted text selected."), nil)
        }
        // ADR 0005 D253
        if focused.isSelectedTextSettable, !focused.isWebContent {
            // ADR 0005 D145
            let deleted = await askFocused(target) { field -> Bool? in
                guard Self.stillSelects(range, in: target, for: receipt, field) else { return nil }
                return field.replaceSelection(with: "", in: target)
            }
            guard let deleted else { return (Self.changed(), nil) }
            guard deleted else {
                Log.insert.error("undo failed: the field refused the deletion")
                return (.refused(reason: "The field refused the deletion."), nil)
            }
        } else {
            // ADR 0005 D254
            guard
                await askFocused(
                    target, { Self.stillSelects(range, in: target, for: receipt, $0) }),
                field.frontmostBundleID() == receipt.bundleID
            else { return (Self.changed(), nil) }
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

    // ADR 0005 D254
    private func ask<T: Sendable>(
        _ target: FieldElement, _ request: @escaping @Sendable (any FieldEditing) -> T
    ) async -> T {
        let field = field
        return await AccessibilityRequests.ask(target.pid) { request(field) }
    }

    // ADR 0005 D255
    private func askFocused<T: Sendable>(
        _ target: FieldElement, _ request: @escaping @Sendable (any FieldEditing) -> T
    ) async -> T {
        let field = field
        return await AccessibilityRequests.askFocused(target.pid) { request(field) }
    }

    private static func changed() -> UndoOutcome {
        Log.insert.notice("undo refused: the field changed before the deletion")
        return .refused(reason: "The field changed before the deletion.")
    }

    // ADR 0005 D253
    private static func stillSelects(
        _ range: Range<Int>, in target: FieldElement, for receipt: Receipt,
        _ field: any FieldEditing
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
