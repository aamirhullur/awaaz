import AppKit
import AwaazCore
import AwaazMeetings
import AwaazTestSupport
import Testing

@testable import Awaaz

// ADR 0011 D387
@MainActor
@Suite struct AskCardTests {
    typealias Rig = CallWatcherTests.Rig
    static let zoom = CallWatcherTests.zoom

    final class Asked {
        let cards: AskCards
        var answers: [AskCards.Answer] = []
        var announced: [String] = []
        var settled = 0

        init(_ watcher: CallWatcher, card: DropCard) {
            cards = AskCards(watcher: watcher, card: card)
            cards.icon = { _ in nil }
            cards.answers = { [unowned self] call, answer in
                #expect(call == AskCardTests.zoom)
                answers.append(answer)
            }
            cards.announce = { [unowned self] in announced.append($0) }
            cards.settleItem = { [unowned self] in settled += 1 }
        }
    }

    @Test func anAskSettlesTheItemThenHangsTheCardAndAnnouncesIt() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        #expect(asked.settled == 1 && card.windows.count == 1 && card.highlights == [true])
        #expect(asked.announced == ["Keep this Zoom call as text? Awaaz asks from the menu bar."])
        #expect(asked.answers.isEmpty)
    }

    @Test func theAskGoesAsNotNowAfterFifteenSeconds() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown && card.clock.sleeping == 1 })
        await card.clock.advance(by: Brand.Meeting.askHold - .seconds(1))
        #expect(card.card.isShown && asked.answers.isEmpty)
        await card.clock.advance(by: .seconds(1))
        #expect(await eventually { !card.card.isShown })
        #expect(asked.answers == [.notNow])
        #expect(card.windows.first?.lifts == 1)
    }

    @Test(arguments: [AskCards.Answer.keep(always: false), .keep(always: true), .notNow, .never])
    func eachAnswerIsGivenOnceAndLiftsTheCard(_ answer: AskCards.Answer) async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        asked.cards.answered(Self.zoom, answer)
        asked.cards.answered(Self.zoom, .notNow)
        #expect(asked.answers == [answer])
        #expect(!card.card.isShown && card.windows.first?.lifts == 1)
        await card.clock.advance(by: Brand.Meeting.askHold)
        #expect(asked.answers == [answer], "the hold never answers again")
    }

    @Test func anAskTakenBackLiftsTheCardAndAnswersNothing() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        rig.watcher.meeting(isRunning: true)
        #expect(await eventually { !card.card.isShown })
        #expect(asked.answers.isEmpty)
    }

    @Test func openingTheMenuLiftsTheAskAsNotNow() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        asked.cards.menuOpens()
        #expect(!card.card.isShown)
        #expect(asked.answers == [.notNow])
    }

    @Test func anAskWithNowhereToHangIsNotNow() async {
        let rig = Rig()
        let card = CardRig()
        card.placed = false
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { asked.answers == [.notNow] })
        #expect(asked.announced.isEmpty)
    }

    @Test func aSavedCardInTheWayGivesTheAskNotNow() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        card.show()
        #expect(asked.answers == [.notNow])
        #expect(card.card.isShown, "the new card stays")
    }

    @Test func anAskWaitsForASavedCardShowingToGo() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        card.show()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        for _ in 0..<20 { await Task.yield() }
        #expect(card.windows.count == 1 && asked.announced.isEmpty, "the Saved card stays")
        card.card.dismiss()
        #expect(await eventually { card.windows.count == 2 && card.card.isShown })
        #expect(asked.announced.count == 1 && asked.answers.isEmpty)
    }

    @Test func openingTheMenuWhileAnAskWaitsIsNotNow() async {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        card.show()
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        for _ in 0..<20 { await Task.yield() }
        asked.cards.menuOpens()
        #expect(asked.answers == [.notNow])
        card.card.dismiss()
        for _ in 0..<20 { await Task.yield() }
        #expect(card.windows.count == 1 && asked.announced.isEmpty)
    }

    @Test func theNextAskWaitsForTheMenuItsAnswerOpenedToClose() async throws {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        asked.cards.answers = { call, _ in rig.watcher.answered(call) }
        rig.microphone.post(["us.zoom.xos"])
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { card.card.isShown })
        rig.microphone.post(["us.zoom.xos", CallWatcherTests.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        try #require(rig.watcher.asking == Self.zoom)
        asked.cards.menuOpens()
        #expect(await eventually { rig.watcher.asking == CallWatcherTests.parleyCall })
        for _ in 0..<20 { await Task.yield() }
        #expect(!card.card.isShown, "no ask beside the open menu")
        #expect(asked.announced.count == 1)
        asked.cards.menuCloses()
        #expect(await eventually { card.card.isShown })
        #expect(asked.announced.count == 2)
    }

    // ADR 0011 D387
    @Test func aRecordChosenAsTheMenuClosesShowsNoAskWaiting() async throws {
        let rig = Rig()
        let card = CardRig()
        defer { card.clock.stop() }
        var meetingStarts = false
        rig.watcher.meetingRuns = { meetingStarts }
        let asked = Asked(rig.watcher, card: card.card)
        asked.cards.answers = { call, _ in rig.watcher.answered(call) }
        rig.microphone.post(["us.zoom.xos"])
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { card.card.isShown })
        rig.microphone.post(["us.zoom.xos", CallWatcherTests.parley])
        try #require(await eventually { rig.watcher.calls.count == 2 })
        try #require(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        try #require(rig.watcher.asking == Self.zoom)
        asked.cards.menuOpens()
        try #require(await eventually { rig.watcher.asking == CallWatcherTests.parleyCall })
        for _ in 0..<20 { await Task.yield() }
        try #require(asked.announced.count == 1)
        asked.cards.menuCloses()
        meetingStarts = true
        for _ in 0..<20 { await Task.yield() }
        #expect(!card.card.isShown, "no ask shows as the meeting chosen from the menu starts")
        #expect(asked.announced.count == 1, "and none is announced")
        rig.watcher.meeting(isRunning: true)
        #expect(await eventually { rig.watcher.asking == nil })
        for _ in 0..<20 { await Task.yield() }
        #expect(!card.card.isShown && asked.announced.count == 1)
    }

    static func review(at location: String?) -> CalendarEvent {
        let now = Date.now
        return CalendarEvent(
            title: "Design review", start: now.addingTimeInterval(-300),
            end: now.addingTimeInterval(1500), origin: .own, location: location,
            attendees: [
                CalendarEvent.Attendee(
                    name: "Rowan Fairley", email: "rowan@example.com", isYou: true),
                CalendarEvent.Attendee(name: "Wren Halloway", email: "wren@example.com"),
            ])
    }

    static func announced(with event: CalendarEvent) async throws -> [String] {
        let calendar = FakeCalendar(access: .granted, events: { _ in [event] })
        let rig = Rig(calendar: calendar)
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        try #require(await eventually { calendar.answered == 1 })
        for _ in 0..<20 { await Task.yield() }
        try #require(await rig.holdsTheMicrophone())
        try #require(await eventually { card.card.isShown })
        #expect(card.windows.count == 1)
        return asked.announced
    }

    // ADR 0017 D54
    @Test func anEventOfTheirsWithTheCallsLinkNamesTheAsk() async throws {
        let zoom = Self.review(at: "https://example.zoom.us/j/81234567890")
        #expect(
            try await Self.announced(with: zoom) == [
                "Keep Design review as text? Awaaz asks from the menu bar."
            ])
    }

    // ADR 0017 D54
    @Test(arguments: [nil, "Room 4", "https://meet.google.com/abc-defg-hij"])
    func anEventWithNoLinkToTheCallDoesNotNameTheAsk(_ location: String?) async throws {
        #expect(
            try await Self.announced(with: Self.review(at: location)) == [
                "Keep this Zoom call as text? Awaaz asks from the menu bar."
            ])
    }

    // ADR 0017 D35
    @Test func anAskAboutABrowserCallWithNoServiceOffersNoAlwaysAndSaysWhatNeverCovers() {
        let plain = CallWatcherTests.emberCall
        let ask = AskCards.ask(for: plain, takesAlways: false)
        #expect(!ask.takesAlways)
        #expect(
            ask.neverHelp
                == "Awaaz will not ask about Ember calls again. A call Awaaz can name in Ember, "
                + "such as Google Meet, still asks.")
        #expect(AskCards.ask(for: Self.zoom).takesAlways)
        #expect(
            AskCards.ask(for: Self.zoom).neverHelp == "Awaaz will not ask about Zoom calls again")
    }

    @Test func theAskNamesTheServiceAndItsRule() {
        let meet = CallWatch.Call(bundleID: "com.example.ember", appName: "Ember", service: .meet)
        let huddle = CallWatch.Call(
            bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", service: .slackHuddle)
        #expect(AskCards.ask(for: Self.zoom).call == "Zoom call")
        #expect(AskCards.ask(for: meet).call == "Google Meet call")
        #expect(AskCards.ask(for: meet).ruleName == "Google Meet")
        #expect(AskCards.ask(for: huddle).call == "Slack huddle")
        #expect(AskCards.ask(for: huddle).ruleName == "Slack")
        #expect(AskCards.ask(for: Self.zoom).title == "Keep this Zoom call as text?")
        #expect(
            AskCards.ask(for: huddle, event: "Design review").title == "Keep Design review as text?"
        )
    }

    // ADR 0017 D40
    @Test func keepStartsTheMeetingAndWritesNoRule() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep(always: false))
        #expect(await eventually { app.state.meetings.recording?.appBundleID == "us.zoom.xos" })
        #expect(app.state.settings.callRules.isEmpty)
        #expect(app.state.callWatcher.asking == nil)
        await app.state.stopRecording()
    }

    // ADR 0017 D40
    @Test func alwaysWritesTheRuleForTheAppAndStarts() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep(always: true))
        #expect(await eventually { app.state.meetings.recording?.appBundleID == "us.zoom.xos" })
        #expect(app.state.settings.callRules == ["us.zoom.xos": .always])
        #expect(Settings.load(from: app.defaults).callRules == ["us.zoom.xos": .always])
        await app.state.stopRecording()
    }

    // ADR 0017 D40
    @Test func notNowWritesNothingAndStartsNothing() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .notNow)
        #expect(app.state.meetings.recording == nil)
        #expect(app.state.settings.callRules.isEmpty)
        #expect(app.state.callWatcher.asking == nil)
    }

    // ADR 0017 D40
    @Test func neverAskWritesNeverForTheAppAndStartsNothing() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .never)
        #expect(app.state.settings.callRules == ["us.zoom.xos": .never])
        #expect(Settings.load(from: app.defaults).callRules == ["us.zoom.xos": .never])
        #expect(app.state.meetings.recording == nil)
        #expect(app.state.callWatcher.asking == nil)
    }

    // ADR 0017 D40
    @Test func keepBeforeTheStoreOpensWaitsForItThenStarts() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep(always: false))
        #expect(app.state.callWatcher.asking == nil)
        for _ in 0..<20 { await Task.yield() }
        #expect(app.state.meetings.recording == nil)
        await app.state.meetings.open(app.store)
        app.state.callWatcher.startsAllowed()
        #expect(await eventually { app.state.meetings.recording?.appBundleID == "us.zoom.xos" })
        await app.state.stopRecording()
    }

    // ADR 0017 D40
    @Test func keepTakesTheAskBackBeforeTheMeetingStarts() async throws {
        let app = try CallWatcherTests.App()
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep(always: false))
        #expect(await eventually { app.call.isWaiting })
        #expect(app.state.callWatcher.asking == nil)
        app.call.open()
        #expect(await eventually { app.state.meetings.recording != nil })
        await app.state.stopRecording()
    }

    // ADR 0017 D40
    @Test func alwaysForABrowserCallWritesTheServiceNotTheBrowser() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        let meet = CallWatch.Call(
            bundleID: "com.example.ember", appName: "Ember", service: .meet)
        app.state.answer(meet, .keep(always: true))
        #expect(app.state.settings.callRules == ["meet": .always])
        #expect(await eventually { app.state.meetings.recording != nil })
        await app.state.stopRecording()
    }
}
