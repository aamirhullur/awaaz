import AppKit
import AwaazStore
import AwaazTestSupport
import Foundation
import GRDB
import SwiftUI
import Testing

@testable import Awaaz
@testable import AwaazStore

// ADR 0011 D386
@MainActor @Suite struct SavedCardTests {
    nonisolated struct Line: Sendable, CustomTestStringConvertible {
        let seconds: Double
        let marks: Int
        let text: String
        var testDescription: String { text }
    }

    nonisolated static let summaries: [Line] = [
        Line(seconds: 46 * 60, marks: 3, text: "46 min, 3 marked"),
        Line(seconds: 46 * 60, marks: 0, text: "46 min"),
        Line(seconds: 0, marks: 0, text: "Under a minute"),
        Line(seconds: 31, marks: 0, text: "Under a minute"),
        Line(seconds: 59.9, marks: 1, text: "Under a minute, 1 marked"),
        Line(seconds: 60, marks: 0, text: "1 min"),
        Line(seconds: 119, marks: 0, text: "1 min"),
        Line(seconds: 59 * 60 + 59, marks: 0, text: "59 min"),
        Line(seconds: 60 * 60, marks: 0, text: "1 h"),
        Line(seconds: 72 * 60, marks: 1, text: "1 h 12 min, 1 marked"),
        Line(seconds: 128 * 60 + 30, marks: 2, text: "2 h 8 min, 2 marked"),
    ]

    @Test(arguments: summaries)
    func theSummaryShowsTheLengthAndMarksOnlyWhenThereAreSome(_ line: Line) {
        let saved = SavedMeeting(id: UUID(), duration: line.seconds, marks: line.marks)
        #expect(saved.summary == line.text)
    }

    nonisolated static let announcements: [Line] = [
        Line(
            seconds: 46 * 60, marks: 3,
            text: "Meeting saved, 46 minutes, 3 marked. It is first on the Meetings page."),
        Line(
            seconds: 46 * 60, marks: 0,
            text: "Meeting saved, 46 minutes. It is first on the Meetings page."),
        Line(
            seconds: 30, marks: 0,
            text: "Meeting saved, under a minute. It is first on the Meetings page."),
        Line(
            seconds: 61, marks: 1,
            text: "Meeting saved, 1 minute, 1 marked. It is first on the Meetings page."),
        Line(
            seconds: 72 * 60, marks: 0,
            text: "Meeting saved, 1 hour 12 minutes. It is first on the Meetings page."),
        Line(
            seconds: 120 * 60, marks: 0,
            text: "Meeting saved, 2 hours. It is first on the Meetings page."),
    ]

    // ADR 0017 D53
    @Test func aMeetingThatEndedOnItsOwnSaysWhy() {
        let quiet = SavedMeeting(id: UUID(), duration: 46 * 60, marks: 0, ending: .quiet)
        #expect(quiet.reason == "Stopped after 15 min with no speech")
        #expect(
            quiet.announcement
                == "Meeting saved, 46 minutes. It stopped after 15 minutes with no speech. It is first on the Meetings page."
        )
        #expect(SavedMeeting(id: UUID(), duration: 46 * 60, marks: 0).reason == nil)
    }

    @Test(arguments: announcements)
    func voiceOverHearsTheMeetingAndWhereToFindIt(_ line: Line) {
        let saved = SavedMeeting(id: UUID(), duration: line.seconds, marks: line.marks)
        #expect(saved.announcement == line.text)
    }

    static func speak(_ call: FakeCall) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(3.5)
        call.you.pause(6)
    }

    @Test(arguments: [false, true])
    func aCallReportsItsSavedMeetingOnceItIsReady(sorted: Bool) async throws {
        let voices = sorted ? FakeVoices(speakers: [0]) : nil
        try await MeetingCoordinatorTests().withCall(voices: { voices }) { call in
            var saved: [SavedMeeting] = []
            var phaseWhenSaved: [MeetingCoordinator.Phase] = []
            call.meetings.saved = { [weak meetings = call.meetings] in
                saved.append($0)
                if let meetings { phaseWhenSaved.append(meetings.phase) }
            }
            Self.speak(call)
            try await call.start()
            let id = try #require(call.meeting)
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 })
            await call.meetings.mark()
            await call.meetings.mark()
            #expect(saved.isEmpty)
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(saved.map(\.id) == [id])
            #expect(saved.first?.marks == 2)
            #expect((saved.first?.duration ?? -1) >= 0)
            #expect(phaseWhenSaved == [.idle], "the card shows once the call is over")
        }
    }

    @Test func aCallTheAppQuitInIsNeverReportedSaved() async throws {
        let voices = FakeVoices(speakers: [0])
        try await MeetingCoordinatorTests().withCall(voices: { voices }) { call in
            var saved: [SavedMeeting] = []
            call.meetings.saved = { saved.append($0) }
            Self.speak(call)
            voices.holdFinish()
            defer { voices.releaseFinish() }
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 && voices.added.count == 1 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { voices.finishWaits })
            call.meetings.endAtQuit()
            voices.releaseFinish()
            await stopping.value
            #expect(saved.isEmpty)
        }
    }

    @Test func aMeetingLeftSortingIsNeverReportedSaved() async throws {
        let voices = FakeVoices(speakers: [0])
        try await MeetingCoordinatorTests().withCall(voices: { voices }) { call in
            var saved: [SavedMeeting] = []
            call.meetings.saved = { saved.append($0) }
            try await call.rig.store.queue.write { db in
                try db.execute(
                    sql: """
                        CREATE TRIGGER reject_ready BEFORE UPDATE ON meetings
                        WHEN NEW.state = 'ready'
                        BEGIN SELECT RAISE(ABORT, 'test ready write'); END
                        """)
            }
            Self.speak(call)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 && voices.added.count == 1 })
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .sorting)
            #expect(call.transcript?.meeting.endedAt != nil)
            #expect(saved.isEmpty)
        }
    }
}

final class FakeCardWindow: CardWindow {
    var pointer: (Bool) -> Void = { _ in }
    let size = NSSize(width: 336, height: 55)
    var hasPointer = false
    private(set) var rest: NSRect?
    private(set) var lifts = 0
    private(set) var vanished = 0
    private(set) var finishLift: (@MainActor () -> Void)?

    func hang(at rest: NSRect) { self.rest = rest }

    func move(to rest: NSRect) { self.rest = rest }

    func lift(then done: @escaping @MainActor () -> Void) {
        lifts += 1
        finishLift = done
    }

    func vanish() { vanished += 1 }
}

final class CardRig {
    let clock = TestClock()
    private(set) var windows: [FakeCardWindow] = []
    private(set) var highlights: [Bool] = []
    private(set) var ups: [Bool] = []
    private(set) var log: [String] = []
    var underItem = true
    var placed = true
    var x: CGFloat = 600
    var display: CGDirectDisplayID? = 1
    private(set) lazy var card: DropCard = {
        let card = DropCard(clock: clock) { [unowned self] _ in
            let window = FakeCardWindow()
            windows.append(window)
            return window
        }
        card.place = { [unowned self] size in
            log.append("place")
            guard placed else { return nil }
            return DropCard.Place(
                rest: NSRect(x: x, y: 800, width: size.width, height: size.height),
                underItem: underItem, display: display)
        }
        card.highlight = { [unowned self] in highlights.append($0) }
        card.up = { [unowned self] in ups.append($0) }
        return card
    }()

    func note(_ step: String) { log.append(step) }

    func show() { card.show(Text("Saved"), for: .seconds(8)) }
}

// ADR 0011 D385
@MainActor @Suite struct DropCardTests {
    @Test func aCardFollowsTheItemWhenItMovesAndKeepsItsHold() async {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        rig.x = 637
        rig.underItem = false
        rig.card.follow()
        #expect(rig.windows.count == 1)
        #expect(rig.windows.first?.rest == NSRect(x: 637, y: 800, width: 336, height: 55))
        #expect(rig.highlights == [true, false])
        #expect(await eventually { rig.clock.sleeping == 1 })
        #expect(rig.card.isShown)
    }

    @Test func aCardThatMovesUnderAStillPointerWaitsForIt() async {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        #expect(await eventually { rig.clock.sleeping == 1 })
        rig.windows[0].hasPointer = true
        rig.x = 637
        rig.card.follow()
        await rig.clock.advance(by: .seconds(9))
        #expect(rig.windows[0].lifts == 0)
        #expect(rig.card.isShown)
    }

    @Test func anItemThatMovesToAnotherScreenLiftsTheCard() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        rig.display = 2
        rig.card.follow()
        #expect(rig.windows[0].lifts == 1)
        #expect(rig.windows[0].rest == NSRect(x: 600, y: 800, width: 336, height: 55))
        #expect(!rig.card.isShown)
        #expect(rig.highlights == [true, false])
    }

    @Test func theItemIsWatchedOnlyWhileACardIsUp() async {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        #expect(rig.ups == [true])
        rig.card.dismiss()
        #expect(rig.ups == [true, false])
        rig.show()
        rig.card.vanish()
        #expect(rig.ups == [true, false, true, false])
        rig.show()
        rig.placed = false
        rig.show()
        #expect(rig.ups == [true, false, true, false, true, false])
    }

    @Test func nothingFollowsWhenNoCardIsUp() {
        let rig = CardRig()
        rig.card.follow()
        #expect(rig.windows.isEmpty)
        #expect(!rig.log.contains("place"))
    }

    @Test func aCardHangsWhereItIsPlacedAndLightsTheItem() async {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        #expect(rig.windows.first?.rest == NSRect(x: 600, y: 800, width: 336, height: 55))
        #expect(rig.card.isShown)
        #expect(rig.highlights == [true])
        #expect(await eventually { rig.clock.sleeping == 1 })
        await rig.clock.advance(by: .seconds(8))
        #expect(await eventually { rig.windows.first?.lifts == 1 })
        #expect(!rig.card.isShown)
        #expect(rig.highlights == [true, false])
    }

    @Test func aCardAwayFromTheItemLightsNothing() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.underItem = false
        rig.show()
        #expect(rig.windows.first?.rest != nil)
        rig.card.dismiss()
        #expect(rig.highlights.isEmpty)
    }

    @Test func aCardWithNowhereToHangShowsNothing() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.placed = false
        rig.show()
        #expect(rig.windows.first?.rest == nil)
        #expect(!rig.card.isShown)
        #expect(rig.clock.sleeping == 0)
        #expect(rig.highlights.isEmpty)
    }

    @Test func aSecondCardReplacesOneThatIsUpAtOnce() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        rig.show()
        let (first, second) = (rig.windows[0], rig.windows[1])
        #expect(first.vanished == 1 && first.lifts == 0)
        #expect(second.rest != nil && second.vanished == 0)
        #expect(rig.card.isShown)
        #expect(rig.highlights == [true], "the item stays lit, no flicker")
    }

    @Test func aSecondCardReplacesOneThatIsLeaving() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        rig.card.dismiss()
        let first = rig.windows[0]
        #expect(first.lifts == 1)
        rig.show()
        #expect(first.vanished == 1)
        first.finishLift?()
        #expect(rig.card.isShown, "the old lift ending leaves the new card alone")
        #expect(rig.windows[1].vanished == 0 && rig.windows[1].lifts == 0)
        #expect(rig.highlights == [true, false, true])
    }

    @Test func dismissingUnderThePointerLiftsOnceAndTheHoldNeverFires() async {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        let window = rig.windows[0]
        #expect(await eventually { rig.clock.sleeping == 1 })
        window.pointer(true)
        #expect(await eventually { rig.clock.sleeping == 0 })
        rig.card.dismiss()
        window.pointer(false)
        await rig.clock.advance(by: .seconds(30))
        #expect(rig.clock.sleeping == 0)
        #expect(window.lifts == 1)
        #expect(rig.highlights == [true, false])
    }

    @Test func vanishTakesTheCardAndOneLeavingAtOnce() {
        let rig = CardRig()
        defer { rig.clock.stop() }
        rig.show()
        rig.card.dismiss()
        rig.show()
        rig.card.vanish()
        #expect(rig.windows.map(\.vanished) == [1, 1])
        #expect(!rig.card.isShown)
        #expect(rig.highlights == [true, false, true, false])
    }
}

// ADR 0011 D386
@MainActor @Suite struct SavedCardsTests {
    // ADR 0013 D422
    @Test func theEndOfACallSettlesTheItemThenHangsTheCardAndAnnouncesIt() async throws {
        try await AppClock.freeze(at: .now) {
            try await MeetingCoordinatorTests().withCall { call in
                let rig = CardRig()
                defer { rig.clock.stop() }
                let cards = SavedCards(meetings: call.meetings, card: rig.card)
                var announced: [String] = []
                cards.announce = { announced.append($0) }
                cards.settleItem = { rig.note("settle") }
                SavedCardTests.speak(call)
                try await call.start()
                call.play(through: 4)
                try #require(await eventually { call.lines.count == 1 })
                #expect(rig.windows.isEmpty)
                await call.meetings.stop()
                #expect(rig.log == ["settle", "place"], "placed against the plain item")
                #expect(rig.windows.count == 1 && rig.card.isShown)
                #expect(rig.highlights == [true])
                let meeting = try #require(call.transcript?.meeting)
                #expect(meeting.endedAt == meeting.startedAt, "the length comes from the app clock")
                #expect(
                    announced == [
                        "Meeting saved, under a minute. It is first on the Meetings page."
                    ])
                withExtendedLifetime(cards) {}
            }
        }
    }

    @Test func aNewRecordingLiftsTheCard() async throws {
        try await MeetingCoordinatorTests().withCall { call in
            let rig = CardRig()
            defer { rig.clock.stop() }
            let cards = SavedCards(meetings: call.meetings, card: rig.card)
            cards.announce = { _ in }
            SavedCardTests.speak(call)
            try await call.start()
            await call.meetings.stop()
            try #require(rig.card.isShown)
            try #require(await call.meetings.start(app: FakeCall.app, name: "Call"))
            #expect(await eventually { rig.windows.first?.lifts == 1 })
            #expect(!rig.card.isShown)
            #expect(rig.highlights == [true, false])
            await call.meetings.stop()
            withExtendedLifetime(cards) {}
        }
    }

    @Test func openingTheMenuLiftsTheCard() async throws {
        try await MeetingCoordinatorTests().withCall { call in
            let rig = CardRig()
            defer { rig.clock.stop() }
            let cards = SavedCards(meetings: call.meetings, card: rig.card)
            cards.announce = { _ in }
            SavedCardTests.speak(call)
            try await call.start()
            await call.meetings.stop()
            try #require(rig.card.isShown)
            cards.menuOpens()
            #expect(rig.windows.first?.lifts == 1)
            #expect(!rig.card.isShown)
        }
    }
}

// ADR 0011 D385
@MainActor @Suite struct CardHoldTests {
    @Test func theHoldEndsOnceAfterItsTime() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .milliseconds(7999))
        #expect(ended == 0)
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { ended == 1 })
        #expect(!hold.isHolding)
        #expect(clock.woken == 1, "one sleep, no polling")
    }

    @Test func thePointerOnTheCardPausesTheHoldAndItRunsOnForWhatIsLeft() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .seconds(5))
        hold.isPointerOn = true
        #expect(await eventually { clock.sleeping == 0 })
        await clock.advance(by: .seconds(60))
        #expect(ended == 0)
        hold.isPointerOn = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .milliseconds(2999))
        #expect(ended == 0)
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { ended == 1 })
    }

    @Test func aCardShownUnderThePointerWaitsForItToLeave() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.isPointerOn = true
        hold.start(.seconds(8))
        await clock.advance(by: .seconds(30))
        #expect(ended == 0)
        #expect(clock.sleeping == 0)
        hold.isPointerOn = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .seconds(8))
        #expect(await eventually { ended == 1 })
    }

    @Test func aCancelledHoldNeverEnds() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        hold.cancel()
        #expect(await eventually { clock.sleeping == 0 })
        await clock.advance(by: .seconds(20))
        hold.isPointerOn = true
        hold.isPointerOn = false
        await clock.advance(by: .seconds(20))
        // ADR 0013 D411
        #expect(
            clock.sleeping == 0, "the pointer coming and going starts no hold: \(clock.pending)")
        #expect(ended == 0)
    }
}

// ADR 0011 D386
@MainActor @Suite struct CardAnchorTests {
    let center = NotificationCenter()
    let menu = NSMenu()
    let window = NSWindow()

    final class Log {
        var opens = 0
        var closes = 0
        var moves = 0
        var lit: [Bool] = []
    }

    func anchor(_ log: Log, window: @escaping () -> NSWindow?) -> CardAnchor {
        let anchor = CardAnchor(menu: menu, center: center, window: window)
        anchor.menuOpens = { log.opens += 1 }
        anchor.menuCloses = { log.closes += 1 }
        anchor.itemMoves = { log.moves += 1 }
        anchor.highlight = { log.lit.append($0) }
        return anchor
    }

    @Test func theMenuOpeningLiftsTheCardAndOwnsTheHighlightWhileItTracks() {
        let log = Log()
        let anchor = anchor(log) { [window] in window }
        anchor.light(true)
        center.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        #expect(log.opens == 1)
        anchor.light(false)
        #expect(log.lit == [true])
        center.post(name: NSMenu.didEndTrackingNotification, object: menu)
        #expect(log.closes == 1)
        anchor.light(false)
        #expect(log.lit == [true, false])
        center.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
        center.post(name: NSMenu.didEndTrackingNotification, object: NSMenu())
        #expect(log.opens == 1 && log.closes == 1)
    }

    @Test func theCardFollowsOnlyTheItemsWindow() {
        let log = Log()
        let anchor = anchor(log) { [window] in window }
        anchor.follows(true)
        center.post(name: NSWindow.didResizeNotification, object: window)
        center.post(name: NSWindow.didMoveNotification, object: window)
        center.post(name: NSWindow.didMoveNotification, object: NSWindow())
        #expect(log.moves == 2)
        withExtendedLifetime(anchor) {}
    }

    @Test func withNoCardUpTheItemsMovesAreNotWatched() {
        let log = Log()
        let anchor = anchor(log) { [window] in window }
        center.post(name: NSWindow.didMoveNotification, object: window)
        anchor.follows(true)
        center.post(name: NSWindow.didMoveNotification, object: window)
        anchor.follows(false)
        center.post(name: NSWindow.didResizeNotification, object: window)
        #expect(log.moves == 1)
        withExtendedLifetime(anchor) {}
    }

    @Test func aWindowTheItemGetsLaterIsFollowedToo() {
        let log = Log()
        var current: NSWindow? = window
        let anchor = anchor(log) { current }
        anchor.follows(true)
        center.post(name: NSWindow.didMoveNotification, object: window)
        #expect(log.moves == 1)
        let later = NSWindow()
        current = later
        center.post(name: NSWindow.didResizeNotification, object: later)
        center.post(name: NSWindow.didResizeNotification, object: window)
        #expect(log.moves == 2)
        current = nil
        center.post(name: NSWindow.didResizeNotification, object: later)
        #expect(log.moves == 2)
        withExtendedLifetime(anchor) {}
    }
}

// ADR 0011 D386
@Suite struct ItemSpotTests {
    static let visible = NSRect(x: 0, y: 0, width: 1512, height: 944)
    static let card = NSSize(width: 336, height: 72)

    @Test func aCardHangsCentredUnderWhereTheShrinkingItemSettles() {
        let calling = DropCard.ItemSpot(
            button: NSRect(x: 1070, y: 950, width: 87, height: 22),
            window: NSRect(x: 1062, y: 944, width: 103, height: 34))
        let shrunk = DropCard.ItemSpot(
            button: NSRect(x: 1062, y: 950, width: 66, height: 22),
            window: NSRect(x: 1062, y: 944, width: 66, height: 34))
        let moved = DropCard.ItemSpot(
            button: NSRect(x: 1099, y: 950, width: 66, height: 22),
            window: NSRect(x: 1099, y: 944, width: 66, height: 34))
        let early = DropCard.Place.hanging(
            Self.card, under: shrunk.settled(keepingRightEdge: calling.window.maxX),
            in: Self.visible)
        let late = DropCard.Place.hanging(
            Self.card, under: moved.settled(keepingRightEdge: nil), in: Self.visible)
        #expect(early.rest.midX == moved.button.midX)
        #expect(early == late)
    }

    @Test func anItemTheSystemAlreadyMovedStaysWhereItIs() {
        let moved = DropCard.ItemSpot(
            button: NSRect(x: 1099, y: 950, width: 66, height: 22),
            window: NSRect(x: 1099, y: 944, width: 66, height: 34))
        #expect(moved.settled(keepingRightEdge: 1165) == moved.button)
        #expect(moved.settled(keepingRightEdge: nil) == moved.button)
    }

    @Test func aHiddenItemHangsTheCardAtTheScreensTopRight() {
        let place = DropCard.Place.hanging(Self.card, under: nil, in: Self.visible)
        #expect(!place.underItem)
        #expect(place.rest.maxX == Self.visible.maxX - Brand.Meeting.screenMargin)
    }
}

// ADR 0011 D385
@MainActor @Suite struct MeetingWindowReachTests {
    @Test func aCardTakesClicksButNeverTheKeys() {
        let card = MeetingWindow(reach: .clicks)
        #expect(!card.canBecomeKey)
        #expect(!card.ignoresMouseEvents)
        #expect(MeetingWindow(reach: .keys).canBecomeKey)
        #expect(MeetingWindow(reach: .none).ignoresMouseEvents)
    }

    // ADR 0011 D377
    @Test func aLiftStopsTheDropFromLanding() {
        let card = MeetingWindow(reach: .none)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        content.addSubview(NSButton(title: "Open", target: nil, action: nil))
        card.contentView = content
        card.lift {}
        #expect(card.motion.phase == .lifting)
        #expect(!card.isAccessibilityElement(), "a lifting window is no Accessibility element")
        #expect(
            card.accessibilityChildren()?.isEmpty != false,
            "a lifting window has no Accessibility children")
    }

    @Test func aTurnEasesOnTheTurnCurveAndADropOnTheSettle() {
        #expect(Brand.Meeting.timing(.turn) === Brand.Meeting.turn)
        #expect(Brand.Meeting.timing(.settle) === Brand.Meeting.settle)
    }
}

// ADR 0011 D385
@Suite struct WindowMotionTests {
    @Test func aTurnWhileDroppingLandsAtTheNewRestInTheTimeLeft() throws {
        var motion = WindowMotion()
        let drop = motion.drop(at: 10, for: 0.24)
        let turned = motion.turn(at: 10.1)
        let turn = try #require(turned)
        #expect(abs(turn.seconds - 0.14) < 0.000_001)
        #expect(drop.curve == .settle && turn.curve == .turn)
        let dropLands = motion.lands(drop)
        #expect(!dropLands)
        #expect(motion.phase != .still)
        let turnLands = motion.lands(turn)
        #expect(turnLands)
        #expect(motion.phase == .still)
    }

    @Test func aBurstOfTurnsNeverStretchesTheDrop() {
        var motion = WindowMotion()
        _ = motion.drop(at: 10, for: 0.24)
        var seconds: [TimeInterval] = []
        for now in [10.1, 10.2, 10.3] {
            if let turn = motion.turn(at: now) { seconds.append(turn.seconds) }
        }
        #expect(seconds.count == 3)
        #expect(seconds.allSatisfy { $0 <= 0.14 + 0.000_001 })
        #expect(seconds.last == 0)
    }

    @Test func aLiftDuringADropIsNeverSnappedBackByTheDrop() {
        var motion = WindowMotion()
        let drop = motion.drop(at: 10, for: 0.24)
        motion.lift()
        let lands = motion.lands(drop)
        #expect(!lands)
        #expect(motion.phase == .lifting)
        let turn = motion.turn(at: 10.1)
        #expect(turn == nil)
    }

    @Test func nothingTurnsWhileStill() {
        var motion = WindowMotion()
        let still = motion.turn(at: 1)
        #expect(still == nil)
        motion.stand()
        let stood = motion.turn(at: 1)
        #expect(stood == nil)
    }
}
