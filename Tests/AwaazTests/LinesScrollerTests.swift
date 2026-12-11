import AppKit
import Testing

@testable import Awaaz

// ADR 0011 D384
@MainActor @Suite struct LinesScrollerTests {
    final class Rows: NSView {
        override var isFlipped: Bool { true }
    }

    static func lines() -> (NSWindow, NSScrollView, LinesScroller) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 133), styleMask: .borderless,
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 133))
        scroll.documentView = Rows(frame: NSRect(x: 0, y: 0, width: 300, height: 1000))
        let scroller = LinesScroller()
        scroll.hasVerticalScroller = true
        scroll.verticalScroller = scroller
        window.contentView = scroll
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        return (window, scroll, scroller)
    }

    @Test func aScrollerCallThatMovesNothingMarksNothing() {
        let (window, scroll, scroller) = Self.lines()
        defer { window.close() }
        var marks = 0
        scroller.moved = { _ in marks += 1 }
        let start = scroll.contentView.bounds.origin
        _ = scroller.accessibilityPerformDecrement()
        scroller.setAccessibilityValue(scroller.doubleValue as NSNumber)
        #expect(scroll.contentView.bounds.origin == start, "at the top, nothing can move up")
        #expect(marks == 0, "only a call that moves the list is the person's")
    }

    @Test func aScrollerSetThatMovesTheListMarksItOnceWithItsWay() {
        let (window, scroll, scroller) = Self.lines()
        defer { window.close() }
        var marks: [LinesFollow.Toward] = []
        scroller.moved = { marks.append($0) }
        let start = scroll.contentView.bounds.origin
        scroller.setAccessibilityValue(0.5 as NSNumber)
        #expect(scroll.contentView.bounds.origin != start, "the set moves the list")
        #expect(
            marks == [.bottom],
            "one set is one mark, though AppKit sends the scroller's action in it")
        scroller.setAccessibilityValue(0.2 as NSNumber)
        #expect(marks == [.bottom, .top], "a set back up the list is marked as a move up")
    }

    @Test func theListsOwnScrollMarksNothing() {
        let (window, scroll, scroller) = Self.lines()
        defer { window.close() }
        var marks = 0
        scroller.moved = { _ in marks += 1 }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 400))
        scroll.reflectScrolledClipView(scroll.contentView)
        #expect(scroll.contentView.bounds.origin.y == 400, "a catch-up moves the list")
        #expect(marks == 0, "only the scroller's own calls are the person's")
    }

    static func scrollView() -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 133))
        scroll.documentView = Rows(frame: NSRect(x: 0, y: 0, width: 300, height: 1000))
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .legacy
        return scroll
    }

    static func pinned() -> (NSWindow, NSScrollView, OverlayScroller.Pin) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 133), styleMask: .borderless,
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let room = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 133))
        window.contentView = room
        let scroll = scrollView()
        room.addSubview(scroll)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        let pin = OverlayScroller.Pin()
        scroll.documentView?.addSubview(pin)
        return (window, scroll, pin)
    }

    @Test func thePinPutsItsOwnOverlayScrollerOnTheLines() throws {
        let (window, scroll, _) = Self.pinned()
        defer { window.close() }
        let scroller = try #require(scroll.verticalScroller as? LinesScroller)
        #expect(scroll.scrollerStyle == .overlay, "the lines keep their full width")
        #expect(scroller.scrollerStyle == .overlay, "its scroller draws as overlay too")
        scroll.scrollerStyle = .legacy
        #expect(
            scroll.scrollerStyle == .overlay && scroller.scrollerStyle == .overlay,
            "a change of style is taken back")
    }

    @Test func aScrollerPutInItsPlaceIsReplacedAgain() {
        let (window, scroll, _) = Self.pinned()
        defer { window.close() }
        scroll.verticalScroller = NSScroller()
        #expect(scroll.verticalScroller is LinesScroller, "a swapped-in one would mark nothing")
        #expect(scroll.verticalScroller?.scrollerStyle == .overlay)
    }

    @Test func theLiveScrollAScrollerMovePostsIsNotHeardAsAnother() throws {
        let (window, scroll, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        let scroller = try #require(scroll.verticalScroller as? LinesScroller)
        scroller.setAccessibilityValue(0.5 as NSNumber)
        #expect(kinds == [.scroller(.bottom)], "one set is one mark, not a live scroll as well")
    }

    @Test func aWheelStepIsMarkedWithItsWay() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: 3)
        pin.wheeled(by: 0)
        pin.wheeled(by: -1.5)
        #expect(
            kinds == [.wheel(.top), .wheel(.bottom)],
            "a positive delta scrolls up, a negative one down, and none says nothing")
    }

    @Test func aPinMovedToOtherLinesHearsOnlyThem() throws {
        let (window, first, pin) = Self.pinned()
        defer { window.close() }
        let second = Self.scrollView()
        second.frame.origin.x = 300
        window.contentView?.addSubview(second)
        pin.removeFromSuperview()
        second.documentView?.addSubview(pin)
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        let center = NotificationCenter.default
        center.post(name: NSScrollView.willStartLiveScrollNotification, object: first)
        #expect(kinds.isEmpty, "the lines it left are not heard")
        center.post(name: NSScrollView.willStartLiveScrollNotification, object: second)
        #expect(kinds == [.liveStarted], "the lines it is on are")
        #expect(second.verticalScroller is LinesScroller && second.scrollerStyle == .overlay)
    }

    @Test func liftOffJitterAfterAMoveUpIsNoWay() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: 8, precise: true)
        pin.wheeled(by: -0.3, precise: true)
        pin.wheeled(by: -0.9, precise: true)
        #expect(kinds == [.wheel(.top)], "fingers settling as they lift went nowhere")
    }

    @Test func aSlowDragTheOtherWayCountsOnceItAddsUpPastTheJitter() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: -8, precise: true)
        for _ in 0..<3 { pin.wheeled(by: 0.5, precise: true) }
        #expect(kinds == [.wheel(.bottom)], "1.5 pt up could still be settling fingers")
        pin.wheeled(by: 0.5, precise: true)
        #expect(
            kinds == [.wheel(.bottom), .wheel(.top)],
            "2 pt up in small steps is a slow drag up, so a move down before it is not read")
    }

    @Test func aMostlySidewaysSwipeIsNoWay() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: -3, across: 8, precise: true)
        pin.wheeled(by: -3, across: 8)
        #expect(kinds.isEmpty, "a swipe between days, not a scroll of the lines")
    }

    @Test func aMouseWheelsSmallestStepIsAWay() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: 0.1)
        #expect(kinds == [.wheel(.top)], "a wheel without precise deltas does not jitter")
    }

    @Test func aTrackpadTouchStartsAFreshWay() {
        let (window, _, pin) = Self.pinned()
        defer { window.close() }
        var kinds: [OverlayScroller.Mark.Kind] = []
        pin.marked = { kinds.append($0.kind) }
        pin.wheeled(by: -8, precise: true)
        pin.wheeled(by: 0, precise: true, began: true)
        pin.wheeled(by: 1.5, precise: true)
        #expect(
            kinds == [.wheel(.bottom), .wheelBegan],
            "the touch clears the last way, and 1.5 pt after it could still be settling")
        pin.wheeled(by: 1, precise: true)
        #expect(kinds == [.wheel(.bottom), .wheelBegan, .wheel(.top)])
    }

    final class Clock {
        var now: TimeInterval = 1000
    }

    static func bottom(of scroll: NSScrollView) -> CGFloat {
        (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
    }

    static func grow(_ scroll: NSScrollView, by points: CGFloat) {
        guard let rows = scroll.documentView else { return }
        rows.setFrameSize(NSSize(width: rows.frame.width, height: rows.frame.height + points))
    }

    static func move(_ scroll: NSScrollView, to offset: CGFloat) {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    static func landing(
        reduceMotion: Bool = true
    ) -> (
        NSWindow, NSScrollView, OverlayScroller.Pin, OverlayScroller.Lander, Clock
    ) {
        let (window, scroll, pin) = pinned()
        let clock = Clock()
        pin.clock = { clock.now }
        pin.reduceMotion = reduceMotion
        let lander = OverlayScroller.Lander()
        lander.attach(pin)
        return (window, scroll, pin, lander, clock)
    }

    @MainActor final class Panel {
        var follow = LinesFollow()
        let scroll: NSScrollView
        let lander: OverlayScroller.Lander

        init(_ scroll: NSScrollView, _ lander: OverlayScroller.Lander) {
            self.scroll = scroll
            self.lander = lander
        }

        var place: LinesFollow.Place {
            LinesFollow.Place(
                offset: scroll.contentView.bounds.origin.y,
                content: scroll.documentView?.frame.height ?? 0,
                visible: scroll.contentView.bounds.height)
        }

        func heard(_ mark: OverlayScroller.Mark) {
            var here = place
            here.offset = mark.offset
            lander.heard(mark.kind, at: here, in: &follow)
        }

        func jump() {
            lander.jump(at: place, in: &follow)
        }

        func moved(from old: LinesFollow.Place, to new: LinesFollow.Place) {
            lander.moved(from: old, to: new, by: .nobody, in: &follow)
        }

        func frame(at now: TimeInterval, of pin: OverlayScroller.Pin) {
            let old = place
            pin.frame(at: now)
            moved(from: old, to: place)
        }
    }

    static func wired(
        reduceMotion: Bool = true
    ) -> (NSWindow, NSScrollView, OverlayScroller.Pin, Panel, Clock) {
        let (window, scroll, pin, lander, clock) = landing(reduceMotion: reduceMotion)
        let panel = Panel(scroll, lander)
        pin.marked = { [panel] in panel.heard($0) }
        return (window, scroll, pin, panel, clock)
    }

    static func landed(_ pin: OverlayScroller.Pin, _ panel: Panel, _ clock: Clock) {
        panel.lander.apply(.bottom, following: true)
        pin.frame(at: clock.now)
    }

    @Test func aMouseWheelDownAtTheBottomStillFollowsTheNextLine() {
        let (window, scroll, pin, panel, clock) = Self.wired()
        defer { window.close() }
        Self.landed(pin, panel, clock)
        pin.wheeled(by: -3)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "a wheel roll down at the bottom scrolls nothing and leaves the list following")
        #expect(!panel.follow.showsLatest(at: panel.place))
    }

    @Test func aSidewaysTiltStillFollowsTheNextLine() {
        let (window, scroll, pin, panel, clock) = Self.wired()
        defer { window.close() }
        Self.landed(pin, panel, clock)
        pin.wheeled(by: 1, across: 8)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "a tilt of the wheel to the side is not a scroll of the lines")
        #expect(!panel.follow.showsLatest(at: panel.place))
    }

    @Test func aTouchThatLiftsWithoutScrollingLeavesTheLineThatCameDuringItInView() {
        let (window, scroll, pin, panel, clock) = Self.wired()
        defer { window.close() }
        Self.landed(pin, panel, clock)
        pin.wheeled(by: 0, precise: true, began: true)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        pin.wheeled(by: 0, precise: true)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "fingers resting on the trackpad are not a scroll, so the new line lands")
        #expect(!panel.follow.showsLatest(at: panel.place))
    }

    @Test func aLiveScrollKeepsALandedListWhereItIs() {
        let (window, scroll, pin, panel, clock) = Self.wired()
        defer { window.close() }
        Self.landed(pin, panel, clock)
        let landed = scroll.contentView.bounds.origin.y
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == landed,
            "while the person's scroll runs, rows that grow move nothing")
    }

    @Test func aLiveScrollStopsAFlightWhereItIs() {
        let (window, scroll, pin, panel, clock) = Self.wired(reduceMotion: false)
        defer { window.close() }
        panel.jump()
        clock.now += 0.05
        pin.frame(at: clock.now)
        let reached = scroll.contentView.bounds.origin.y
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == reached,
            "a trackpad scroll takes the list from Latest's jump")
    }

    @Test func aWheelUpStopsAFlightWhereItIs() {
        let (window, scroll, pin, panel, clock) = Self.wired(reduceMotion: false)
        defer { window.close() }
        panel.jump()
        clock.now += 0.05
        pin.frame(at: clock.now)
        let reached = scroll.contentView.bounds.origin.y
        pin.wheeled(by: 3)
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == reached,
            "a wheel notch up takes the list from Latest's jump")
        #expect(panel.follow.showsLatest(at: panel.place))
    }

    @Test func aHoldWhileStillFollowingStopsAFlightWhereItIs() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        lander.apply(.end, following: true)
        clock.now += 0.05
        pin.frame(at: clock.now)
        let held = scroll.contentView.bounds.origin.y
        lander.apply(.hold, following: true)
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == held,
            "a scroller set that ends at the bottom holds the list and keeps it following")
    }

    @Test func aFlightEndsWhenItsLinesLeaveTheWindow() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        lander.apply(.end, following: true)
        clock.now += 0.05
        pin.frame(at: clock.now)
        let held = scroll.contentView.bounds.origin.y
        scroll.removeFromSuperview()
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == held,
            "the flight ended when the lines left the window, so no display link is left firing")
    }

    @Test func aFlightLandsAtOnceWhenThePanelIsOrderedOut() throws {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        window.orderFront(nil)
        try #require(window.isVisible, "the panel is on screen while its lines fly")
        lander.apply(.end, following: true)
        clock.now += 0.05
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y < Self.bottom(of: scroll))
        window.orderOut(nil)
        clock.now += 0.016
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "closed as the app closes the panel, the flight ends at the newest line on its next frame"
        )
        let landed = scroll.contentView.bounds.origin.y
        clock.now += 0.016
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y == landed)
    }

    @Test func anUnmarkedMoveUpDuringAFlightStopsItWhileAnAssistiveToolIsOn() {
        let (window, scroll, pin, panel, clock) = Self.wired(reduceMotion: false)
        defer { window.close() }
        panel.follow.assisted = true
        panel.jump()
        clock.now += 0.05
        panel.frame(at: clock.now, of: pin)
        #expect(panel.follow.isFollowing, "the pin's own step is the list's")
        let old = panel.place
        Self.move(scroll, to: old.offset - 40)
        panel.moved(from: old, to: panel.place)
        let moved = scroll.contentView.bounds.origin.y
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(
            !panel.follow.isFollowing && scroll.contentView.bounds.origin.y == moved,
            "VO-Up during a flight resizes nothing, so it is someone else's move and the flight stops where it left the list"
        )
    }

    @Test func aShiftWithAResizeDuringLatestsFlightStillLandsWhileAnAssistiveToolIsOn() {
        let (window, scroll, pin, panel, clock) = Self.wired(reduceMotion: false)
        defer { window.close() }
        panel.follow.assisted = true
        let start = clock.now
        panel.jump()
        clock.now = start + 0.05
        panel.frame(at: clock.now, of: pin)
        let old = panel.place
        Self.grow(scroll, by: -1)
        Self.move(scroll, to: old.offset - 1)
        panel.moved(from: old, to: panel.place)
        clock.now = start + 0.1
        panel.frame(at: clock.now, of: pin)
        clock.now = start + 0.3
        panel.frame(at: clock.now, of: pin)
        #expect(
            panel.follow.isFollowing
                && scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "a row above measured 1 pt shorter shifts the clip as the document shrinks, which is the list's own move"
        )
    }

    @Test func aReportThatComesAfterTheFlightsLastStepCountsItAsTheLists() {
        let (window, scroll, pin, panel, clock) = Self.wired(reduceMotion: false)
        defer { window.close() }
        panel.follow.assisted = true
        let start = clock.now
        panel.jump()
        clock.now = start + 0.29
        panel.frame(at: clock.now, of: pin)
        let old = panel.place
        clock.now = start + 0.3
        pin.frame(at: clock.now)
        Self.move(scroll, to: scroll.contentView.bounds.origin.y - 8)
        Self.grow(scroll, by: -8)
        var lagging = panel.place
        lagging.content = old.content
        panel.moved(from: old, to: lagging)
        #expect(
            panel.follow.isFollowing,
            "SwiftUI reports the flight's last step and a shift together after the flight ended, with its height a step behind, and it is still the list's own move"
        )
    }

    @Test func aLandedListWhoseRowsGrowAfterTheLandingGoesToTheNewBottom() {
        let (window, scroll, pin, lander, clock) = Self.landing()
        defer { window.close() }
        lander.apply(.bottom, following: true)
        #expect(scroll.contentView.bounds.origin.y == 0, "the list moves on the next frame")
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "the landing goes to the bottom the scroll view has now")
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "rows measured taller after the landing, with no new report, take the list down")
        Self.grow(scroll, by: -20)
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y == Self.bottom(of: scroll))
    }

    @Test func aMoveWithNoMarkerIsNotPulledBackWhenRowsGrow() {
        let (window, scroll, pin, lander, clock) = Self.landing()
        defer { window.close() }
        lander.apply(.bottom, following: true)
        pin.frame(at: clock.now)
        let moved = Self.bottom(of: scroll) - 50
        Self.move(scroll, to: moved)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == moved,
            "a VoiceOver or Switch Control move sets no marker, and the follow rule decides on it")
    }

    @Test func aListAMoveWithNoMarkerBringsBackToTheBottomFollowsTheNextLine() {
        let (window, scroll, pin, lander, clock) = Self.landing()
        defer { window.close() }
        lander.apply(.bottom, following: true)
        pin.frame(at: clock.now)
        Self.move(scroll, to: Self.bottom(of: scroll) - 50)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        Self.move(scroll, to: Self.bottom(of: scroll))
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "the follow rule never stopped following, so the pin never stopped either")
    }

    @Test func aHoldLetsALandedListGo() {
        let (window, scroll, pin, lander, clock) = Self.landing()
        defer { window.close() }
        lander.apply(.bottom, following: true)
        pin.frame(at: clock.now)
        let landed = scroll.contentView.bounds.origin.y
        lander.apply(.hold, following: false)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y == landed, "a held list stays where it is")
    }

    @Test func aReopenedPanelFollowsItsRowsFromTheStart() {
        let (window, scroll, pin, _, clock) = Self.landing()
        defer { window.close() }
        Self.move(scroll, to: Self.bottom(of: scroll))
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "the panel opens following, before any scroll of its own")
    }

    @Test func aListScrolledBackToTheBottomFollowsAgain() {
        let (window, scroll, pin, lander, clock) = Self.landing()
        defer { window.close() }
        lander.apply(.stay, following: false)
        Self.move(scroll, to: Self.bottom(of: scroll))
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y < Self.bottom(of: scroll),
            "while the person reads, rows that grow move nothing")
        Self.move(scroll, to: Self.bottom(of: scroll))
        lander.apply(.stay, following: true)
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "back at the bottom, flush, so asked for no scroll, it follows again")
    }

    @Test func aHoldStopsAFlightWhereTheHoldLeftIt() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        lander.apply(.end, following: true)
        clock.now += 0.05
        pin.frame(at: clock.now)
        let held = scroll.contentView.bounds.origin.y
        #expect(held > 0 && held < Self.bottom(of: scroll), "50 ms into a 300 ms jump")
        lander.apply(.hold, following: false)
        clock.now += 0.4
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y == held, "the hold ends the flight")
    }

    @Test func rowsThatGrowDuringAFlightMoveItsTargetNotItsDeadline() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        let start = clock.now
        lander.apply(.end, following: true)
        clock.now = start + 0.1
        pin.frame(at: clock.now)
        Self.grow(scroll, by: 46)
        clock.now = start + 0.2
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y < Self.bottom(of: scroll))
        clock.now = start + 0.3
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "the jump ends at the new bottom when it was due, 300 ms after it began")
    }

    @Test func aFlightTheScrollViewShiftsAsRowsAboveAreMeasuredStillLands() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        let start = clock.now
        lander.apply(.end, following: true)
        clock.now = start + 0.05
        pin.frame(at: clock.now)
        Self.move(scroll, to: scroll.contentView.bounds.origin.y - 5)
        Self.grow(scroll, by: 8)
        clock.now = start + 0.1
        pin.frame(at: clock.now)
        clock.now = start + 0.3
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "the scroll view shifting the clip 5 pt to keep its rows still as rows above are measured is not a person"
        )
    }

    @Test func reduceMotionTurnedOnMidFlightLandsAtOnce() {
        let (window, scroll, pin, lander, clock) = Self.landing(reduceMotion: false)
        defer { window.close() }
        lander.apply(.end, following: true)
        clock.now += 0.05
        pin.frame(at: clock.now)
        pin.reduceMotion = true
        pin.frame(at: clock.now)
        #expect(scroll.contentView.bounds.origin.y == Self.bottom(of: scroll))
        Self.grow(scroll, by: 46)
        pin.frame(at: clock.now)
        #expect(
            scroll.contentView.bounds.origin.y == Self.bottom(of: scroll),
            "rows that grow then are followed at once too")
    }
}
