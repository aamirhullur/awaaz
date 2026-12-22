import AwaazCore
import AwaazHotkey
import AwaazInsert
import AwaazStore
import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

// ADR 0019 D19
@Suite(.serialized) struct PutItBackTests {
    typealias Rig = TakeCoordinatorLearningTests.Rig

    static let said = "Let's meet on Monday, no wait, on Tuesday"
    static let typed = "Let's meet on Tuesday"

    private let rigs = TakeCoordinatorLearningTests()

    private func withRig(
        hearing heard: String = said, cutting words: Set<Int> = [2, 3, 4, 5], learn: Bool = false,
        undoKeyIsDrawn: Bool = true, _ body: (Rig) async throws -> Void
    ) async throws {
        try await rigs.withRig(
            takes: [heard], learn: learn, cutter: FakeCutter(cutting: words),
            undoKeyIsDrawn: undoKeyIsDrawn, body)
    }

    private func landsAtTheStart(_ rig: Rig) {
        rig.pastes.afterNextPaste { [field = rig.field, pastes = rig.pastes] in
            field.value = (pastes.texts.last ?? "") + field.value
        }
    }

    private func speakUntilTheOffer(_ rig: Rig) async throws {
        landsAtTheStart(rig)
        let fed = rig.recognizer.fed
        let stored = try rig.store.takes(limit: 100).count
        rig.coordinator.hotkeyEvent(.down)
        #expect(await eventually { rig.recognizer.fed == fed + 10 })
        rig.coordinator.hotkeyEvent(.up)
        #expect(await eventually { (try? rig.store.takes(limit: 100).count) == stored + 1 })
        #expect(await rig.clock.run { rig.notice != nil })
    }

    private func finalText(_ rig: Rig) throws -> String? {
        try rig.store.takes(limit: 1).first?.finalText
    }

    @Test func theWordsTakenOutAreShownWithAWayBack() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            #expect(rig.pastes.texts == [Self.typed + " "])
            let notice = try #require(rig.notice)
            #expect(notice.caption == "on Monday, no wait,")
            #expect(notice.crossesOutCaption)
            #expect(notice.action == "Put it back")
            #expect(notice.showsKeys)
            #expect(
                notice.announcement
                    == "Took out \"on Monday, no wait,\". Put it back with Control Option Z.")
            let end = rig.clock.now.advanced(by: .milliseconds(4500))
            #expect(await eventually { rig.clock.deadlines.contains(end) })
            await rig.clock.advance(by: .milliseconds(4400))
            #expect(rig.notice == notice)
            await rig.clock.advance(by: .milliseconds(200))
            #expect(rig.preview.phase == .idle)
        }
    }

    // ADR 0019 D20
    @Test func theKeyPutsTheWordsBackAndPressedAgainTakesTheTextOut() async throws {
        try await withRig { rig in
            rig.history.store = rig.store
            rig.field.value = "See you there."
            try await speakUntilTheOffer(rig)
            #expect(rig.field.value == Self.typed + " See you there.")
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == Self.said + " See you there.")
            #expect(rig.notice == PreviewNotice.wordsBack)
            #expect(rig.history.rows.map(\.finalText) == [Self.said])
            #expect(try rig.store.takes(limit: 1).first?.receipt?.text == Self.said + " ")
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == "See you there.")
            #expect(rig.preview.phase == .undone)
            #expect(!rig.coordinator.canUndo)
        }
    }

    @Test func aClickPutsTheWordsBack() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            landsAtTheStart(rig)
            rig.preview.noticeActionFrame = CGRect(x: 0, y: 0, width: 10, height: 10)
            #expect(rig.preview.tapNotice(at: CGPoint(x: 5, y: 5)))
            #expect(await eventually { rig.notice == PreviewNotice.wordsBack })
            #expect(rig.field.value == Self.said + " ")
            #expect(try finalText(rig) == Self.said)
        }
    }

    @Test func theKeyStillPutsTheWordsBackOnceThePillIsGone() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            #expect(await rig.clock.run { rig.preview.phase == .idle })
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == Self.said + " ")
            #expect(rig.notice == PreviewNotice.wordsBack)
        }
    }

    @Test func everythingButTheCutIsAsItWouldHaveBeen() async throws {
        let heard = "um log into Etme on Monday, no wait, on Tuesday new line Thanks"
        try await rigs.withRig(
            takes: [heard], learn: false, cutter: FakeCutter(cutting: [3, 4, 5, 6]),
            setUp: { store in
                try store.learnReplacement(Replacement(spoken: "etme", written: "Aetme"))
            }
        ) { rig in
            try await speakUntilTheOffer(rig)
            #expect(rig.field.value == "log into Aetme on Tuesday\nThanks ")
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(
                rig.field.value
                    == "um log into Aetme on Monday, no wait, on Tuesday\nThanks ")
        }
    }

    @Test(arguments: [
        ("Um, let's meet on Tuesday", "Let's meet on Tuesday"),
        ("put it on the the shelf", "put it on the shelf"),
        ("I think I think we should go", "I think we should go"),
    ])
    func aFillerOrAStutterShowsNothingNew(heard: String, typed: String) async throws {
        try await withRig(hearing: heard, cutting: []) { rig in
            var announced: [String] = []
            rig.preview.announce = { announced.append($0) }
            landsAtTheStart(rig)
            try await rigs.speak(rig)
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.field.value == typed + " ")
            #expect(rig.notice == nil)
            #expect(!announced.contains { $0.hasPrefix("Took out") })
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value.isEmpty, "the first press is still Undo Last Take")
            #expect(rig.preview.phase == .undone)
        }
    }

    @Test func aChangedTextIsLeftAloneAndTheWordsCanStillGoBack() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            let edited = "Let's all meet on Tuesday "
            rig.field.value = edited
            let strokes = rig.pastes.strokes
            await rig.coordinator.undoLastTake()
            #expect(
                rig.preview.phase
                    == .error("Not put back, the text has changed. Your words are in Takes."))
            #expect(rig.field.value == edited)
            #expect(rig.pastes.strokes == strokes)
            #expect(try finalText(rig) == Self.typed)
            rig.field.value = Self.typed + " "
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == Self.said + " ")
        }
    }

    @Test func aFocusThatMovesLeavesTheWholeTakeOnTheClipboard() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            rig.field.movesFocusAfterDeletion = true
            let strokes = rig.pastes.strokes
            await rig.coordinator.undoLastTake()
            #expect(rig.pastes.strokes == strokes)
            #expect(rig.pastes.texts.last == Self.said + " ")
            #expect(rig.preview.phase == .clipboardFallback)
            #expect(try finalText(rig) == Self.said)
            #expect(!rig.coordinator.canUndo)
        }
    }

    // ADR 0005 D258
    @Test func aRefusedPasteboardNeverSaysTheTextWasCopied() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            #expect(await eventually { rig.pastes.changeCount == 2 }, "the clipboard is as it was")
            rig.pastes.rejectNextWrite()
            await rig.coordinator.undoLastTake()
            #expect(rig.preview.phase == .error("The text could not be copied"))
            #expect(try finalText(rig) == Self.said)
        }
    }

    // ADR 0009 D201
    @Test func aDictionaryNoticeKeepsTheKeyAndTheWordsComeAfterIt() async throws {
        try await withRig(
            hearing: "log into Etme on Monday, no wait, on Tuesday", cutting: [3, 4, 5, 6],
            learn: true
        ) { rig in
            try await speakUntilTheOffer(rig)
            #expect(await rig.clock.run { rig.preview.phase == .idle })
            let fixed = "log into Aetme on Tuesday"
            rig.field.value = fixed + " "
            rig.watcher?.deliver(try rigs.fixed(rig, to: fixed, ending: .timedOut))
            #expect(await eventually { rig.notice?.caption == "Added to your dictionary" })
            await rig.coordinator.undoLastTake()
            #expect(rig.records.isEmpty)
            #expect(rig.field.value == fixed + " ")
            #expect(rig.notice?.action == "Put back \"Etme\"")
            await rig.coordinator.undoLastTake()
            #expect(rig.pastes.texts.last == "Etme")
            rig.field.value = "log into Etme on Tuesday "
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == "log into Etme on Monday, no wait, on Tuesday ")
            #expect(rig.notice == PreviewNotice.wordsBack)
        }
    }

    @Test func aNewTakeEndsTheOfferAndTheKeyWaitsForIt() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            #expect(rig.notice == nil)
            await rig.coordinator.undoLastTake()
            #expect(rig.preview.phase == .error("Not put back. A take is still running."))
            #expect(rig.field.value == Self.typed + " ")
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await rig.clock.run { rig.preview.phase == .idle })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(rig.notice == nil)
            landsAtTheStart(rig)
            await rig.coordinator.undoLastTake()
            #expect(rig.field.value == Self.said + " ")
        }
    }

    @Test func aTakeStartedBeforeTheOfferIsShownEndsIt() async throws {
        try await withRig { rig in
            var announced: [String] = []
            rig.preview.announce = { announced.append($0) }
            landsAtTheStart(rig)
            let fed = rig.recognizer.fed
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 10 })
            rig.coordinator.hotkeyEvent(.up)
            #expect(
                await eventually { rig.coordinator.canUndo && !rig.coordinator.hasTakeInFlight })
            #expect(rig.preview.phase == .inserted)
            rig.coordinator.hotkeyEvent(.down)
            #expect(await eventually { rig.recognizer.fed == fed + 20 })
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
            #expect(await rig.clock.run { rig.preview.phase == .idle })
            await rig.clock.advance(by: .milliseconds(300))
            #expect(!announced.contains { $0.hasPrefix("Took out") })
        }
    }

    @Test func aSecondPressWhileTheWordsGoBackDoesNothing() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            landsAtTheStart(rig)
            rig.field.gate.close()
            let putBack = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.gate.isHolding })
            await rig.coordinator.undoLastTake()
            rig.field.gate.release()
            await putBack.value
            #expect(rig.field.value == Self.said + " ")
            #expect(rig.notice == PreviewNotice.wordsBack)
            #expect(rig.coordinator.canUndo)
        }
    }

    // ADR 0005 D253
    @Test func aLateRefusalLeavesANewerTakesPillAlone() async throws {
        try await withRig { rig in
            try await speakUntilTheOffer(rig)
            rig.field.showsSelection = false
            let putBack = Task { await rig.coordinator.undoLastTake() }
            #expect(await eventually { rig.field.isWatched })
            try await rigs.startsATakeAsTheWaitEnds(rig)
            await putBack.value
            #expect(rig.preview.phase == .listening)
            rig.coordinator.hotkeyEvent(.escape)
            #expect(await eventually { !rig.coordinator.hasTakeInFlight })
        }
    }

    // ADR 0019 D21
    @Test func wordsPutBackWhileTheTakeIsSavedAreSavedAndNotOfferedAgain() async throws {
        try await withRig { rig in
            var announced: [String] = []
            rig.preview.announce = { announced.append($0) }
            let (pressed, press) = AsyncStream.makeStream(of: Bool.self)
            rig.pastes.afterNextPaste {
                [coordinator = rig.coordinator, field = rig.field, pastes = rig.pastes] in
                field.value = pastes.texts.last ?? ""
                Task {
                    let saving = coordinator.hasTakeInFlight
                    await coordinator.undoLastTake()
                    press.yield(saving)
                    press.finish()
                }
            }
            try await rigs.speak(rig)
            var saving = false
            for await press in pressed { saving = press }
            #expect(saving, "the press missed the gap: the take had already ended")
            #expect(rig.pastes.texts.last == Self.said + " ")
            #expect(try finalText(rig) == Self.said)
            await rig.clock.advance(by: .milliseconds(300))
            #expect(announced.contains("Put back, word for word"))
            #expect(!announced.contains { $0.hasPrefix("Took out") })
        }
    }

    @Test func noKeysAreDrawnOnceTheShortcutIsAnother() async throws {
        try await withRig(undoKeyIsDrawn: false) { rig in
            try await speakUntilTheOffer(rig)
            let notice = try #require(rig.notice)
            #expect(!notice.showsKeys)
            #expect(notice.action == "Put it back")
            #expect(notice.announcement == "Took out \"on Monday, no wait,\".")
        }
    }

    // ADR 0011 D420
    @Test func theLongestStretchIsNamedAndTheOthersAreCounted() {
        let notice = PreviewNotice.tookOut(
            ["the red, no,", "on Monday, no wait,", "or rather"], ownsKeys: true)
        #expect(notice.caption == "on Monday, no wait,")
        #expect(notice.others == 2)
        #expect(
            notice.announcement
                == "Took out \"on Monday, no wait,\" and 2 more. Put it back with Control Option Z."
        )
        #expect(notice.hold == .milliseconds(4500))
        #expect(notice.forVoiceOver(true).hold == .seconds(10))
    }
}
