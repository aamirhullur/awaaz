import AppKit
import AwaazCore
import AwaazTestSupport
import Testing

@testable import Awaaz
@testable import AwaazMeetings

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

    @Test(arguments: [AskCards.Answer.keep, .notNow])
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

    // ADR 0013 D457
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
            ], calendarID: "work")
    }

    static func announced(
        with event: CalendarEvent, off: Set<String> = [], thenOff later: Set<String> = []
    ) async throws -> [String] {
        let calendar = FakeCalendar(access: .granted, events: { _ in [event] })
        let rig = Rig(calendar: calendar)
        rig.watcher.calendarsOff = { off }
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        try #require(await eventually { calendar.answered == 1 })
        for _ in 0..<20 { await Task.yield() }
        rig.watcher.calendarsOff = { off.union(later) }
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

    // ADR 0017 D60
    @Test func anEventOnACalendarThatIsOffDoesNotNameTheAsk() async throws {
        let zoom = Self.review(at: "https://example.zoom.us/j/81234567890")
        #expect(
            try await Self.announced(with: zoom, off: ["work"]) == [
                "Keep this Zoom call as text? Awaaz asks from the menu bar."
            ])
        #expect(
            try await Self.announced(with: zoom, thenOff: ["work"]) == [
                "Keep this Zoom call as text? Awaaz asks from the menu bar."
            ], "turned off after the read, before the ask")
        #expect(
            try await Self.announced(with: zoom, off: ["home"]) == [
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

    // ADR 0017 D56
    @Test func anAskSaysWhatIsKeptAndWhetherTheNextCallKeepsOnItsOwn() {
        let plain = AskCards.ask(for: CallWatcherTests.emberCall, takesAlways: false)
        #expect(!plain.takesAlways)
        #expect(plain.detail == "Text only, no audio.")
        #expect(plain.keepHint == "Keeps this call as text")
        let zoom = AskCards.ask(for: Self.zoom)
        #expect(zoom.detail == "Text only, no audio. Later Zoom calls are kept too.")
        #expect(zoom.keepHint == "Keeps this call as text, and every later Zoom call on its own")
        #expect(
            AskCards.ask(for: Self.zoom, event: "Design review").detail
                == "Text only, no audio. Later Zoom calls are kept too.")
    }

    // ADR 0017 D56
    @Test func aBrowserCallShowsItsServicesAppIconNeverTheBrowsers() {
        let huddle = CallWatch.Call(
            bundleID: "com.example.ember", appName: "Ember", service: .slackHuddle)
        let teams = CallWatch.Call(bundleID: "com.example.ember", appName: "Ember", service: .teams)
        let meet = CallWatch.Call(bundleID: "com.example.ember", appName: "Ember", service: .meet)
        #expect(AskCards.iconApps(for: huddle) == ["com.tinyspeck.slackmacgap"])
        #expect(AskCards.iconApps(for: teams) == ["com.microsoft.teams", "com.microsoft.teams2"])
        #expect(AskCards.iconApps(for: meet).isEmpty, "Meet has no app, so the card draws its own")
        #expect(AskCards.iconApps(for: Self.zoom) == ["us.zoom.xos"])
        #expect(AskCards.iconApps(for: CallWatcherTests.emberCall) == ["com.example.ember"])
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

    // ADR 0017 D56
    @Test func keepStartsTheMeetingAndKeepsLaterCallsOfTheApp() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep)
        #expect(await eventually { app.state.meetings.recording?.appBundleID == "us.zoom.xos" })
        #expect(app.state.settings.callRules == ["us.zoom.xos": .always])
        #expect(Settings.load(from: app.defaults).callRules == ["us.zoom.xos": .always])
        #expect(app.state.callWatcher.asking == nil)
        await app.state.stopRecording()
    }

    // ADR 0017 D56
    @Test func keepingABrowserCallWithNoServiceKeepsOnlyThatCall() async throws {
        let app = try CallWatcherTests.App(callStarts: true, browsers: [CallWatcherTests.parley])
        await app.state.meetings.open(app.store)
        app.microphone.post([CallWatcherTests.parley])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == CallWatcherTests.parleyCall })
        #expect(!app.state.callWatcher.takesAlways(CallWatcherTests.parleyCall))
        app.state.answer(CallWatcherTests.parleyCall, .keep)
        #expect(await eventually { app.state.meetings.recording != nil })
        #expect(app.state.settings.callRules.isEmpty, "Always there would cover the whole browser")
        await app.state.stopRecording()
    }

    // ADR 0017 D56
    @Test func notNowStartsNothingAndListsTheAppAsAsk() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .notNow)
        #expect(app.state.meetings.recording == nil)
        #expect(app.state.settings.callRules == ["us.zoom.xos": .ask])
        #expect(Settings.load(from: app.defaults).callRules == ["us.zoom.xos": .ask])
        #expect(app.state.callWatcher.asking == nil)
    }

    // ADR 0017 D56
    @Test func stopOnTheNoticeEndsTheRecordingAndAsksBeforeTheNextCall() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        app.state.settings.callRules = ["us.zoom.xos": .always]
        await app.state.meetings.open(app.store)
        app.state.callWatcher.startsAllowed()
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.meetings.recording?.appBundleID == "us.zoom.xos" })
        await app.state.stopKeeping(Self.zoom)
        #expect(app.state.meetings.recording == nil)
        #expect(app.state.settings.callRules == ["us.zoom.xos": .ask])
        #expect(Settings.load(from: app.defaults).callRules == ["us.zoom.xos": .ask])
    }

    // ADR 0017 D40
    @Test func keepBeforeTheStoreOpensWaitsForItThenStarts() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        app.microphone.post(["us.zoom.xos"])
        #expect(await app.holdsTheMicrophone())
        #expect(await eventually { app.state.callWatcher.asking == Self.zoom })
        app.state.answer(Self.zoom, .keep)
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
        app.state.answer(Self.zoom, .keep)
        #expect(await eventually { app.call.isWaiting })
        #expect(app.state.callWatcher.asking == nil)
        app.call.open()
        #expect(await eventually { app.state.meetings.recording != nil })
        await app.state.stopRecording()
    }

    // ADR 0017 D56
    @Test func keepForABrowserCallWritesTheServiceNotTheBrowser() async throws {
        let app = try CallWatcherTests.App(callStarts: true)
        await app.state.meetings.open(app.store)
        let meet = CallWatch.Call(
            bundleID: "com.example.ember", appName: "Ember", service: .meet)
        app.state.answer(meet, .keep)
        #expect(app.state.settings.callRules == ["meet": .always])
        #expect(await eventually { app.state.meetings.recording != nil })
        await app.state.stopRecording()
    }

    // ADR 0017 D56
    @Test func aCallItsRuleStartsDropsTheKeepingNoticeForSixSeconds() async {
        let rig = Rig(rules: ["us.zoom.xos": .always])
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown && card.clock.sleeping == 1 })
        #expect(rig.started == [Self.zoom])
        #expect(asked.settled == 1 && asked.answers.isEmpty)
        #expect(asked.announced == ["Keeping Zoom call as text. Text only, no audio."])
        await card.clock.advance(by: Brand.Meeting.noticeHold - .seconds(1))
        #expect(card.card.isShown)
        await card.clock.advance(by: .seconds(1))
        #expect(await eventually { !card.card.isShown })
        #expect(asked.answers.isEmpty, "the notice answers nothing")
    }

    // ADR 0017 D56
    @Test func theKeepingNoticeGoesWhenTheMenuOrPanelOpensOrTheRecordingEnds() async {
        let rig = Rig(rules: ["us.zoom.xos": .always])
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        asked.cards.menuOpens()
        #expect(!card.card.isShown)
        asked.cards.endNotice()
        #expect(card.windows.first?.lifts == 1, "a notice already gone is not lifted twice")
    }

    // ADR 0017 D56
    @Test func aSecondCallWhileTheNoticeShowsLeavesItAndAsksNothing() async {
        let rig = Rig(rules: ["us.zoom.xos": .always])
        rig.watcher.meetingRuns = { !rig.started.isEmpty }
        let card = CardRig()
        defer { card.clock.stop() }
        let asked = Asked(rig.watcher, card: card.card)
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { card.card.isShown })
        rig.microphone.post(["us.zoom.xos", CallWatcherTests.parley])
        #expect(await eventually { rig.watcher.calls.count == 2 })
        #expect(await rig.holdsTheMicrophone())
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.watcher.asking == nil && rig.started == [Self.zoom])
        #expect(card.card.isShown && card.windows.count == 1, "the notice stays as it was")
        #expect(asked.announced.count == 1 && asked.answers.isEmpty)
    }

    // ADR 0017 D56
    @Test func aCallKeptByItsRuleIsToldWithTheEventThatNamesIt() async throws {
        let event = Self.review(at: "https://example.zoom.us/j/81234567890")
        let calendar = FakeCalendar(access: .granted, events: { _ in [event] })
        let rig = Rig(rules: ["us.zoom.xos": .always], calendar: calendar)
        var kept: [CallWatcher.Kept] = []
        rig.watcher.kept = { kept.append($0) }
        rig.microphone.post(["us.zoom.xos"])
        try #require(await eventually { calendar.answered == 1 })
        for _ in 0..<20 { await Task.yield() }
        #expect(await rig.holdsTheMicrophone())
        #expect(
            await eventually { kept == [CallWatcher.Kept(call: Self.zoom, event: "Design review")] }
        )
        #expect(
            KeepingNotice.title(call: "Zoom call", event: "Design review")
                == "Keeping Design review as text")
    }

    // ADR 0017 D56
    @Test func aCallThePersonKeptIsNotToldAsKeptByItsRule() async throws {
        let rig = Rig()
        var kept: [CallWatcher.Kept] = []
        rig.watcher.kept = { kept.append($0) }
        rig.microphone.post(["us.zoom.xos"])
        #expect(await rig.holdsTheMicrophone())
        #expect(await eventually { rig.watcher.asking == Self.zoom })
        rig.watcher.keep(Self.zoom)
        #expect(await eventually { rig.started == [Self.zoom] })
        for _ in 0..<20 { await Task.yield() }
        #expect(kept.isEmpty)
    }
}
