import AwaazCore
import Foundation
import Testing

@testable import AwaazInsert

@Suite struct FieldWatchEngineReadBackTests {
    @Test func readsThePasteBackOnTheValueChange() throws {
        let watch = WatchHarness(text: "Hi. ")
        watch.paste("Hello there.")
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.engine.watchCount == 1)
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.take == watch.take)
        #expect(result.bundleID == "com.tinyspeck.slackmacgap")
        #expect(result.appName == "Slack")
        #expect(result.pasted == "Hello there.")
        #expect(result.final == "Hello there.")
        #expect(result.isAllUser)
        #expect(!result.isEdited)
        #expect(result.ending == .nextTake)
        #expect(result.pastedAt == Date(timeIntervalSince1970: 100))
        #expect(result.pid == 42)
        #expect(watch.system.holds == 0)
    }

    @Test func waitsHalfASecondForAnAppThatSendsNothing() {
        let watch = WatchHarness(text: "Hi. ", notifies: false)
        watch.paste("Hello there.")
        #expect(watch.engine.pendingCount == 1)
        watch.wait(0.25)
        #expect(watch.engine.pendingCount == 1)
        watch.wait(0.25)
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.engine.watchCount == 1)
    }

    @Test func aChangeBeforeThePasteShowsIsRetriedAtTheDeadline() {
        let watch = WatchHarness(text: "Hi. ")
        let receipt = watch.receipt("Hello there.", at: 4)
        watch.engine.begin(receipt, take: watch.take, at: watch.clock.now)
        // ADR 0005 D173
        watch.engine.handle(.valueChanged(watch.field))
        #expect(watch.engine.pendingCount == 1)
        watch.field.insert("Hello there.", at: 4)
        watch.wait(0.5)
        #expect(watch.engine.watchCount == 1)
    }

    @Test func textThatIsNotWhereItShouldBeIsNeverWatched() {
        let watch = WatchHarness(text: "Hello there. Hi. ")
        let receipt = watch.receipt("Hello there.", at: 17)
        watch.engine.begin(receipt, take: watch.take, at: watch.clock.now)
        watch.wait(0.5)
        #expect(watch.engine.watchCount == 0)
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.system.holds == 0)
    }

    @Test(
        "terminals are never watched",
        arguments: ["com.apple.Terminal", "com.mitchellh.ghostty", "dev.warp.Warp-Stable"])
    func terminals(bundleID: String) {
        let watch = WatchHarness()
        watch.paste("ls -la", bundleID: bundleID)
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.system.holds == 0)
    }

    @Test(
        "terminals and code editors inside Electron apps are never watched",
        arguments: [
            ["xterm-helper-textarea"], ["inputarea", "monaco-mouse-cursor-text"],
            ["native-edit-context"], ["cm-content"], ["CodeMirror", "cm-s-default"],
        ])
    func codeAndTerminalClasses(classes: [String]) {
        let watch = WatchHarness()
        watch.field.update { $0.classNames = classes }
        watch.paste("git status", bundleID: "com.example.ternpad")
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.engine.watchCount == 0)
    }

    @Test func aSecureFieldIsNeverWatched() {
        let watch = WatchHarness()
        watch.field.update { $0.isSecure = true }
        watch.paste("hunter2")
        #expect(watch.engine.pendingCount == 0)
        #expect(watch.engine.watchCount == 0)
    }

    @Test func anotherAppsElementIsNeverWatched() {
        let watch = WatchHarness()
        var receipt = watch.receipt("hello", at: 0)
        receipt.pid = 7
        watch.field.insert("hello", at: 0)
        watch.engine.begin(receipt, take: watch.take, at: watch.clock.now)
        #expect(watch.engine.pendingCount == 0)
    }

    @Test func nothingFocusedIsNothingWatched() {
        let watch = WatchHarness()
        watch.system.focused = nil
        watch.paste("hello")
        #expect(watch.engine.pendingCount == 0)
    }

    @Test func aFieldOverTheCapIsNeverWatched() {
        let watch = WatchHarness(text: String(repeating: "x", count: 20000))
        watch.paste("hello")
        watch.wait(0.5)
        #expect(watch.engine.watchCount == 0)
    }

    @Test func theLocationKeepsContextOnEachSide() throws {
        let field = FakeField(text: String(repeating: "a", count: 30) + "Hello" + "b b b")
        let receipt = Receipt(text: "Hello", anchorCaret: 35)
        let location = try #require(PasteLocation.readBack(receipt, in: field))
        #expect(location.range == 30..<35)
        #expect(location.text == "Hello")
        #expect(location.before == String(repeating: "a", count: 24))
        #expect(location.after == "b b b")
        #expect(location.pid == 42)
    }

    @Test func theCaretNowStandsInForAMissingAnchor() throws {
        let field = FakeField(text: "Hi there", caret: 8)
        let location = try #require(
            PasteLocation.readBack(Receipt(text: "there", anchorCaret: nil), in: field))
        #expect(location.range == 3..<8)
    }
}

@Suite struct FieldWatchEngineEditTests {
    @Test func aChatFieldThatClearsOnEnterKeepsTheFixedText() throws {
        let watch = WatchHarness()
        watch.paste("ask Atlas about the Etme plan")
        let etme = watch.range(of: "Etme")
        watch.userReplaces(etme, with: "A")
        watch.userTypes("etme", at: etme.lowerBound + 1)
        watch.wait(0.5)
        watch.clock.press()
        watch.field.delete(0..<watch.field.text.utf16.count)
        watch.notify()
        let result = try #require(watch.results.first)
        #expect(result.ending == .fieldEmptied)
        #expect(result.pasted == "ask Atlas about the Etme plan")
        #expect(result.final == "ask Atlas about the Aetme plan")
        #expect(result.range == nil)
        #expect(result.isAllUser)
        #expect(result.isEdited)
        #expect(watch.engine.watchCount == 0)
    }

    // ADR 0005 D174
    @Test func aComposerLeftWithALineBreakCountsAsEmptied() throws {
        let watch = WatchHarness()
        watch.paste("this should work with Avas")
        let avas = watch.range(of: "Avas")
        watch.userReplaces(avas, with: "awaaz")
        watch.wait(0.5)
        watch.clock.press()
        watch.field.delete(0..<watch.field.text.utf16.count)
        watch.field.insert("\n", at: 0)
        watch.notify()
        let result = try #require(watch.results.first)
        #expect(result.ending == .fieldEmptied)
        #expect(result.final == "this should work with awaaz")
        #expect(result.isEdited)
    }

    @Test func keysTheWatchNeverSawMakeAnEmptiedFieldsTextStale() {
        let watch = WatchHarness(notifies: false)
        watch.paste("ask about Etme")
        watch.wait(0.5)
        let etme = watch.range(of: "Etme")
        for _ in 0..<3 {
            watch.clock.press()
        }
        watch.field.replace(etme, with: "Aetme")
        watch.clock.press()
        watch.field.delete(0..<watch.field.text.utf16.count)
        watch.wait(0.25)
        #expect(watch.results.isEmpty)
        #expect(watch.engine.watchCount == 0)
    }

    @Test func aSlackMentionConvertedWithoutInputIsOtherSoftware() throws {
        let watch = WatchHarness()
        watch.paste("ask @rita about it")
        watch.wait(2)
        watch.appReplaces(watch.range(of: "@rita"), with: "\u{FFFC}")
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "ask \u{FFFC} about it")
        #expect(!result.isAllUser)
    }

    @Test(arguments: [true, false])
    func autocorrectWithNoRecentInputIsOtherSoftware(notifies: Bool) throws {
        let watch = WatchHarness(notifies: notifies)
        watch.paste("meet at the cafe")
        watch.wait(3)
        // ADR 0005 D175
        watch.appReplaces(watch.range(of: "cafe"), with: "caf\u{E9}")
        watch.wait(0.25)
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "meet at the caf\u{E9}")
        #expect(!result.isAllUser)
    }

    @Test func aKeyHeldFromBeforeThePasteMakesNoLaterChangeThePersons() throws {
        let watch = WatchHarness()
        // ADR 0005 D176
        watch.clock.press()
        watch.clock.advance(by: 0.1)
        watch.paste("Hello :smile:")
        watch.clock.advance(by: 0.3)
        watch.appReplaces(watch.range(of: ":smile:"), with: "\u{FFFC}")
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(!result.isAllUser)
    }

    @Test func aKeyHeldThroughThePasteIsThePersonsWheneverItRepeats() throws {
        let watch = WatchHarness()
        watch.clock.press()
        watch.paste("ask about Etmeee")
        for _ in 0..<2 {
            watch.clock.advance(by: 0.03)
            watch.clock.press()
            let end = watch.field.text.utf16.count
            watch.field.delete((end - 1)..<end)
            watch.notify()
        }
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "ask about Etme")
        #expect(result.isAllUser)
    }

    @Test func anEditStraddlingTheEdgeEndsTheWatchWithoutAResult() {
        let watch = WatchHarness(text: "Hi. ")
        watch.paste("Hello there.")
        watch.userDeletes(1..<9)
        #expect(watch.engine.watchCount == 0)
        watch.takeStartsElsewhere()
        #expect(watch.results.isEmpty)
        #expect(watch.system.holds == 0)
    }

    @Test func typingAfterAndBeforeThePasteIsOutsideIt() throws {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.userTypes(" and more", at: 11)
        watch.userTypes("Oh, ", at: 0)
        #expect(watch.field.text == "Oh, hello there and more")
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "hello there")
        #expect(!result.isEdited)
        #expect(result.isAllUser)
    }

    @Test func theLastWordDeletedAndTypedAgainIsInside() throws {
        let watch = WatchHarness()
        watch.paste("talk to Etme")
        for offset in (8..<12).reversed() {
            watch.userDeletes(offset..<(offset + 1))
        }
        watch.userTypes("Aetme", at: 8)
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "talk to Aetme")
        #expect(result.isAllUser)
    }

    @Test func theCaretPlacesATypedLetterTheTextCannot() throws {
        let after = WatchHarness(text: "x ")
        after.paste("free")
        after.userTypes("e", at: 6)
        after.takeStartsElsewhere()
        #expect(after.results.first?.final == "free")
        #expect(after.results.first?.isEdited == false)
        let inside = WatchHarness(text: "x ")
        inside.paste("free")
        inside.userTypes("e", at: 5)
        inside.takeStartsElsewhere()
        #expect(inside.results.first?.final == "freee")
    }

    @Test func anEditFarBeforeTheRegionShiftsIt() throws {
        let watch = WatchHarness(text: String(repeating: "x", count: 200) + " ")
        watch.paste("hello world")
        watch.userTypes("abc", at: 0)
        watch.userReplaces(watch.range(of: "world"), with: "World")
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "hello World")
        #expect(result.range == watch.range(of: "hello World"))
        #expect(watch.field.countReads > 0)
    }

    @Test func anUndoInTheTargetAppEndsTheWatch() {
        let watch = WatchHarness(text: "Note: ")
        watch.paste("Etme")
        watch.userDeletes(watch.range(of: "Etme"))
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func anUndoThatPutsBackAReplacedSelectionEndsTheWatch() {
        let watch = WatchHarness(text: "Note: old")
        let receipt = watch.receipt("Etme", at: 6)
        watch.field.replace(6..<9, with: "Etme")
        watch.engine.begin(receipt, take: watch.take, at: watch.clock.now)
        watch.notify()
        #expect(watch.engine.watchCount == 1)
        watch.userReplaces(6..<10, with: "old")
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func anUndoThatEmptiesTheFieldReportsTheTextUnchanged() throws {
        let watch = WatchHarness()
        watch.paste("Etme")
        watch.userDeletes(0..<4)
        let result = try #require(watch.results.first)
        #expect(result.ending == .fieldEmptied)
        #expect(result.final == result.pasted)
    }
}

@Suite struct FieldWatchEngineOwnWriteTests {
    @Test func theNextTakePastedRightAfterTheRegionLeavesBothWatched() throws {
        let watch = WatchHarness()
        watch.paste("First part.")
        let second = UUID()
        watch.paste(" Second part.", take: second)
        #expect(watch.results.isEmpty)
        #expect(watch.engine.watchCount == 2)
        watch.takeStartsElsewhere()
        #expect(watch.results.map(\.take) == [watch.take, second])
        #expect(watch.results.map(\.final) == ["First part.", " Second part."])
        #expect(watch.results.allSatisfy { $0.ending == .nextTake && !$0.isEdited })
        #expect(watch.results.first?.message == watch.results.last?.message)
        #expect(watch.system.holds == 0)
    }

    @Test func theNextTakesHotkeyInTheSameElementLeavesTheWatchGoing() throws {
        let watch = WatchHarness()
        watch.paste("First part.")
        watch.userReplaces(watch.range(of: "First"), with: "Fist")
        watch.engine.takeWillStart()
        #expect(watch.results.isEmpty)
        #expect(watch.engine.watchCount == 1)
        watch.paste(" Second part.", take: UUID())
        #expect(watch.engine.watchCount == 2)
        watch.send()
        #expect(watch.results.map(\.final) == ["Fist part.", " Second part."])
        #expect(watch.results.map(\.isEdited) == [true, false])
    }

    // ADR 0009 D103
    @Test(arguments: [true, false])
    func threeTakesInOneFieldReportTogetherWhenSent(notifies: Bool) throws {
        let watch = WatchHarness(notifies: notifies)
        let takes = [watch.take, UUID(), UUID()]
        watch.paste("ask Atlas about the Etme plan.", take: takes[0])
        watch.wait(5)
        watch.engine.takeWillStart()
        watch.paste(" Then book the room.", take: takes[1])
        watch.wait(5)
        watch.engine.takeWillStart()
        watch.paste(" And send the notes.", take: takes[2])
        watch.wait(2)
        #expect(watch.engine.watchCount == 3)
        let etme = watch.range(of: "Etme")
        watch.userReplaces(etme, with: "A")
        watch.userTypes("etme", at: etme.lowerBound + 1)
        watch.wait(3)
        #expect(watch.results.isEmpty)
        watch.send()
        watch.wait(0.25)
        #expect(watch.results.map(\.take) == takes)
        #expect(
            watch.results.map(\.final) == [
                "ask Atlas about the Aetme plan.", " Then book the room.", " And send the notes.",
            ])
        #expect(watch.results.map(\.isEdited) == [true, false, false])
        #expect(watch.results.allSatisfy { $0.ending == .fieldEmptied && $0.isAllUser })
        #expect(Set(watch.results.map(\.message)).count == 1)
        #expect(watch.engine.watchCount == 0)
        #expect(watch.system.holds == 0)
    }

    @Test func aPasteInsideAnEarlierRegionEndsThatWatchWithoutAResult() throws {
        let watch = WatchHarness()
        watch.paste("First part.")
        watch.wait(3)
        watch.engine.takeWillStart()
        let second = UUID()
        watch.paste("middle ", at: 6, take: second)
        #expect(watch.field.text == "First middle part.")
        #expect(watch.engine.watchCount == 1)
        watch.send()
        #expect(watch.results.map(\.take) == [second])
        #expect(watch.results.first?.final == "middle ")
    }

    @Test func aPasteAgainstARegionWhoseLastWordWasRetypedIsOutsideIt() throws {
        let watch = WatchHarness()
        watch.paste("talk to Etme")
        for offset in (8..<12).reversed() {
            watch.userDeletes(offset..<(offset + 1))
        }
        watch.userTypes("Aetme", at: 8)
        watch.wait(3)
        watch.engine.takeWillStart()
        watch.paste(" today", take: UUID())
        watch.send()
        #expect(watch.results.map(\.final) == ["talk to Aetme", " today"])
    }

    @Test func theSameWordsPastedAgainAreReadBackWhereTheyLanded() throws {
        let watch = WatchHarness()
        watch.paste("Sounds good.")
        watch.engine.takeWillStart()
        watch.paste(" Sounds good.", take: UUID())
        #expect(watch.engine.watchCount == 2)
        watch.wait(2)
        watch.userReplaces(watch.range(of: "good"), with: "great")
        watch.send()
        #expect(watch.results.map(\.final) == ["Sounds great.", " Sounds good."])
    }

    @Test func anOwnWriteBesideTheRegionMovesIt() throws {
        let watch = WatchHarness()
        watch.paste("First part.")
        watch.clock.advance(by: 2)
        watch.engine.ownWrite(pid: 42, at: watch.clock.now)
        watch.field.insert("Intro. ", at: 0)
        watch.notify()
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "First part.")
        #expect(!result.isEdited)
    }

    @Test func anOwnWriteInsideTheRegionEndsItWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("First part.")
        watch.clock.advance(by: 2)
        watch.engine.ownWrite(pid: 42, at: watch.clock.now)
        watch.field.replace(watch.range(of: "part"), with: "bit")
        watch.notify()
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func undoLastTakeRemovingTheRegionEndsItWithoutAResult() {
        let watch = WatchHarness(text: "Hi. ")
        watch.paste("First part.")
        watch.clock.advance(by: 2)
        watch.engine.ownWrite(pid: 42, at: watch.clock.now)
        watch.field.delete(watch.range(of: "First part."))
        watch.notify()
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func anOwnWriteForAnotherAppLeavesTheWatchAlone() throws {
        let watch = WatchHarness()
        watch.paste("First part.")
        watch.clock.advance(by: 2)
        watch.engine.ownWrite(pid: 99, at: watch.clock.now)
        watch.userReplaces(watch.range(of: "part"), with: "bit")
        watch.takeStartsElsewhere()
        #expect(watch.results.first?.final == "First bit.")
    }

    // ADR 0013 D441
    @Test(arguments: [true, false])
    func aWriteBetweenTheLengthAndTheWindowReadsKeepsTheWatch(ownWrite: Bool) throws {
        let watch = WatchHarness(text: "Hi. ", notifies: false)
        watch.paste("Hello there.")
        watch.wait(FieldWatchEngine.readBackWait)
        try #require(watch.engine.watchCount == 1)
        if ownWrite {
            watch.engine.ownWrite(pid: watch.field.pid, at: watch.clock.now)
        }
        watch.field.replaceAfterNextCount(0..<0, with: "Oh. ")
        watch.wait(0.25)
        #expect(watch.engine.watchCount == 1)
        watch.wait(0.25)
        watch.field.delete(0..<watch.field.text.utf16.count)
        watch.wait(0.25)
        let result = try #require(watch.results.first)
        #expect(result.final == "Hello there.")
        #expect(result.ending == .fieldEmptied)
    }
}

@Suite struct FieldWatchEngineDoneTests {
    @Test func switchingAppsSuspendsAndComingBackResumes() throws {
        let watch = WatchHarness()
        watch.paste("see you at Etme")
        watch.engine.handle(.appDeactivated(42))
        watch.system.frontmost = 99
        watch.wait(20)
        #expect(watch.engine.watchCount == 1)
        watch.system.frontmost = 42
        watch.engine.handle(.appActivated(42))
        watch.userReplaces(watch.range(of: "Etme"), with: "Aetme")
        watch.wait(15.25)
        let result = try #require(watch.results.first)
        #expect(result.ending == .timedOut)
        #expect(result.final == "see you at Aetme")
        #expect(result.isAllUser)
    }

    @Test func comingBackToAnotherElementStaysSuspended() {
        let watch = WatchHarness()
        watch.paste("see you at Etme")
        watch.system.frontmost = 99
        watch.wait(0.25)
        watch.field.update { $0.isFocused = false }
        watch.system.frontmost = 42
        watch.engine.handle(.appActivated(42))
        watch.wait(30)
        #expect(watch.engine.watchCount == 1)
        #expect(watch.results.isEmpty)
    }

    @Test func aChangeMadeWhileAwayIsOtherSoftware() throws {
        let watch = WatchHarness()
        watch.paste("see you at Etme")
        watch.system.frontmost = 99
        watch.wait(0.25)
        watch.field.replace(watch.range(of: "Etme"), with: "Aetme")
        watch.wait(5)
        watch.system.frontmost = 42
        watch.clock.click()
        watch.engine.handle(.appActivated(42))
        watch.takeStartsElsewhere()
        let result = try #require(watch.results.first)
        #expect(result.final == "see you at Aetme")
        #expect(!result.isAllUser)
    }

    @Test func aSuspendedWatchEndsAtTheLimitWithItsLastText() throws {
        let watch = WatchHarness()
        watch.paste("see you at Etme")
        watch.system.frontmost = 99
        watch.wait(299.75)
        #expect(watch.engine.watchCount == 1)
        watch.wait(0.5)
        #expect(watch.results.first?.ending == .timedOut)
    }

    @Test func idleTimeOutAfterFifteenSeconds() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.wait(14.75)
        #expect(watch.results.isEmpty)
        watch.wait(0.5)
        #expect(watch.results.first?.ending == .timedOut)
        #expect(watch.results.first?.endedAfter ?? 0 >= 15)
    }

    @Test func editsKeepTheWatchGoingUpToFiveMinutes() throws {
        let watch = WatchHarness()
        watch.paste("hello there")
        for _ in 0..<29 {
            watch.wait(10)
            watch.userTypes(".", at: watch.field.text.utf16.count)
        }
        #expect(watch.results.isEmpty)
        watch.wait(10)
        let result = try #require(watch.results.first)
        #expect(result.ending == .timedOut)
        #expect(result.endedAfter >= 300)
        #expect(result.endedAfter < 301)
    }

    @Test func theLimitEndsAnElementsWatchesTogether() throws {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.wait(10)
        watch.engine.takeWillStart()
        let second = UUID()
        watch.paste(" and more", take: second)
        for _ in 0..<28 {
            watch.wait(10)
            watch.userTypes(".", at: watch.field.text.utf16.count)
        }
        #expect(watch.results.isEmpty)
        watch.wait(10)
        #expect(watch.results.map(\.take) == [watch.take, second])
        #expect(watch.results.allSatisfy { $0.ending == .timedOut })
        let last = try #require(watch.results.last)
        #expect(last.endedAfter < 291)
        #expect(watch.engine.watchCount == 0)
    }

    @Test func anElementsWatchesTimeOutTogether() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.wait(10)
        watch.engine.takeWillStart()
        watch.paste(" and more", take: UUID())
        watch.wait(14.75)
        #expect(watch.results.isEmpty)
        watch.wait(0.5)
        #expect(watch.results.count == 2)
        #expect(watch.results.allSatisfy { $0.ending == .timedOut })
    }

    @Test func aRegionStillChangingAtTheLimitEndsWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("hello there")
        for _ in 0..<300 {
            watch.wait(1)
            watch.userReplaces(0..<1, with: "H")
            watch.userReplaces(0..<1, with: "h")
        }
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func textBeingComposedIsNeverJudged() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.field.update { $0.isComposing = true }
        watch.wait(20)
        #expect(watch.engine.watchCount == 1)
        watch.field.update { $0.isComposing = false }
        watch.wait(0.25)
        #expect(watch.results.first?.ending == .timedOut)
        let composing = WatchHarness()
        composing.paste("hello there")
        composing.field.update { $0.isComposing = true }
        composing.takeStartsElsewhere()
        #expect(composing.results.isEmpty)
    }

    @Test func aTimeOutWaitsForTwoQuietSeconds() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.field.update { $0.isFocused = false }
        watch.wait(14)
        // ADR 0005 D177
        watch.userReplaces(0..<1, with: "H")
        watch.wait(1.5)
        #expect(watch.results.isEmpty)
        watch.wait(1)
        #expect(watch.results.first?.final == "Hello there")
    }

    @Test func aDestroyedElementEndsWithItsLastText() throws {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.userReplaces(0..<1, with: "H")
        watch.engine.handle(.destroyed(watch.field))
        let result = try #require(watch.results.first)
        #expect(result.ending == .elementDestroyed)
        #expect(result.final == "Hello there")
    }

    @Test func anInvalidElementEndsWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.field.update { $0.isInvalid = true }
        watch.wait(0.25)
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func readsThatKeepFailingEndWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.field.update { $0.isFailing = true }
        watch.wait(1.75)
        #expect(watch.engine.watchCount == 1)
        watch.wait(0.25)
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func quitSleepAndLockEndWithoutAResult() {
        let quit = WatchHarness()
        quit.paste("hello there")
        quit.engine.appTerminated(42)
        #expect(quit.engine.watchCount == 0)
        let asleep = WatchHarness()
        asleep.paste("hello there")
        asleep.engine.endAll(.systemAsleep)
        #expect(asleep.engine.watchCount == 0)
        #expect(quit.results.isEmpty && asleep.results.isEmpty)
        #expect(quit.system.holds == 0 && asleep.system.holds == 0)
    }

    @Test func aFieldTurnedSecureEndsWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.field.update { $0.isSecure = true }
        watch.wait(0.25)
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func aFieldGrownOverTheCapEndsWithoutAResult() {
        let watch = WatchHarness()
        watch.paste("hello there")
        watch.appReplaces(11..<11, with: String(repeating: "x", count: 20000))
        #expect(watch.engine.watchCount == 0)
        #expect(watch.results.isEmpty)
    }

    @Test func aPollWithAnUnmovedLengthSkipsTheWindowWhenTheAppNotifies() {
        let watch = WatchHarness()
        watch.paste("hello there")
        let before = watch.field.rangedReads
        watch.wait(2)
        #expect(watch.field.rangedReads == before)
    }
}
