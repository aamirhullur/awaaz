import AwaazCore
import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import AwaazInsert

@MainActor @Suite struct PasterTests {
    let log = ActionLog()
    let clock = TestClock()
    let previous = PasteboardContents(items: [
        [PasteboardContents.stringType: Data("before".utf8), "public.rtf": Data([1, 2, 3])],
        ["public.png": Data([9, 9])],
    ])
    let context = TakeContext(
        appBundleID: "com.apple.Notes", appName: "Notes", windowTitle: "Ideas",
        focus: FocusSnapshot(
            pid: 42, role: "AXTextArea", isEditable: true, isSecure: false, caret: 10),
        selection: nil, fieldText: nil, clipboard: nil, startedAt: .now)

    func paster(_ pasteboard: FakePasteboard, _ events: FakeKeyEvents) -> Paster {
        Paster(
            events: events, pasteboard: pasteboard, restoreDelay: .milliseconds(20), clock: clock)
    }

    func mainQueueRan() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @Test func snapshotsWritesTextThenPostsCommandV() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        _ = try paster(pasteboard, events).paste("hello world", context: context)
        #expect(
            log.actions == [.snapshot, .write(.text("hello world")), .post(.commandV)])
    }

    @Test func textItemCarriesStringTransientAndConcealedTypes() {
        let contents = PasteboardContents.text("hi")
        #expect(contents.items.count == 1)
        let item = contents.items[0]
        #expect(item[PasteboardContents.stringType] == Data("hi".utf8))
        #expect(item[PasteboardContents.transientType] == Data())
        #expect(item[PasteboardContents.concealedType] == Data())
        #expect(item.count == 3)
    }

    @Test func receiptRecordsTextAppAndAnchor() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        let before = Date.now
        let receipt = try paster(pasteboard, events).paste("hello", context: context)
        #expect(receipt.text == "hello")
        #expect(receipt.appName == "Notes")
        #expect(receipt.bundleID == "com.apple.Notes")
        #expect(receipt.anchorCaret == 15)
        #expect(receipt.pid == 42)
        #expect(receipt.insertedAt >= before)
        #expect(receipt.insertedAt <= Date.now)
    }

    @Test func anchorCountsUTF16UnitsAndNeedsACaret() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        let emoji = try paster(pasteboard, events).paste("a\u{1F600}", context: context)
        #expect(emoji.anchorCaret == 13)
        var noFocus = context
        noFocus.focus = nil
        let receipt = try paster(pasteboard, events).paste("x", context: noFocus)
        #expect(receipt.anchorCaret == nil)
    }

    @Test func restoresThePreviousContentsInFullAfterTheDelay() async throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        _ = try paster(pasteboard, events).paste("hello", context: context)
        #expect(pasteboard.current == .text("hello"))
        try #require(await clock.run { pasteboard.current == previous })
        #expect(clock.now.offset == .milliseconds(20))
        #expect(log.actions.last == .write(previous))
        #expect(log.actions.count == 4)
    }

    @Test func aConcealedPreviousItemIsNotRestoredAndThePasteboardIsCleared() async throws {
        let secret = PasteboardContents(items: [
            [
                PasteboardContents.stringType: Data("hunter2".utf8),
                PasteboardContents.concealedType: Data(),
            ]
        ])
        let pasteboard = FakePasteboard(contents: secret, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        _ = try paster(pasteboard, events).paste("hello", context: context)
        try #require(await clock.run { pasteboard.current.items.isEmpty })
        #expect(log.actions.last == .write(PasteboardContents(items: [])))
        #expect(log.actions.count == 4)
    }

    @Test func restorableKeepsEveryItemAndTypeWhenNothingIsConcealed() {
        let mixed = PasteboardContents(items: [
            [
                PasteboardContents.stringType: Data("a".utf8),
                PasteboardContents.transientType: Data(),
                "public.html": Data("<b>a</b>".utf8),
            ],
            ["public.png": Data([9, 9])],
        ])
        #expect(mixed.restorable == mixed)
        let image = PasteboardContents(items: [["public.png": Data([1])]])
        #expect(image.restorable == image)
    }

    @Test func restorableIsEmptyWhenAnyItemIsConcealed() {
        let mixed = PasteboardContents(items: [
            [PasteboardContents.stringType: Data("a".utf8)],
            [PasteboardContents.concealedType: Data(), "public.png": Data([1])],
        ])
        #expect(mixed.restorable.items.isEmpty)
        #expect(PasteboardContents(items: []).restorable.items.isEmpty)
        #expect(PasteboardContents.text("a").restorable.items.isEmpty)
        #expect(PasteboardContents.copiedTake("a").restorable == .copiedTake("a"))
    }

    @Test func leavesThePasteboardAloneWhenSomeoneElseWroteMeanwhile() async throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        _ = try paster(pasteboard, events).paste("hello", context: context)
        let theirs = PasteboardContents.text("theirs")
        pasteboard.writeFromElsewhere(theirs)
        try #require(await clock.run { pasteboard.changeCountReads == 1 })
        #expect(pasteboard.current == theirs)
        #expect(log.actions.count == 3)
    }

    @Test func failedKeyStrokeThrowsAndLeavesTheTextOnThePasteboard() async throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        events.fail()
        #expect(throws: PasteFailure.keyEventUnavailable(.commandV)) {
            try paster(pasteboard, events).paste("hello", context: context)
        }
        await mainQueueRan()
        #expect(clock.sleeping == 0 && clock.woken == 0, "no restore was scheduled")
        #expect(pasteboard.current == .text("hello"))
        #expect(log.actions == [.snapshot, .write(.text("hello"))])
    }

    @Test func rejectedPasteboardWriteThrowsBeforeAnyKeyStroke() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        pasteboard.rejectWrites()
        #expect(throws: PasteFailure.pasteboardRejected(itemCount: 1)) {
            try paster(pasteboard, events).paste("hello", context: context)
        }
        #expect(log.actions == [.snapshot])
    }

    @Test func aRejectedWriteLeavesThePreviousContentsOnThePasteboard() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        pasteboard.rejectNextWrite()
        #expect(throws: PasteFailure.pasteboardRejected(itemCount: 1)) {
            try paster(pasteboard, events).paste("hello", context: context)
        }
        #expect(pasteboard.current == previous)
        #expect(log.actions == [.snapshot, .write(previous)])
    }

    @Test func copyLeavesMarkedTextWithoutAKeyStrokeOrARestore() async throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        try paster(pasteboard, events).copy("hello")
        await mainQueueRan()
        #expect(clock.sleeping == 0 && clock.woken == 0, "no restore was scheduled")
        #expect(log.actions == [.snapshot, .write(.copiedTake("hello"))])
        #expect(pasteboard.current == .copiedTake("hello"))
        let item = try #require(pasteboard.current.items.first)
        #expect(item[PasteboardContents.concealedType] != nil)
        #expect(item[PasteboardContents.transientType] != nil)
        #expect(item[PasteboardContents.takeType] != nil)
    }

    @Test func aRejectedCopyLeavesThePreviousContentsOnThePasteboard() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        pasteboard.rejectNextWrite()
        #expect(throws: PasteFailure.pasteboardRejected(itemCount: 1)) {
            try paster(pasteboard, events).copy("hello")
        }
        #expect(pasteboard.current == previous)
        #expect(log.actions == [.snapshot, .write(previous)])
    }

    @Test func aCopiedTakeComesBackAfterTheNextPaste() async throws {
        let pasteboard = FakePasteboard(contents: .copiedTake("carried"), changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        _ = try paster(pasteboard, events).paste("hello", context: context)
        // ADR 0013 D202
        try #require(await clock.run { pasteboard.current == .copiedTake("carried") })
    }

    @Test func ownWriteIsAnnouncedBeforeTheKeyStroke() throws {
        let pasteboard = FakePasteboard(contents: previous, changeCount: 5, log: log)
        let events = FakeKeyEvents(log: log)
        let writes = FakeOwnWrites(log: log)
        let paster = Paster(
            events: events, pasteboard: pasteboard, restoreDelay: .milliseconds(20), clock: clock,
            writes: writes)
        _ = try paster.paste("hello", context: context)
        #expect(
            log.actions == [
                .snapshot, .write(.text("hello")), .ownWrite(42), .post(.commandV),
            ])
    }

    @Test func productionInitialiserBuildsWithoutTouchingTheSystem() {
        _ = Paster()
        #expect(KeyStroke.commandV.keyCode == 9)
        #expect(KeyStroke.commandV.flags == .maskCommand)
    }
}
