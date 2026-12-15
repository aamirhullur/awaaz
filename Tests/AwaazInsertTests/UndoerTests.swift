import ApplicationServices
import AwaazCore
import AwaazTestSupport
import Foundation
import Testing

@testable import AwaazInsert

@MainActor @Suite struct UndoerTests {
    let log = ActionLog()
    let receipt = UndoPolicyTests.receipt
    static let focused = FieldElement(AXUIElementCreateApplication(1))
    static let other = FieldElement(AXUIElementCreateApplication(2))

    func undoer(_ editor: FakeFieldEditor, _ events: FakeKeyEvents) -> Undoer {
        Undoer(field: editor, events: events, clock: TestClock())
    }

    func editor(
        settable: Bool = true, value: String = "Hi. Hello there. More", web: Bool = false
    ) -> FakeFieldEditor {
        FakeFieldEditor(
            bundleID: "com.apple.Notes",
            field: EditableField(
                isEditable: true, isSecure: false, isSelectedTextSettable: settable, value: value,
                isWebContent: web, element: Self.focused),
            log: log)
    }

    @Test func nothingToUndoWithoutAReceipt() async {
        let outcome = await undoer(editor(), FakeKeyEvents(log: log)).undo(nil)
        #expect(outcome == .nothingToUndo)
        #expect(log.actions.isEmpty)
    }

    @Test func selectsExactlyThePastedRangeThenClearsTheSelection() async {
        let outcome = await undoer(editor(), FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .undone)
        #expect(log.actions == [.select(4..<16), .replaceSelection("")])
    }

    @Test func fallsBackToOneDeleteKeyWhenTheSelectedTextIsNotSettable() async {
        let outcome = await undoer(editor(settable: false), FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .undone)
        #expect(log.actions == [.select(4..<16), .post(.delete)])
        #expect(KeyStroke.delete == KeyStroke(keyCode: 51, flags: []))
    }

    @Test func webContentDeletesWithOneDeleteKeyThoughTheSelectedTextIsSettable() async {
        let outcome = await undoer(editor(web: true), FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .undone)
        #expect(log.actions == [.select(4..<16), .post(.delete)])
    }

    nonisolated static let deletions: [(settable: Bool, web: Bool, deletion: PasteAction)] = [
        (true, false, .replaceSelection("")), (true, true, .post(.delete)),
        (false, false, .post(.delete)),
    ]

    @Test(arguments: deletions)
    func deletesOnlyOnceTheFieldShowsTheSelection(
        settable: Bool, web: Bool, deletion: PasteAction
    ) async {
        let editor = editor(settable: settable, web: web)
        editor.update { $0.selectsAtOnce = false }
        let clock = TestClock()
        let undoer = Undoer(field: editor, events: FakeKeyEvents(log: log), clock: clock)
        let undo = Task { await undoer.undo(receipt) }
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || log.actions.count > 1 }
        #expect(log.actions == [.select(4..<16)])
        editor.land()
        #expect(await undo.value == .undone)
        #expect(log.actions == [.select(4..<16), deletion])
    }

    @Test(arguments: deletions)
    func aSelectionTheFieldNeverShowsIsRefusedAtTheDeadline(
        settable: Bool, web: Bool, deletion: PasteAction
    ) async {
        let editor = editor(settable: settable, web: web)
        editor.update { $0.selectsAtOnce = false }
        let clock = TestClock()
        let undoer = Undoer(field: editor, events: FakeKeyEvents(log: log), clock: clock)
        let undo = Task { await undoer.undo(receipt) }
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || log.actions.count > 1 }
        await clock.advance(by: Undoer.selectionDeadline)
        #expect(
            await undo.value
                == .refused(reason: "The field did not show the pasted text selected."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test(arguments: deletions)
    func aFocusMoveDuringTheWaitTouchesNothing(
        settable: Bool, web: Bool, deletion: PasteAction
    ) async {
        let editor = editor(settable: settable, web: web)
        editor.update { $0.selectsAtOnce = false }
        let clock = TestClock()
        let undoer = Undoer(field: editor, events: FakeKeyEvents(log: log), clock: clock)
        let undo = Task { await undoer.undo(receipt) }
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || log.actions.count > 1 }
        editor.update { $0.field?.element = Self.other }
        editor.land()
        #expect(await undo.value == .refused(reason: "The field changed before the deletion."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test func textChangedDuringTheWaitTouchesNothing() async {
        let editor = editor()
        editor.update { $0.selectsAtOnce = false }
        let clock = TestClock()
        let undoer = Undoer(field: editor, events: FakeKeyEvents(log: log), clock: clock)
        let undo = Task { await undoer.undo(receipt) }
        _ = await clock.run(budget: .zero) { clock.sleeping == 1 || log.actions.count > 1 }
        editor.update { $0.field?.value = "Hi. Hello, there. More" }
        editor.land()
        #expect(await undo.value == .refused(reason: "The field changed before the deletion."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test func aFieldWithoutAnElementIsRefused() async {
        let editor = editor()
        editor.update { $0.field?.element = nil }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The field changed before the deletion."))
        #expect(log.actions.isEmpty)
    }

    @Test func ownWriteIsAnnouncedBeforeTheSelection() async {
        var receipt = receipt
        receipt.pid = 9
        let undoer = Undoer(
            field: editor(), events: FakeKeyEvents(log: log), writes: FakeOwnWrites(log: log),
            clock: TestClock())
        #expect(await undoer.undo(receipt) == .undone)
        #expect(log.actions == [.ownWrite(9), .select(4..<16), .replaceSelection("")])
    }

    @Test func aRefusedUndoAnnouncesNoWrite() async {
        let editor = editor(value: "Hi. Hello, there. More")
        let undoer = Undoer(
            field: editor, events: FakeKeyEvents(log: log), writes: FakeOwnWrites(log: log),
            clock: TestClock())
        _ = await undoer.undo(receipt)
        #expect(log.actions.isEmpty)
    }

    @Test func changedTextTouchesNothing() async {
        let editor = editor(value: "Hi. Hello, there. More")
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        guard case .refused = outcome else {
            Issue.record("expected a refusal, got \(outcome)")
            return
        }
        #expect(log.actions.isEmpty)
    }

    @Test func anotherAppInFrontTouchesNothing() async {
        let editor = editor()
        editor.update { $0.bundleID = "com.apple.mail" }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The app the text went to is not in front."))
        #expect(log.actions.isEmpty)
    }

    @Test func aRefusedSelectionDeletesNothing() async {
        let editor = editor()
        editor.update { $0.selects = false }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The field would not select the pasted text."))
        #expect(log.actions.isEmpty)
    }

    @Test func aRefusedWriteIsNotRetriedWithDelete() async {
        let editor = editor()
        editor.update { $0.replaces = false }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The field refused the deletion."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test func aDeleteKeyThatCannotBeSentFails() async {
        let events = FakeKeyEvents(log: log)
        events.fail()
        let outcome = await undoer(editor(settable: false), events).undo(receipt)
        #expect(outcome == .refused(reason: "The Delete key could not be sent."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test func anUndoInAnotherAppNeverAsksItOnTheMainThread() async {
        var receipt = receipt
        receipt.pid = 9
        let editor = editor()
        #expect(await undoer(editor, FakeKeyEvents(log: log)).undo(receipt) == .undone)
        #expect(editor.asks > 0)
        #expect(editor.mainThreadAsks == 0)
        #expect(editor.swiftPoolAsks == 0)
    }

    @Test func anUndoInAwaazItselfAsksOnTheMainThread() async {
        var receipt = receipt
        receipt.pid = getpid()
        let editor = editor()
        editor.update { $0.field?.element = Self.awaaz }
        #expect(await undoer(editor, FakeKeyEvents(log: log)).undo(receipt) == .undone)
        #expect(editor.asks > 0)
        #expect(editor.mainThreadAsks == editor.asks)
        #expect(editor.swiftPoolAsks == 0)
    }

    static let awaaz = FieldElement(AXUIElementCreateApplication(getpid()))

    @Test func theDeletionGoesToTheFieldItCheckedThoughTheFocusMovesRightAfter() async {
        var receipt = receipt
        receipt.pid = 9
        let editor = editor()
        let other = Self.other
        editor.update { $0.afterRead = (2, { $0.field?.element = other }) }
        #expect(await undoer(editor, FakeKeyEvents(log: log)).undo(receipt) == .undone)
        #expect(editor.replacedIn == [Self.focused])
    }

    @Test func awaazComingForwardAfterTheLastCheckPostsNoDelete() async {
        var receipt = receipt
        receipt.pid = 9
        let editor = editor(web: true)
        editor.update { $0.afterRead = (2, { $0.bundleID = "com.razah.awaaz" }) }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The field changed before the deletion."))
        #expect(log.actions == [.select(4..<16)])
    }

    @Test func awaazComingForwardWhileTheSelectionIsPendingIsNeverAskedOffTheMainThread() async {
        var receipt = receipt
        receipt.pid = 9
        let editor = editor()
        let awaaz = Self.awaaz
        editor.update {
            $0.onSelect = {
                $0.bundleID = "com.razah.awaaz"
                $0.field?.element = awaaz
            }
        }
        let outcome = await undoer(editor, FakeKeyEvents(log: log)).undo(receipt)
        #expect(outcome == .refused(reason: "The field changed before the deletion."))
        #expect(log.actions == [.select(4..<16)])
        #expect(editor.ownAsksOffMain == 0)
    }

    // ADR 0005 D255
    @Test func anUndoLooksTheFocusUpOnlyForItsFirstReadAndItsLastCheck() async {
        var receipt = receipt
        receipt.pid = 9
        let undoer = undoer(editor(), FakeKeyEvents(log: log))
        let lookups = FocusLookups()
        let outcome = await AccessibilityRequests.$lookUpFocusedPID.withValue(lookups.lookUp) {
            await undoer.undo(receipt)
        }
        #expect(outcome == .undone)
        #expect(lookups.count == 2)
    }
}
