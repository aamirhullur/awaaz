import AwaazCore
import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import AwaazInsert

// ADR 0005 D247
@MainActor @Suite struct PasteInARowTests {
    let log = ActionLog()
    let clock = TestClock()
    let events: FakeKeyEvents
    let copied = PasteboardContents(items: [
        [PasteboardContents.stringType: Data("before".utf8), "public.rtf": Data([1, 2, 3])],
        ["public.png": Data([9, 9])],
    ])
    let context = TakeContext(
        appBundleID: "com.apple.Notes", appName: "Notes", windowTitle: "Ideas", focus: nil,
        selection: nil, fieldText: nil, clipboard: nil, startedAt: .now)

    init() {
        events = FakeKeyEvents(log: log)
    }

    func paster(_ pasteboard: FakePasteboard) -> Paster {
        Paster(
            events: events, pasteboard: pasteboard, restoreDelay: .milliseconds(20), clock: clock)
    }

    func restoresRan(_ count: Int) async throws {
        try #require(await clock.run { clock.woken == count && clock.sleeping == 0 })
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @Test func whatThePersonCopiedComesBackAfterTwoTakesInARow() async throws {
        let pasteboard = FakePasteboard(contents: copied, changeCount: 5, log: log)
        let paster = paster(pasteboard)
        _ = try paster.paste("one", context: context)
        _ = try paster.paste("two", context: context)
        #expect(pasteboard.current == .text("two"))
        try await restoresRan(2)
        #expect(pasteboard.current == copied)
    }

    @Test func whatThePersonCopiedComesBackAfterFiveTakesInARow() async throws {
        let pasteboard = FakePasteboard(contents: copied, changeCount: 5, log: log)
        let paster = paster(pasteboard)
        for number in 1...5 {
            _ = try paster.paste("take \(number)", context: context)
        }
        try await restoresRan(5)
        #expect(pasteboard.current == copied)
    }

    @Test func aCopyMadeBetweenTwoTakesIsTheOneThatComesBack() async throws {
        let pasteboard = FakePasteboard(contents: copied, changeCount: 5, log: log)
        let paster = paster(pasteboard)
        _ = try paster.paste("one", context: context)
        let newer = PasteboardContents(items: [
            [PasteboardContents.stringType: Data("newer".utf8)]
        ])
        pasteboard.writeFromElsewhere(newer)
        _ = try paster.paste("two", context: context)
        try await restoresRan(2)
        #expect(pasteboard.current == newer)
    }

    @Test func aSecretCopiedBeforeTwoTakesStillNeverComesBack() async throws {
        let secret = PasteboardContents(items: [
            [
                PasteboardContents.stringType: Data("hunter2".utf8),
                PasteboardContents.concealedType: Data(),
            ]
        ])
        let pasteboard = FakePasteboard(contents: secret, changeCount: 5, log: log)
        let paster = paster(pasteboard)
        _ = try paster.paste("one", context: context)
        _ = try paster.paste("two", context: context)
        try await restoresRan(2)
        #expect(pasteboard.current.items.isEmpty)
    }

    @Test func aRefusedSecondPastePutsBackWhatThePersonCopied() async throws {
        let pasteboard = FakePasteboard(contents: copied, changeCount: 5, log: log)
        let paster = paster(pasteboard)
        _ = try paster.paste("one", context: context)
        pasteboard.rejectNextWrite()
        #expect(throws: PasteFailure.pasteboardRejected(itemCount: 1)) {
            try paster.paste("two", context: context)
        }
        try await restoresRan(1)
        #expect(pasteboard.current == copied)
    }
}
