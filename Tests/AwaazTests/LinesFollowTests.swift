import CoreGraphics
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D384
@MainActor @Suite struct LinesFollowTests {
    static func place(_ offset: CGFloat, content: CGFloat = 1000) -> LinesFollow.Place {
        LinesFollow.Place(offset: offset, content: content, visible: 133)
    }

    static let bottom = place(867)

    @Test func aNewLineAtTheBottomIsFollowed() {
        var follow = LinesFollow()
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom, "the list scrolls to the new line")
        let step = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(880, content: 1040), by: .list)
        let arrived = follow.moved(
            from: Self.place(880, content: 1040), to: Self.place(907, content: 1040), by: .nobody)
        #expect(step == .stay && arrived == .stay)
        #expect(follow.isFollowing)
    }

    // ADR 0011 D396
    @Test func aShorterViewWhileFollowingStillEndsAtTheNewestLine() {
        var follow = LinesFollow()
        let shorter = LinesFollow.Place(offset: 867, content: 1000, visible: 81)
        #expect(follow.moved(from: Self.bottom, to: shorter, by: .nobody) == .bottom)
        var back = LinesFollow()
        let wasShort = LinesFollow.Place(offset: 919, content: 1000, visible: 81)
        #expect(back.moved(from: wasShort, to: Self.bottom, by: .nobody) == .stay)
        #expect(back.isFollowing, "the taller view is at the bottom and keeps following")
    }

    @Test func scrollingUpStopsFollowingAndNewLinesLeaveThePlaceAlone() {
        var follow = LinesFollow()
        follow.went(.top)
        let up = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        #expect(up == .stay && !follow.isFollowing)
        let grew = follow.moved(
            from: Self.place(600), to: Self.place(600, content: 1040), by: .nobody)
        let rested = follow.settled(at: Self.place(600, content: 1040))
        #expect(grew == .stay && rested == .hold, "nothing scrolls the person away")
        #expect(!follow.isFollowing)
    }

    @Test func aScrollerSetStopsFollowingAndHoldsWhereItLeavesTheList() {
        var follow = LinesFollow()
        follow.went(.top)
        let set = follow.marked(.scroller, at: Self.place(0))
        #expect(set == .hold && !follow.isFollowing)
        follow.went(.bottom)
        let again = follow.marked(.scroller, at: Self.place(300))
        #expect(again == .hold && !follow.isFollowing, "each set holds where it leaves the list")
        follow.went(.bottom)
        let end = follow.marked(.scroller, at: Self.bottom)
        #expect(end == .hold && follow.isFollowing, "a set to the end follows again")
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom)
    }

    @Test func aKnobDragStopsFollowingUntilItIsLetGoAtTheBottom() {
        var follow = LinesFollow()
        follow.went(.top)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        #expect(!follow.isFollowing && !follow.showsLatest(at: Self.bottom))
        _ = follow.moved(from: Self.bottom, to: Self.place(500), by: .nobody)
        #expect(follow.showsLatest(at: Self.place(500)), "away from the bottom, Latest shows")
        let grew = follow.moved(
            from: Self.place(500), to: Self.place(500, content: 1040), by: .nobody)
        #expect(grew == .stay, "a line that comes while the knob is held moves nothing")
        let down = Self.place(907, content: 1040)
        follow.went(.bottom)
        _ = follow.moved(from: Self.place(500, content: 1040), to: down, by: .nobody)
        let up = follow.liveEnded(at: down)
        #expect(up == .stay && follow.isFollowing, "let go at the bottom, the list follows again")
    }

    @Test func aMoveWithNoMarkerNeverStopsFollowing() {
        var follow = LinesFollow()
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom)
        let up = follow.moved(
            from: Self.place(880, content: 1040), to: Self.place(270, content: 1040), by: .nobody)
        #expect(up == .bottom && follow.isFollowing, "with no marker, the catch-up goes on")
        _ = follow.moved(
            from: Self.place(270, content: 1040), to: Self.place(907, content: 1040), by: .nobody)
        let again = follow.moved(
            from: Self.place(907, content: 1040), to: Self.place(300, content: 1040), by: .nobody)
        #expect(again == .bottom && follow.isFollowing, "at the bottom too, it is the list's")
        let rested = follow.settled(at: Self.place(300, content: 1040))
        #expect(rested == .bottom && follow.isFollowing)
    }

    @Test func aMoveWithNoMarkerNeverTurnsFollowingBackOn() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        #expect(follow.settled(at: Self.place(600)) == .hold)
        let down = follow.moved(from: Self.place(600), to: Self.bottom, by: .nobody)
        #expect(down == .stay && !follow.isFollowing, "only a person's scroll follows again")
        #expect(!follow.showsLatest(at: Self.bottom), "Latest shows only where its scroll moves")
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .stay && follow.showsLatest(at: Self.place(867, content: 1040)))
    }

    @Test func aNudgeUpWithinTheSlackStillStopsFollowing() {
        var follow = LinesFollow()
        let nudged = Self.place(867 - LinesFollow.slack)
        follow.went(.top)
        let nudge = follow.moved(from: Self.bottom, to: nudged, by: .person)
        #expect(nudge == .stay && !follow.showsLatest(at: nudged), "Latest stays hidden")
        let rested = follow.settled(at: nudged)
        #expect(
            rested == .hold && !follow.isFollowing, "the person moved up, so nothing pulls back")
        let line = Self.place(nudged.offset, content: 1040)
        let grew = follow.moved(from: nudged, to: line, by: .nobody)
        #expect(
            grew == .stay && follow.showsLatest(at: line),
            "the new line lands below, one press of Latest away")
    }

    @Test func scrollingBackToTheBottomFollowsAgain() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        follow.went(.bottom)
        let back = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        #expect(back == .stay && !follow.showsLatest(at: Self.bottom))
        #expect(follow.settled(at: Self.bottom) == .stay && follow.isFollowing)
    }

    @Test func theJumpFollowsAtOnceAndItsOwnMovesDoNotStopIt() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        #expect(follow.isFollowing)
        _ = follow.moved(from: Self.place(100), to: Self.place(400), by: .nobody)
        #expect(follow.isFollowing, "a step of the jump is not the person scrolling")
        let midJump = follow.moved(
            from: Self.place(400), to: Self.place(500, content: 1040), by: .list)
        #expect(midJump == .stay)
        let rested = follow.settled(at: Self.place(867, content: 1040))
        #expect(rested == .bottom, "a line came mid-jump, so it scrolls on to it")
        _ = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(907, content: 1040), by: .nobody)
        #expect(follow.isFollowing)
        follow.went(.top)
        _ = follow.marked(.live, at: Self.place(907, content: 1040))
        _ = follow.moved(
            from: Self.place(907, content: 1040), to: Self.place(500, content: 1040), by: .nobody)
        #expect(!follow.isFollowing, "once at the bottom, a person's scroll up stops it again")
    }

    @Test func thePersonTakesOverAJump() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        follow.went(.top)
        _ = follow.moved(from: Self.place(300), to: Self.place(200), by: .person)
        #expect(!follow.isFollowing)
        let rested = follow.settled(at: Self.place(200))
        #expect(rested == .hold)
    }

    @Test func eachScrollPhaseSaysWhoMovedTheList() {
        let movers: [(ScrollPhase, LinesFollow.Mover)] = [
            (.idle, .nobody), (.tracking, .person), (.interacting, .person),
            (.decelerating, .person), (.animating, .list),
        ]
        for (phase, mover) in movers {
            #expect(LinesFollow.Mover(phase) == mover, "\(phase)")
        }
    }

    @Test func aWheelStepUpThatAlsoMeasuresRowsAboveStopsFollowing() {
        var follow = LinesFollow()
        let measured = Self.place(827, content: 1060)
        follow.went(.top)
        let up = follow.moved(from: Self.bottom, to: measured, by: .person)
        #expect(up == .stay && !follow.isFollowing, "the step up is the reader's, not a new line")
        let rested = follow.settled(at: measured)
        #expect(rested == .hold, "nothing pulls the reader back down")
    }

    @Test func aRowMeasuredWhileCatchingUpIsCaughtUpToo() {
        var follow = LinesFollow()
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom)
        let measured = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(907, content: 1060), by: .nobody)
        #expect(measured == .bottom, "the list goes on to the new bottom")
        #expect(follow.isFollowing)
    }

    @Test func aLineThatArrivesAsThePersonScrollsBackDownIsFollowed() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        follow.went(.bottom)
        _ = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        let line = Self.place(867, content: 1040)
        let grew = follow.moved(from: Self.bottom, to: line, by: .person)
        #expect(grew == .stay, "a line arriving is not the person scrolling up")
        let rested = follow.settled(at: line)
        #expect(
            rested == .bottom && follow.isFollowing,
            "the person's last move left the list at the bottom, so it goes on to the new line")
    }

    @Test func aCoastDownThatALineOutrunsStillFollowsOnceItRests() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        follow.went(.bottom)
        _ = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        _ = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .person)
        let coasted = Self.place(872, content: 1040)
        _ = follow.moved(from: Self.place(867, content: 1040), to: coasted, by: .person)
        let rested = follow.settled(at: coasted)
        #expect(
            rested == .bottom && follow.isFollowing,
            "the scroll reached the bottom and only went down after, 35 pt short of a new line")
    }

    @Test func aNotchDownAtTheBottomThatALineOutrunsStillFollowsOnceItEnds() {
        var follow = LinesFollow()
        follow.went(.bottom)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        let line = Self.place(867, content: 1044)
        #expect(follow.moved(from: Self.bottom, to: line, by: .person) == .stay)
        let down = Self.place(877, content: 1044)
        #expect(follow.moved(from: line, to: down, by: .person) == .stay)
        #expect(!follow.isFollowing, "the notch is still under way")
        let ended = follow.liveEnded(at: down)
        #expect(
            ended == .bottom && follow.isFollowing,
            "a move down from the bottom is not a move away from it, so the list goes on")
    }

    @Test func aLiveScrollUpWhoseReportComesAfterItsEndStillStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.marked(.live, at: Self.bottom)
        let up = follow.liveEnded(at: Self.place(700))
        #expect(
            up == .hold && !follow.isFollowing,
            "the end's own offset shows the move up before any report of it")
    }

    @Test func aScrollUpThenPartWayBackDownLeavesLatestShowing() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.marked(.live, at: Self.bottom)
        _ = follow.moved(from: Self.bottom, to: Self.place(830), by: .person)
        let back = Self.place(850)
        follow.went(.bottom)
        _ = follow.moved(from: Self.place(830), to: back, by: .person)
        let ended = follow.liveEnded(at: back)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: back),
            "the last move away from the bottom was up, and the way back stopped short")
    }

    @Test func aNotchUpThatRowsMeasuredTallerAboveCarryDownStillStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        let up = Self.place(927, content: 1100)
        #expect(follow.moved(from: Self.bottom, to: up, by: .person) == .stay)
        let ended = follow.liveEnded(at: up)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: up),
            "the notch left the list 40 pt from the bottom, though rows above raised its offset")
    }

    @Test func aNotchUpInTheSameReportAsRowsMeasuredShorterBelowStillStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        let taller = Self.place(867, content: 1080)
        #expect(follow.moved(from: Self.bottom, to: taller, by: .person) == .stay)
        let up = Self.place(827, content: 1020)
        #expect(follow.moved(from: taller, to: up, by: .person) == .stay)
        let ended = follow.liveEnded(at: up)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: up),
            "the offset went up 40 pt, though a shrink below brought the bottom 20 pt nearer")
    }

    @Test func aNotchUpThatRowsAboveCarryDownAsRowsBelowShrinkStillStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        let taller = Self.place(867, content: 1080)
        #expect(follow.moved(from: Self.bottom, to: taller, by: .person) == .stay)
        let up = Self.place(877, content: 1070)
        #expect(follow.moved(from: taller, to: up, by: .person) == .stay)
        let ended = follow.liveEnded(at: up)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: up),
            "the offset and the distance both say down, but the bottom fell, so neither is sure")
    }

    @Test func rowsMeasuredTallerAboveDuringAScrollAtTheBottomKeepItFollowing() {
        var follow = LinesFollow()
        follow.went(.bottom)
        _ = follow.marked(.live, at: Self.bottom)
        let shifted = Self.place(967, content: 1100)
        _ = follow.moved(from: Self.bottom, to: shifted, by: .person)
        let ended = follow.liveEnded(at: shifted)
        #expect(
            ended == .stay && follow.isFollowing, "the offset moved with the rows, not the reader")
    }

    @Test func aScrollerMoveDuringALiveScrollIsPartOfIt() {
        var follow = LinesFollow()
        _ = follow.marked(.live, at: Self.bottom)
        follow.went(.top)
        let up = follow.marked(.scroller, at: Self.place(500))
        #expect(up == .hold && !follow.isFollowing && follow.showsLatest(at: Self.place(500)))
        follow.went(.bottom)
        let back = follow.marked(.scroller, at: Self.bottom)
        #expect(back == .hold && !follow.isFollowing, "the live scroll is still under way")
        let ended = follow.liveEnded(at: Self.bottom)
        #expect(ended == .stay && follow.isFollowing, "its last move left the list at the bottom")
    }

    @Test func noScrollIsAskedForThatWouldNotMove() {
        var follow = LinesFollow()
        let flush = Self.place(867 - LinesFollow.least / 2)
        let rested = follow.settled(at: flush)
        #expect(rested == .stay, "already at the bottom")
        let grew = follow.moved(
            from: flush, to: Self.place(flush.offset, content: 1000 + LinesFollow.least),
            by: .nobody)
        #expect(grew == .bottom, "a row that grows by a point is scrolled to")
    }

    @Test func aScrollThatRestsJustShortOfTheBottomGoesTheRestOfTheWay() {
        var follow = LinesFollow()
        let short = Self.place(867 - LinesFollow.slack)
        follow.went(.bottom)
        _ = follow.moved(from: Self.place(600), to: short, by: .person)
        #expect(!follow.showsLatest(at: short), "within the slack the reader is at the bottom")
        let rested = follow.settled(at: short)
        #expect(
            rested == .bottom && follow.isFollowing,
            "the list scrolls the last points to the newest line")
    }

    @Test func aCatchUpThatLandsShortAndNeverRestsGoesTheRestOfTheWay() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        let measured = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(867, content: 1100), by: .nobody)
        #expect(measured == .bottom, "rows measured before it lands ask for the new bottom")
        let landed = follow.moved(
            from: Self.place(867, content: 1100), to: Self.place(907, content: 1100), by: .nobody)
        #expect(landed == .bottom, "it stopped at the first target, 60 pt short, with no rest")
        let arrived = follow.moved(
            from: Self.place(907, content: 1100), to: Self.place(967, content: 1100), by: .nobody)
        #expect(arrived == .stay && follow.isFollowing)
    }

    @Test func aCatchUpsAnimationRestartingFromItsStartIsTheListsOwnMove() {
        var follow = LinesFollow()
        let grew = follow.moved(
            from: Self.place(0, content: 114), to: Self.place(0, content: 202), by: .nobody)
        #expect(grew == .bottom)
        let target = Self.place(54, content: 187)
        let landed = follow.moved(from: Self.place(0, content: 202), to: target, by: .nobody)
        #expect(landed == .stay && follow.isFollowing)
        let restart = follow.moved(from: target, to: Self.place(0, content: 187), by: .nobody)
        #expect(
            restart == .stay && follow.isFollowing,
            "the animation starts over from where the scroll began, before its phase is reported")
        _ = follow.moved(
            from: Self.place(0, content: 187), to: Self.place(69, content: 209), by: .list)
        let rested = follow.settled(at: Self.place(69, content: 209))
        #expect(rested == .bottom, "rows measured on the way, so it goes the last 7 pt")
    }

    @Test func aScrollThatNeverCameThenAWheelNotchUpStopsFollowing() {
        var follow = LinesFollow()
        let asked = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(asked == .bottom, "the list asks to scroll to the new line")
        follow.went(.top)
        let notch = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(827, content: 1040), by: .person)
        #expect(
            notch == .stay && !follow.isFollowing, "the scroll never came, and the notch up wins")
    }

    @Test func aWheelNotchUpDuringTheListsOwnScrollStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        follow.went(.top)
        let notch = follow.moved(from: Self.place(500), to: Self.place(460), by: .person)
        #expect(notch == .stay && !follow.isFollowing, "the reader wins over the list's own scroll")
        let rested = follow.settled(at: Self.place(460))
        #expect(rested == .hold, "nothing pulls the reader back down")
    }

    @Test func aJumpAsksForNothingUntilItLands() {
        var follow = LinesFollow()
        let top = Self.place(0, content: 120_000)
        follow.went(.top)
        _ = follow.moved(from: Self.place(119_867, content: 120_000), to: top, by: .person)
        _ = follow.jump(at: top)
        let measured = follow.moved(from: top, to: Self.place(0, content: 128_000), by: .nobody)
        #expect(
            measured == .stay, "before the jump has moved, its own request is still on its way")
        let short = Self.place(120_000, content: 128_000)
        let step = follow.moved(from: Self.place(0, content: 128_000), to: short, by: .nobody)
        #expect(
            step == .stay && follow.isFollowing, "a step of the jump short of the end asks nothing")
        let landed = Self.place(127_867, content: 128_000)
        let end = follow.moved(from: short, to: landed, by: .nobody)
        #expect(end == .stay && follow.isFollowing)
        let line = follow.moved(
            from: landed, to: Self.place(127_867, content: 128_040), by: .nobody)
        #expect(line == .bottom, "once landed, the next line is followed")
    }

    @Test func aJumpThatLandsShortAndNeverRestsStillFollowsTheNextLine() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(0), by: .person)
        _ = follow.jump(at: Self.place(0))
        let short = Self.place(867 - 26)
        let landed = follow.moved(from: Self.place(0), to: short, by: .nobody)
        #expect(landed == .stay && follow.isFollowing, "26 pt short, with no rest to report")
        let line = follow.moved(
            from: short, to: Self.place(short.offset, content: 1040), by: .nobody)
        #expect(line == .end, "the next line sends the jump's own target again")
        let arrived = follow.moved(
            from: Self.place(short.offset, content: 1040), to: Self.place(907, content: 1040),
            by: .nobody)
        #expect(arrived == .stay && follow.isFollowing)
        let next = follow.moved(
            from: Self.place(907, content: 1040), to: Self.place(907, content: 1080), by: .nobody)
        #expect(next == .bottom, "once at the end, lines are followed by a point again")
    }

    @Test func aNotchUpDuringTheListsScrollStopsFollowingThoughTheScrollEndsAtTheBottom() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        follow.went(.top)
        _ = follow.moved(from: Self.place(500), to: Self.place(460), by: .person)
        #expect(!follow.isFollowing)
        _ = follow.moved(from: Self.place(460), to: Self.bottom, by: .list)
        let rested = follow.settled(at: Self.bottom)
        #expect(
            rested == .hold && !follow.isFollowing && !follow.showsLatest(at: Self.bottom),
            "the person's last move was up, so the list stays put and Latest stays hidden")
        let line = Self.place(867, content: 1040)
        let grew = follow.moved(from: Self.bottom, to: line, by: .nobody)
        #expect(grew == .stay && follow.showsLatest(at: line), "the next line is one press away")
    }

    @Test func latestPressedAtTheBottomAsksNothingAndTheNextLineIsFollowed() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        follow.went(.top)
        _ = follow.moved(from: Self.place(500), to: Self.place(460), by: .person)
        _ = follow.moved(from: Self.place(460), to: Self.bottom, by: .list)
        #expect(
            !follow.isFollowing && !follow.showsLatest(at: Self.bottom),
            "the person's scroll has not ended, and at the bottom Latest stays hidden")
        let jumped = follow.jump(at: Self.bottom)
        #expect(jumped == .stay && follow.isFollowing, "a press there has nothing to move")
        let line = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(line == .bottom, "the next line is followed")
    }

    @Test func aJumpThatStopsShortGoesTheRestOfTheWayAtRest() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(0), by: .person)
        _ = follow.jump(at: Self.place(0))
        _ = follow.moved(from: Self.place(0), to: Self.place(690), by: .nobody)
        let rested = follow.settled(at: Self.place(690))
        #expect(rested == .bottom, "at rest, the list scrolls the last 177 pt")
    }

    @Test func rowsMeasuredShorterAboveDuringTheListsScrollKeepFollowing() {
        for mover in [LinesFollow.Mover.list, .nobody] {
            var follow = LinesFollow()
            _ = follow.jump(at: Self.place(500))
            let shifted = follow.moved(
                from: Self.place(500), to: Self.place(480, content: 980), by: mover)
            #expect(
                shifted == .stay && follow.isFollowing,
                "the offset moved with the rows, not the reader")
        }
    }

    @Test func latestPressedWhereverItShowsAsksForAScroll() {
        var shown = 0
        for content: CGFloat in [1000, 1020] {
            for offset in stride(from: content - 150, through: content - 133, by: 0.25) {
                let here = Self.place(offset, content: content)
                var follow = LinesFollow()
                follow.went(.top)
                _ = follow.marked(.scroller, at: here)
                if follow.showsLatest(at: here) {
                    shown += 1
                    #expect(
                        follow.jump(at: here) == .end,
                        "Latest shows \(here.bottom - offset) pt short, so its press must scroll")
                }
            }
        }
        #expect(shown > 0, "Latest shows near the bottom once following is off")
    }

    @Test func linesShorterThanThePanelAreAlwaysAtTheBottom() {
        var follow = LinesFollow()
        let short = LinesFollow.Place(offset: 0, content: 60, visible: 133)
        let grew = follow.moved(
            from: short, to: LinesFollow.Place(offset: 0, content: 90, visible: 133), by: .nobody)
        #expect(grew == .stay && follow.isFollowing)
    }

    static func tall(_ offset: CGFloat, content: CGFloat) -> LinesFollow.Place {
        LinesFollow.Place(offset: offset, content: content, visible: 133)
    }

    static func catchUpAfterAScrollDown() -> LinesFollow {
        var follow = LinesFollow()
        follow.went(.bottom)
        _ = follow.moved(
            from: tall(1300, content: 1552), to: tall(1416, content: 1552), by: .person)
        #expect(follow.settled(at: tall(1416, content: 1552)) == .bottom)
        _ = follow.moved(
            from: tall(1416, content: 1552), to: tall(1416, content: 1575), by: .nobody)
        _ = follow.moved(
            from: tall(1416, content: 1575), to: tall(1419, content: 1575), by: .nobody)
        return follow
    }

    @Test func rowsAboveMeasuredAgainInTwoStepsDuringACatchUpKeepItFollowing() {
        var follow = Self.catchUpAfterAScrollDown()
        let shrank = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1419, content: 1552), by: .nobody)
        #expect(shrank == .stay)
        let shifted = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1396, content: 1552), by: .nobody)
        #expect(follow.isFollowing, "the offset moved with the rows above, the reader did not")
        #expect(shifted == .bottom, "the catch-up goes on to the bottom")
        let grew = follow.moved(
            from: Self.tall(1396, content: 1552), to: Self.tall(1396, content: 1583), by: .nobody)
        #expect(grew == .bottom)
        _ = follow.moved(
            from: Self.tall(1396, content: 1583), to: Self.tall(1396, content: 1585), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1396, content: 1585), to: Self.tall(1419, content: 1585), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1419, content: 1585), to: Self.tall(1419, content: 1552), by: .nobody)
        let again = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1394, content: 1552), by: .nobody)
        #expect(
            follow.isFollowing && again == .bottom,
            "33 pt from the bottom before the rows were measured, 25 pt after: no further")
    }

    @Test func rowsMeasuredAgainTwiceBeforeTheOffsetMovesKeepItFollowing() {
        var follow = Self.catchUpAfterAScrollDown()
        _ = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1419, content: 1565), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1419, content: 1565), to: Self.tall(1419, content: 1552), by: .nobody)
        let shifted = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1396, content: 1552), by: .nobody)
        #expect(
            follow.isFollowing && shifted == .bottom, "two shrinks of 10 and 13, one shift of 23")
    }

    @Test func anOffsetThatFollowsTheRowsInTwoStepsKeepsItFollowing() {
        var follow = Self.catchUpAfterAScrollDown()
        _ = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1419, content: 1552), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1409, content: 1552), by: .nobody)
        let rest = follow.moved(
            from: Self.tall(1409, content: 1552), to: Self.tall(1396, content: 1552), by: .nobody)
        #expect(follow.isFollowing && rest == .bottom, "a shrink of 23, shifts of 10 and 13")
    }

    static func shrunkDuringACatchUp() -> LinesFollow {
        var follow = catchUpAfterAScrollDown()
        _ = follow.moved(
            from: tall(1419, content: 1575), to: tall(1419, content: 1552), by: .nobody)
        return follow
    }

    @Test func aShiftThatComesWithANewLineKeepsItFollowing() {
        var follow = Self.shrunkDuringACatchUp()
        let shifted = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1396, content: 1583), by: .nobody)
        #expect(
            follow.isFollowing && shifted == .bottom,
            "the rows shrank 23 pt, then the offset fell 23 as a new line arrived")
    }

    @Test func aShiftThatComesWithASmallRegrowKeepsItFollowing() {
        var follow = Self.shrunkDuringACatchUp()
        let shifted = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1396, content: 1554), by: .nobody)
        #expect(
            follow.isFollowing && shifted == .bottom,
            "the rows shrank 23 pt, then the offset fell 23 as another row grew 2")
    }

    @Test func aShiftSplitAcrossTheShrinkAndTheNextUpdateKeepsItFollowing() {
        var follow = Self.catchUpAfterAScrollDown()
        _ = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1409, content: 1552), by: .nobody)
        let rest = follow.moved(
            from: Self.tall(1409, content: 1552), to: Self.tall(1396, content: 1552), by: .nobody)
        #expect(
            follow.isFollowing && rest == .bottom,
            "a shrink of 23 with a shift of 10 in one update, then the other 13")
    }

    @Test func aShiftAfterTheVisibleHeightChangedKeepsItFollowing() {
        var follow = Self.shrunkDuringACatchUp()
        let wider = LinesFollow.Place(offset: 1419, content: 1552, visible: 140)
        _ = follow.moved(from: Self.tall(1419, content: 1552), to: wider, by: .nobody)
        let shifted = follow.moved(
            from: wider, to: LinesFollow.Place(offset: 1396, content: 1552, visible: 140),
            by: .nobody)
        #expect(
            follow.isFollowing && shifted == .bottom,
            "the panel grew 7 pt between the rows' shrink and the offset's shift")
    }

    @Test func aMoveWithNoMarkerAwayFromTheBottomIsHeldWhileNotFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        _ = follow.settled(at: Self.place(600))
        _ = follow.moved(
            from: Self.place(600), to: Self.place(600, content: 977), by: .nobody)
        let up = follow.moved(
            from: Self.place(600, content: 977), to: Self.place(590, content: 977), by: .nobody)
        #expect(
            up == .hold && !follow.isFollowing,
            "the position is set to where the move left it, so the next size change keeps it")
    }

    @Test func aScrollAtTheBottomKeepsLatestHiddenAndFollowsWhenItEnds() {
        var follow = LinesFollow()
        follow.went(.bottom)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        #expect(follow.marked(.phase, at: Self.bottom) == .stay)
        #expect(!follow.isFollowing && !follow.showsLatest(at: Self.bottom))
        #expect(follow.settled(at: Self.bottom) == .stay, "the live scroll has not ended")
        let ended = follow.liveEnded(at: Self.bottom)
        #expect(ended == .stay && follow.isFollowing, "a notch down at the bottom moves nothing")
    }

    @Test func aLiveScrollWhoseEndNeverComesShowsLatestOnceALineArrives() {
        var follow = LinesFollow()
        _ = follow.marked(.live, at: Self.bottom)
        _ = follow.settled(at: Self.bottom)
        let line = Self.place(867, content: 1040)
        let grew = follow.moved(from: Self.bottom, to: line, by: .nobody)
        #expect(grew == .stay && follow.showsLatest(at: line), "the new line is one press away")
        #expect(follow.jump(at: line) == .end && follow.isFollowing)
        let next = follow.moved(from: line, to: Self.place(907, content: 1040), by: .nobody)
        #expect(next == .stay && follow.isFollowing)
        let rested = follow.settled(at: Self.place(907, content: 1040))
        #expect(rested == .stay && follow.isFollowing, "Latest ends the scroll that never ended")
    }

    static func catchingUp() -> LinesFollow {
        var follow = LinesFollow()
        let asked = follow.moved(
            from: tall(1444, content: 1577), to: tall(1444, content: 1650), by: .nobody)
        #expect(asked == .bottom, "a new line at the bottom starts a catch-up")
        return follow
    }

    @Test func aShiftBiggerThanTheShrinkItReportedKeepsACatchUpFollowing() {
        var follow = Self.catchingUp()
        _ = follow.moved(
            from: Self.tall(1444, content: 1650), to: Self.tall(1444, content: 1577), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1444, content: 1577), to: Self.tall(1371, content: 1577), by: .nobody)
        let merged = follow.moved(
            from: Self.tall(1444, content: 1576), to: Self.tall(1369, content: 1576), by: .nobody)
        #expect(
            follow.isFollowing && merged == .bottom,
            "the rows shrank 73 pt, then one report fell 75 from a place it never reported")
    }

    @Test func aNewLineInTheSameReportAsARemeasureKeepsACatchUpFollowing() {
        var follow = Self.catchingUp()
        _ = follow.moved(
            from: Self.tall(1444, content: 1650), to: Self.tall(1480, content: 1650), by: .nobody)
        let merged = follow.moved(
            from: Self.tall(1480, content: 1650), to: Self.tall(1454, content: 1664), by: .nobody)
        #expect(
            follow.isFollowing && merged == .bottom,
            "rows above shrank 26 pt as a 40 pt line came, so the list grew 14 and fell 26")
    }

    @Test func aShiftThatComesBeforeTheRestOfItsShrinkKeepsACatchUpFollowing() {
        var follow = Self.catchingUp()
        _ = follow.moved(
            from: Self.tall(1444, content: 1650), to: Self.tall(1444, content: 1640), by: .nobody)
        let shifted = follow.moved(
            from: Self.tall(1444, content: 1640), to: Self.tall(1418, content: 1640), by: .nobody)
        let rest = follow.moved(
            from: Self.tall(1418, content: 1640), to: Self.tall(1418, content: 1624), by: .nobody)
        #expect(
            follow.isFollowing && shifted == .bottom && rest == .bottom,
            "a shrink of 26 reported as 10, then the whole shift, then the other 16")
    }

    @Test func aStepBackOfLatestsOwnScrollKeepsItFollowing() {
        var follow = LinesFollow()
        let top = Self.tall(0, content: 2000)
        follow.went(.top)
        _ = follow.moved(from: Self.tall(1867, content: 2000), to: top, by: .person)
        #expect(follow.jump(at: top) == .end)
        _ = follow.moved(from: top, to: Self.tall(1200, content: 2000), by: .list)
        let back = follow.moved(
            from: Self.tall(1200, content: 2000), to: Self.tall(1177.5, content: 2000), by: .list)
        #expect(
            follow.isFollowing && back == .stay,
            "Latest's own scroll stepped back 22.5 pt as rows on its way were measured")
    }

    @Test func aPersonsScrollUpDuringARemeasureStillStopsFollowing() {
        var follow = Self.catchingUp()
        _ = follow.moved(
            from: Self.tall(1444, content: 1650), to: Self.tall(1444, content: 1577), by: .nobody)
        follow.went(.top)
        let up = follow.moved(
            from: Self.tall(1444, content: 1577), to: Self.tall(1404, content: 1577), by: .person)
        #expect(up == .stay && !follow.isFollowing, "a wheel notch reports a person's phase")
        let measured = follow.moved(
            from: Self.tall(1404, content: 1577), to: Self.tall(1404, content: 1650), by: .nobody)
        let rested = follow.settled(at: Self.tall(1404, content: 1650))
        #expect(
            measured == .stay && rested == .hold && !follow.isFollowing,
            "rows measured again below the reader pull nothing back down")
    }

    static func readingAbove(_ offset: CGFloat, content: CGFloat) -> LinesFollow {
        var follow = LinesFollow()
        let read = tall(offset, content: content)
        follow.went(.top)
        _ = follow.moved(from: tall(content - 133, content: content), to: read, by: .person)
        #expect(follow.settled(at: read) == .hold)
        return follow
    }

    @Test func aWheelNotchDuringLatestsJumpStopsFollowingThoughItsReportCarriesTheJump() {
        var follow = Self.readingAbove(30_000, content: 104_700)
        #expect(follow.jump(at: Self.tall(30_000, content: 104_700)) == .end)
        let flying = Self.tall(31_500, content: 104_700)
        _ = follow.moved(from: Self.tall(30_000, content: 104_700), to: flying, by: .list)
        follow.went(.top)
        let notch = follow.marked(.live, at: flying)
        let after = Self.tall(50_550, content: 104_700)
        let merged = follow.moved(from: flying, to: after, by: .person)
        let idle = follow.settled(at: after)
        #expect(notch == .stay && merged == .stay && idle == .stay)
        #expect(
            !follow.isFollowing,
            "the notch's live scroll began before its report, which still went down with the jump")
        let ended = follow.liveEnded(at: after)
        #expect(ended == .hold && !follow.isFollowing, "nothing takes the list on to the bottom")
    }

    @Test func aKnobDragWhosePhaseGoesIdleWhileHeldLeavesTheListWhereTheKnobPutsIt() {
        var follow = Self.readingAbove(31_000, content: 104_000)
        _ = follow.jump(at: Self.tall(31_000, content: 104_000))
        let flying = Self.tall(45_000, content: 104_000)
        _ = follow.moved(from: Self.tall(31_000, content: 104_000), to: flying, by: .list)
        follow.went(.top)
        let down = follow.marked(.live, at: flying)
        let interacting = follow.marked(.phase, at: flying)
        let idle = follow.settled(at: flying)
        #expect(down == .stay && interacting == .stay)
        #expect(
            idle == .stay && !follow.isFollowing,
            "the knob is still held, so its phase going idle asks nothing")
        var at = flying
        for step in 1...6 {
            let next = Self.tall(45_000 - CGFloat(step) * 1_000, content: 104_000)
            let drag = follow.moved(from: at, to: next, by: .nobody)
            #expect(
                drag == .stay && !follow.isFollowing, "each drag is the person's, with no phase")
            at = next
        }
        let up = follow.liveEnded(at: at)
        #expect(up == .hold && !follow.isFollowing, "let go, the list stays where the knob left it")
    }

    @Test func aScrollerSetDuringLatestsJumpStopsTheJumpWhereTheSetLeftTheList() {
        var follow = Self.readingAbove(31_200, content: 104_600)
        _ = follow.jump(at: Self.tall(31_200, content: 104_600))
        let flying = Self.tall(31_400, content: 104_600)
        _ = follow.moved(from: Self.tall(31_200, content: 104_600), to: flying, by: .list)
        let set = Self.tall(52_300, content: 104_600)
        follow.went(.bottom)
        let marked = follow.marked(.scroller, at: set)
        #expect(
            marked == .hold && !follow.isFollowing,
            "Accessibility's set stops the jump's animation where it left the list")
        let report = follow.moved(from: flying, to: set, by: .list)
        let rested = follow.settled(at: set)
        #expect(report == .stay && rested == .hold && !follow.isFollowing)
    }

    @Test func aScrollerSetDuringACatchUpStopsItsAnimationWhereTheSetLeftTheList() {
        for landed in [false, true] {
            var follow = LinesFollow()
            let grew = Self.tall(102_353, content: 102_534)
            let asked = follow.moved(
                from: Self.tall(102_353, content: 102_486), to: grew, by: .nobody)
            #expect(asked == .bottom)
            var here = Self.tall(102_375, content: 102_534)
            _ = follow.moved(from: grew, to: here, by: .nobody)
            if landed {
                let bottom = Self.tall(102_401, content: 102_534)
                _ = follow.moved(from: here, to: bottom, by: .nobody)
                here = bottom
            }
            let set = Self.tall(51_190, content: 102_534)
            follow.went(.top)
            let marked = follow.marked(.scroller, at: set)
            #expect(
                marked == .hold && !follow.isFollowing,
                "the catch-up's animation, still in flight, stops where the set left the list")
            let report = follow.moved(from: here, to: set, by: .nobody)
            #expect(report != .bottom && !follow.isFollowing)
            let back = follow.moved(
                from: set, to: Self.tall(102_401, content: 102_534), by: .nobody)
            #expect(
                back == .stay && !follow.isFollowing,
                "a move with no marker never turns following back on (landed \(landed))")
        }
    }

    @Test func aFollowingListThatAClampLeavesShortOfTheBottomGoesTheRestOfTheWay() {
        var follow = LinesFollow()
        let rested = follow.settled(at: Self.place(863))
        #expect(rested == .bottom, "at rest 4 pt short, the list asks for the bottom")
        let shrank = Self.place(863, content: 893)
        let measured = follow.moved(from: Self.place(863), to: shrank, by: .nobody)
        #expect(measured == .stay, "rows measured shorter put the bottom above the list")
        let clamped = Self.place(758, content: 893)
        let short = follow.moved(from: shrank, to: clamped, by: .nobody)
        #expect(
            short == .bottom && follow.isFollowing,
            "the scroll view clamped the list 2 pt above the new bottom, so it goes on")
        let arrived = follow.moved(from: clamped, to: Self.place(760, content: 893), by: .list)
        #expect(arrived == .stay && follow.isFollowing)
        var still = LinesFollow()
        let nudged = still.moved(from: Self.bottom, to: Self.place(865), by: .nobody)
        #expect(
            nudged == .bottom && still.isFollowing,
            "a move with no marker that leaves the list 2 pt up is the list's to finish")
    }

    @Test func aLoadedRemeasureCycleWithNobodyScrollingNeverStopsFollowing() {
        var follow = LinesFollow()
        let grew = Self.tall(1_444, content: 1_650)
        #expect(
            follow.moved(from: Self.tall(1_444, content: 1_577), to: grew, by: .nobody) == .bottom)
        var here = Self.tall(1_517, content: 1_650)
        let landed = follow.moved(from: grew, to: here, by: .nobody)
        #expect(landed == .stay && follow.isFollowing, "the catch-up reached the bottom")
        for bounce: CGFloat in [26, 73, 131, 40, 104, 55, 88, 31, 117, 62] {
            let shrank = Self.tall(here.offset, content: 1_650 - bounce)
            let shifted = Self.tall(here.offset - bounce - 12, content: 1_650 - bounce)
            let regrown = Self.tall(shifted.offset, content: 1_650)
            for (old, new) in [(here, shrank), (shrank, shifted), (shifted, regrown)] {
                let request = follow.moved(from: old, to: new, by: .nobody)
                #expect(
                    follow.isFollowing && request != .hold,
                    "rows measured again by \(bounce) pt before the rest are not a reader")
            }
            here = Self.tall(1_517, content: 1_650)
            _ = follow.moved(from: regrown, to: here, by: .list)
        }
        let short = Self.tall(1_480, content: 1_650)
        let rested = follow.settled(at: short)
        #expect(
            rested == .bottom && follow.isFollowing,
            "at rest short of the bottom, the list goes the rest of the way")
    }

    @Test func anUnmarkedMoveUpStopsFollowingWhileAnAssistiveToolIsOn() {
        var follow = LinesFollow()
        follow.assisted = true
        let up = follow.moved(from: Self.bottom, to: Self.place(800), by: .nobody)
        #expect(
            up == .hold && !follow.isFollowing,
            "a row scrolled into view above is the person's, though nothing marked it")
        let line = Self.place(800, content: 1040)
        let grew = follow.moved(from: Self.place(800), to: line, by: .nobody)
        let rested = follow.settled(at: line)
        #expect(
            grew == .stay && rested == .hold && follow.showsLatest(at: line),
            "the next line pulls nothing back")
    }

    @Test func anUnmarkedMoveUpDuringACatchUpStopsItWhileAnAssistiveToolIsOn() {
        var follow = LinesFollow()
        follow.assisted = true
        let grew = Self.place(867, content: 1040)
        #expect(follow.moved(from: Self.bottom, to: grew, by: .nobody) == .bottom)
        let up = follow.moved(from: grew, to: Self.place(800, content: 1040), by: .nobody)
        #expect(
            up == .hold && !follow.isFollowing, "the catch-up stops where the move left the list")
    }

    @Test func aShiftUpDuringLatestsFlightKeepsItFollowingWhileAnAssistiveToolIsOn() {
        var follow = Self.readingAbove(30_000, content: 104_700)
        follow.assisted = true
        #expect(follow.jump(at: Self.tall(30_000, content: 104_700)) == .end)
        let flying = Self.tall(31_500, content: 104_700)
        _ = follow.moved(from: Self.tall(30_000, content: 104_700), to: flying, by: .list)
        let shifted = follow.moved(
            from: flying, to: Self.tall(31_499, content: 104_700), by: .list)
        #expect(
            shifted != .hold && follow.isFollowing,
            "a 1 pt shift of the scroll view during the pin's flight is the list's own move")
    }

    @Test func aWheelNotchUpStopsFollowingBeforeTheScrollViewMoves() {
        var follow = LinesFollow()
        let notch = follow.heard(.wheel(.top), at: Self.bottom)
        #expect(notch == .hold && !follow.isFollowing && follow.showsLatest(at: Self.place(800)))
    }

    @Test func aWheelUpOnLinesShorterThanThePanelLeavesThemFollowing() {
        var follow = LinesFollow()
        let short = LinesFollow.Place(offset: 0, content: 90, visible: 133)
        let wheel = follow.heard(.wheel(.top), at: short)
        #expect(
            wheel == .stay && follow.isFollowing,
            "nothing above to scroll to, so the next line that overflows is still followed")
    }

    @Test func withAnAssistiveToolOnAShiftUpFromRowsMeasuredAgainStopsFollowing() {
        var follow = Self.catchingUp()
        follow.assisted = true
        _ = follow.moved(
            from: Self.tall(1444, content: 1650), to: Self.tall(1444, content: 1577), by: .nobody)
        let shifted = follow.moved(
            from: Self.tall(1444, content: 1577), to: Self.tall(1371, content: 1577), by: .nobody)
        #expect(
            shifted == .hold && !follow.isFollowing,
            "the cost: the list stops short, one press of Latest away, and is never pulled back")
    }

    @Test func withAnAssistiveToolOnRowsShrinkingAtTheBottomKeepFollowing() {
        var follow = LinesFollow()
        follow.assisted = true
        let shrunk = Self.place(847, content: 980)
        let request = follow.moved(from: Self.bottom, to: shrunk, by: .nobody)
        #expect(
            request != .hold && follow.isFollowing, "still at the bottom, nobody moved away")
    }

    @Test func latestsJumpThatLandsWhileThePhaseStaysAnimatingFollowsTheNextLine() {
        var follow = Self.readingAbove(30_000, content: 104_700)
        #expect(follow.jump(at: Self.tall(30_000, content: 104_700)) == .end)
        let flying = Self.tall(31_500, content: 104_700)
        _ = follow.moved(from: Self.tall(30_000, content: 104_700), to: flying, by: .list)
        let landed = Self.tall(104_567, content: 104_700)
        let end = follow.moved(from: flying, to: landed, by: .list)
        #expect(end == .stay && follow.isFollowing)
        let line = Self.tall(104_567, content: 104_740)
        let next = follow.moved(from: landed, to: line, by: .list)
        #expect(
            next == .bottom && follow.isFollowing,
            "the phase never left animating, and the next line is still caught up")
        let caught = Self.tall(104_607, content: 104_740)
        #expect(follow.moved(from: line, to: caught, by: .list) == .stay)
        let after = Self.tall(104_607, content: 104_780)
        #expect(
            follow.moved(from: caught, to: after, by: .list) == .bottom,
            "and so is every line after it")
    }

    @Test func aCatchUpCutShortWhileThePhaseStaysAnimatingIsAskedForAgain() {
        var follow = Self.catchingUp()
        let on = Self.tall(1_480, content: 1_650)
        let step = follow.moved(from: Self.tall(1_444, content: 1_650), to: on, by: .list)
        #expect(step == .stay, "a step on toward the bottom is the catch-up on its way")
        let shifted = Self.tall(1_454, content: 1_624)
        let cut = follow.moved(from: on, to: shifted, by: .list)
        #expect(
            cut == .bottom && follow.isFollowing,
            "rows above measured shorter moved the list up with no marker, so it asks again")
        let line = Self.tall(1_454, content: 1_664)
        let next = follow.moved(from: shifted, to: line, by: .list)
        #expect(
            next == .bottom && follow.isFollowing,
            "the catch-up asked again never moved, and the next line asks once more")
    }

    @Test func aMarkedMoveWhileThePhaseStaysAnimatingStillStopsFollowing() {
        for marker in [LinesFollow.Marker.scroller, .live] {
            var follow = LinesFollow()
            let line = Self.tall(1_517, content: 1_690)
            _ = follow.moved(from: Self.tall(1_517, content: 1_650), to: line, by: .list)
            let on = Self.tall(1_530, content: 1_690)
            _ = follow.moved(from: line, to: on, by: .list)
            let up = Self.tall(1_397, content: 1_690)
            follow.went(.top)
            let stop: LinesFollow.Scroll
            let report: LinesFollow.Scroll
            if marker == .live {
                _ = follow.marked(.live, at: on)
                report = follow.moved(from: on, to: up, by: .list)
                stop = follow.liveEnded(at: up)
            } else {
                stop = follow.marked(marker, at: up)
                report = follow.moved(from: on, to: up, by: .list)
            }
            let next = Self.tall(1_397, content: 1_730)
            let after = follow.moved(from: up, to: next, by: .list)
            #expect(
                stop == .hold && report == .stay && after == .stay,
                "the \(marker) move holds where it left the list, with the phase still animating")
            #expect(
                !follow.isFollowing && follow.showsLatest(at: next),
                "the next line pulls nothing back")
        }
    }

    @Test func aNotchUpInTheSameReportAsAFallbackShrinkBelowStillStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        #expect(follow.marked(.live, at: Self.bottom) == .stay)
        let shrunk = Self.place(827, content: 869)
        #expect(follow.moved(from: Self.bottom, to: shrunk, by: .person) == .stay)
        let regrown = Self.place(827)
        #expect(follow.moved(from: shrunk, to: regrown, by: .person) == .stay)
        let ended = follow.liveEnded(at: regrown)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: regrown),
            "the report read as at the bottom, but the person's last move was up")
    }

    @Test func aNotchUpThatAFallbackShrinkBelowClampsStillStopsFollowing() {
        for apart in [false, true] {
            var follow = LinesFollow()
            follow.went(.top)
            _ = follow.marked(.live, at: Self.bottom)
            let notch = Self.place(827)
            _ = follow.moved(from: Self.bottom, to: notch, by: .person)
            var here = notch
            if apart {
                let shrunk = Self.place(827, content: 869)
                _ = follow.moved(from: here, to: shrunk, by: .person)
                here = shrunk
            }
            let clamped = Self.place(736, content: 869)
            _ = follow.moved(from: here, to: clamped, by: .person)
            let regrown = Self.place(736)
            _ = follow.moved(from: clamped, to: regrown, by: .person)
            let ended = follow.liveEnded(at: regrown)
            #expect(
                ended == .hold && !follow.isFollowing,
                "the shrink put the list at the bottom, not the person (apart \(apart))")
        }
    }

    @Test func aWheelNotchUpWithAFallbackShrinkBelowStopsFollowingAtRest() {
        var follow = LinesFollow()
        follow.went(.top)
        let shrunk = Self.place(827, content: 869)
        _ = follow.moved(from: Self.bottom, to: shrunk, by: .person)
        let regrown = Self.place(827)
        _ = follow.moved(from: shrunk, to: regrown, by: .nobody)
        let rested = follow.settled(at: regrown)
        #expect(
            rested == .hold && !follow.isFollowing,
            "a notch with no live scroll ends at rest, and it was a move up")
    }

    @Test func aScrollerMoveUpWithinTheSlackStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.top)
        let up = Self.place(864)
        #expect(follow.marked(.scroller, at: up) == .hold && !follow.isFollowing)
        #expect(!follow.showsLatest(at: up), "within the slack Latest stays hidden")
    }

    @Test func aScrollThatReachesTheBottomThenGoesUpStopsFollowing() {
        var follow = LinesFollow()
        follow.went(.bottom)
        _ = follow.marked(.live, at: Self.place(500))
        _ = follow.moved(from: Self.place(500), to: Self.bottom, by: .person)
        follow.went(.top)
        let up = Self.place(827)
        _ = follow.moved(from: Self.bottom, to: up, by: .person)
        #expect(follow.liveEnded(at: up) == .hold && !follow.isFollowing)
    }

    @Test func rowsShiftingTheListAfterAScrollReachedTheBottomStillFollow() {
        var follow = LinesFollow()
        follow.went(.bottom)
        _ = follow.marked(.live, at: Self.place(500))
        _ = follow.moved(from: Self.place(500), to: Self.bottom, by: .person)
        let shifted = Self.place(840)
        _ = follow.moved(from: Self.bottom, to: shifted, by: .person)
        let line = Self.place(840, content: 1040)
        _ = follow.moved(from: shifted, to: line, by: .person)
        let ended = follow.liveEnded(at: line)
        #expect(
            ended == .bottom && follow.isFollowing,
            "the person brought the list to the bottom, and rows moved it after")
    }

    @Test func aGestureWithNoInputThatEndsAtTheBottomLeavesFollowingAsItWas() {
        var follow = LinesFollow()
        _ = follow.marked(.live, at: Self.bottom)
        let shifted = Self.place(841, content: 974)
        _ = follow.moved(from: Self.bottom, to: shifted, by: .person)
        _ = follow.moved(from: shifted, to: Self.bottom, by: .person)
        #expect(
            follow.liveEnded(at: Self.bottom) == .stay && follow.isFollowing,
            "fingers resting on the trackpad move nothing")
        follow.went(.top)
        let above = Self.place(600)
        _ = follow.moved(from: Self.bottom, to: above, by: .person)
        _ = follow.settled(at: above)
        #expect(!follow.isFollowing)
        _ = follow.marked(.live, at: above)
        let shrunk = Self.place(600, content: 736)
        _ = follow.moved(from: above, to: shrunk, by: .person)
        let ended = follow.liveEnded(at: shrunk)
        #expect(
            ended == .hold && !follow.isFollowing,
            "rows below measured shorter brought the bottom to the list, not the person")
    }

    @Test func aGestureWithNoInputThatEndsAwayFromTheBottomStopsFollowing() {
        var follow = LinesFollow()
        _ = follow.marked(.live, at: Self.bottom)
        let up = Self.place(600)
        _ = follow.moved(from: Self.bottom, to: up, by: .person)
        let ended = follow.liveEnded(at: up)
        #expect(
            ended == .hold && !follow.isFollowing && follow.showsLatest(at: up),
            "a scroll up the monitor missed is never pulled back down")
        var phased = LinesFollow()
        _ = phased.moved(from: Self.bottom, to: up, by: .person)
        #expect(phased.settled(at: up) == .hold && !phased.isFollowing)
    }

    @Test func aWayRecordedBeforeAGestureBeganIsNotReadForIt() {
        var follow = LinesFollow()
        follow.went(.top)
        follow.began()
        _ = follow.marked(.live, at: Self.bottom)
        let shifted = Self.place(841, content: 974)
        _ = follow.moved(from: Self.bottom, to: shifted, by: .person)
        _ = follow.moved(from: shifted, to: Self.bottom, by: .person)
        #expect(
            follow.liveEnded(at: Self.bottom) == .stay && follow.isFollowing,
            "a wheel over the header before the touch says nothing about it")
    }

    @Test func aTouchDuringACoastKeepsTheCoastsWay() {
        var follow = LinesFollow()
        follow.went(.top)
        let above = Self.place(600)
        _ = follow.marked(.live, at: Self.bottom)
        _ = follow.moved(from: Self.bottom, to: above, by: .person)
        follow.began()
        let ended = follow.liveEnded(at: above)
        #expect(ended == .hold && !follow.isFollowing, "the touch that stops a flick up")
        follow.went(.bottom)
        _ = follow.marked(.live, at: above)
        _ = follow.moved(from: above, to: Self.bottom, by: .person)
        follow.began()
        #expect(
            follow.liveEnded(at: Self.bottom) == .stay && follow.isFollowing,
            "the touch that ends a flick down to the bottom")
    }

    @Test func aTouchThatLiftsWithoutScrollingFollowsTheLinesThatCameDuringIt() {
        var follow = LinesFollow()
        follow.began()
        _ = follow.marked(.live, at: Self.bottom)
        _ = follow.marked(.phase, at: Self.bottom)
        let grown = Self.place(867, content: 1106)
        #expect(follow.moved(from: Self.bottom, to: grown, by: .person) == .stay)
        let ended = follow.liveEnded(at: grown)
        #expect(
            ended == .bottom && follow.isFollowing && !follow.showsLatest(at: grown),
            "fingers that began a gesture and lifted without moving the list leave it following")
        #expect(follow.settled(at: grown) == .bottom)
    }

    @Test func aTouchThatSettlesUnderTheJitterStillFollows() {
        var follow = LinesFollow()
        follow.began()
        _ = follow.marked(.live, at: Self.bottom)
        let nudged = Self.place(866, content: 1106)
        _ = follow.moved(from: Self.bottom, to: nudged, by: .person)
        #expect(
            follow.liveEnded(at: nudged) == .bottom && follow.isFollowing,
            "1 pt up as fingers settle is not a scroll up")
    }

    @Test func aTouchThatMovesTheListUpPastTheJitterStopsFollowing() {
        var follow = LinesFollow()
        follow.began()
        _ = follow.marked(.live, at: Self.bottom)
        let up = Self.place(860, content: 1106)
        _ = follow.moved(from: Self.bottom, to: up, by: .person)
        #expect(
            follow.liveEnded(at: up) == .hold && !follow.isFollowing && follow.showsLatest(at: up),
            "a move up no wheel mark named is still the person's")
    }

    @Test func aTouchOnAListThatWasNotFollowingLeavesItWhereItIs() {
        var follow = LinesFollow()
        let above = Self.place(600)
        _ = follow.moved(from: Self.bottom, to: above, by: .person)
        _ = follow.settled(at: above)
        follow.began()
        _ = follow.marked(.live, at: above)
        let grown = Self.place(600, content: 1106)
        _ = follow.moved(from: above, to: grown, by: .person)
        #expect(follow.liveEnded(at: grown) == .hold && !follow.isFollowing)
    }
}
