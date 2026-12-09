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
        let up = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        #expect(up == .stay && !follow.isFollowing)
        let grew = follow.moved(
            from: Self.place(600), to: Self.place(600, content: 1040), by: .nobody)
        let rested = follow.settled(at: Self.place(600, content: 1040))
        #expect(grew == .stay && rested == .hold, "nothing scrolls the person away")
        #expect(!follow.isFollowing)
    }

    @Test func aScrollByAccessibilityOrTheScrollerStopsFollowingAndHoldsThere() {
        var follow = LinesFollow()
        let moved = follow.moved(from: Self.bottom, to: Self.place(0), by: .nobody)
        #expect(moved == .hold && !follow.isFollowing)
        let again = follow.moved(from: Self.place(0), to: Self.place(300), by: .nobody)
        #expect(again == .hold && !follow.isFollowing, "each move of the reader's holds")
        let down = follow.moved(from: Self.place(300), to: Self.bottom, by: .nobody)
        #expect(down == .stay && follow.isFollowing, "back at the bottom the list follows")
    }

    @Test func aScrollerMoveDuringACatchUpIsHeldWhereTheListRests() {
        var follow = LinesFollow()
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom)
        let up = follow.moved(
            from: Self.place(880, content: 1040), to: Self.place(270, content: 1040), by: .nobody)
        #expect(up == .stay && !follow.isFollowing, "the catch-up is still under way")
        let rested = follow.settled(at: Self.place(270, content: 1040))
        #expect(rested == .hold, "at rest away from the bottom, the list is held where it is")
    }

    @Test func aMoveWithNoPhaseDuringTheListsOwnScrollIsNotHeldUntilItRests() {
        var follow = LinesFollow()
        #expect(follow.jump(at: Self.place(0)) == .end)
        let step = follow.moved(from: Self.place(0), to: Self.place(400), by: .nobody)
        #expect(step == .stay && follow.isFollowing)
        #expect(follow.settled(at: Self.bottom) == .stay)
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew == .bottom)
        let up = follow.moved(
            from: Self.place(880, content: 1040), to: Self.place(840, content: 1040), by: .nobody)
        #expect(up == .stay && !follow.isFollowing, "a step up of the list's own scroll")
        let next = follow.moved(
            from: Self.place(840, content: 1040), to: Self.place(800, content: 1040), by: .nobody)
        #expect(next == .stay, "the list's scroll is still under way, so it is not held")
        _ = follow.settled(at: Self.place(800, content: 1040))
        let reader = follow.moved(
            from: Self.place(800, content: 1040), to: Self.place(500, content: 1040), by: .nobody)
        #expect(reader == .hold, "once it rests, the reader's move is held")
    }

    @Test func aNudgeWithinTheSlackKeepsFollowing() {
        var follow = LinesFollow()
        let nudged = Self.place(867 - LinesFollow.slack)
        let nudge = follow.moved(from: Self.bottom, to: nudged, by: .person)
        #expect(nudge == .stay && follow.isFollowing)
        let grew = follow.moved(
            from: nudged, to: Self.place(nudged.offset, content: 1040), by: .nobody)
        #expect(grew == .bottom)
    }

    @Test func scrollingBackToTheBottomFollowsAgain() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        let back = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        #expect(back == .stay && follow.isFollowing)
    }

    @Test func theJumpFollowsAtOnceAndItsOwnMovesDoNotStopIt() {
        var follow = LinesFollow()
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
        _ = follow.moved(
            from: Self.place(907, content: 1040), to: Self.place(500, content: 1040), by: .nobody)
        #expect(!follow.isFollowing, "once at the bottom, a move up stops following again")
    }

    @Test func thePersonTakesOverAJump() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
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
        let up = follow.moved(from: Self.bottom, to: measured, by: .nobody)
        #expect(up == .hold && !follow.isFollowing, "the step up is the reader's, not a new line")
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
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        _ = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        let grew = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .person)
        #expect(
            grew == .stay && follow.isFollowing, "a line arriving is not the person scrolling up")
        let coasted = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(872, content: 1040), by: .person)
        #expect(coasted == .stay && follow.isFollowing)
        let rested = follow.settled(at: Self.place(872, content: 1040))
        #expect(
            rested == .bottom, "once the scroll comes to rest, the list goes on to the new line")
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
        _ = follow.moved(from: Self.place(600), to: short, by: .person)
        #expect(follow.isFollowing, "within the slack the reader is at the bottom")
        let rested = follow.settled(at: short)
        #expect(rested == .bottom, "the list scrolls the last points to the newest line")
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

    @Test func aMoveBackToTheScrollsStartOnceItIsUnderWayIsTheReaders() {
        var follow = LinesFollow()
        _ = follow.moved(
            from: Self.place(0, content: 114), to: Self.place(0, content: 202), by: .nobody)
        _ = follow.moved(
            from: Self.place(0, content: 202), to: Self.place(30, content: 202), by: .list)
        let up = follow.moved(
            from: Self.place(30, content: 202), to: Self.place(0, content: 202), by: .nobody)
        #expect(
            up == .stay && !follow.isFollowing, "the animation is under way, so it is the reader")
    }

    @Test func aScrollThatNeverCameThenAWheelNotchUpStopsFollowing() {
        var follow = LinesFollow()
        let asked = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(asked == .bottom, "the list asks to scroll to the new line")
        let notch = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(827, content: 1040), by: .nobody)
        #expect(
            notch == .stay && !follow.isFollowing, "the scroll never came, and the notch up wins")
    }

    @Test func aWheelNotchUpDuringTheListsOwnScrollStopsFollowing() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        let notch = follow.moved(from: Self.place(500), to: Self.place(460), by: .list)
        #expect(notch == .stay && !follow.isFollowing, "the reader wins over the list's own scroll")
        let rested = follow.settled(at: Self.place(460))
        #expect(rested == .hold, "nothing pulls the reader back down")
    }

    @Test func aJumpAsksForNothingUntilItLands() {
        var follow = LinesFollow()
        let top = Self.place(0, content: 120_000)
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

    @Test func aNotchUpDuringTheListsScrollThatStillEndsAtTheBottomFollowsAgain() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        _ = follow.moved(from: Self.place(500), to: Self.place(460), by: .list)
        #expect(!follow.isFollowing)
        _ = follow.moved(from: Self.place(460), to: Self.bottom, by: .list)
        let rested = follow.settled(at: Self.bottom)
        #expect(rested == .stay && follow.isFollowing, "at rest at the bottom, it follows")
    }

    @Test func latestPressedAtTheBottomAsksNothingAndTheNextLineIsFollowed() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        _ = follow.jump(at: Self.place(100))
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        _ = follow.moved(from: Self.place(500), to: Self.place(460), by: .list)
        _ = follow.moved(from: Self.place(460), to: Self.bottom, by: .list)
        #expect(!follow.isFollowing, "no rest was reported, so Latest shows at the bottom")
        let jumped = follow.jump(at: Self.bottom)
        #expect(jumped == .stay && follow.isFollowing, "a press there has nothing to move")
        let line = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(line == .bottom, "the next line is followed")
    }

    @Test func aJumpThatStopsShortGoesTheRestOfTheWayAtRest() {
        var follow = LinesFollow()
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

    @Test func latestShowsOnlyWhereItsScrollWouldMove() {
        #expect(
            LinesFollow.slack >= LinesFollow.least,
            "Latest shows only beyond the slack, so its scroll is at least the least one asked for")
        let near = stride(from: 850, through: 880, by: 0.5)
        let ends = near.map { Self.place($0) } + near.map { Self.place($0, content: 1020) }
        for start in [Self.place(500), Self.bottom] {
            for end in ends {
                for mover in [LinesFollow.Mover.person, .nobody] {
                    var follow = LinesFollow()
                    _ = follow.moved(from: Self.bottom, to: start, by: .person)
                    _ = follow.moved(from: start, to: end, by: mover)
                    #expect(
                        follow.isFollowing || !end.isFlush,
                        "Latest shows at \(end.offset) of \(end.bottom) only if its scroll moves")
                }
            }
        }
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

    static func catchUpAfterANudge() -> LinesFollow {
        var follow = LinesFollow()
        _ = follow.moved(
            from: tall(1419, content: 1552), to: tall(1416, content: 1552), by: .person)
        #expect(follow.settled(at: tall(1416, content: 1552)) == .bottom)
        _ = follow.moved(
            from: tall(1416, content: 1552), to: tall(1416, content: 1575), by: .nobody)
        _ = follow.moved(
            from: tall(1416, content: 1575), to: tall(1419, content: 1575), by: .nobody)
        return follow
    }

    @Test func rowsAboveMeasuredAgainInTwoStepsDuringACatchUpKeepItFollowing() {
        var follow = Self.catchUpAfterANudge()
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

    @Test func aRiseJustPastWhatTheRowsShrankStopsFollowing() {
        var follow = Self.catchUpAfterANudge()
        _ = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1419, content: 1552), by: .nobody)
        let up = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1394, content: 1552), by: .nobody)
        #expect(
            up == .stay && !follow.isFollowing,
            "the rows shrank 23 pt and the list rose 25: further from the bottom than before")
    }

    @Test func rowsMeasuredAgainTwiceBeforeTheOffsetMovesKeepItFollowing() {
        var follow = Self.catchUpAfterANudge()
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
        var follow = Self.catchUpAfterANudge()
        _ = follow.moved(
            from: Self.tall(1419, content: 1575), to: Self.tall(1419, content: 1552), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1419, content: 1552), to: Self.tall(1409, content: 1552), by: .nobody)
        let rest = follow.moved(
            from: Self.tall(1409, content: 1552), to: Self.tall(1396, content: 1552), by: .nobody)
        #expect(follow.isFollowing && rest == .bottom, "a shrink of 23, shifts of 10 and 13")
    }

    static func shrunkDuringACatchUp() -> LinesFollow {
        var follow = catchUpAfterANudge()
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
        var follow = Self.catchUpAfterANudge()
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

    static func longCatchUp() -> LinesFollow {
        var follow = LinesFollow()
        let asked = follow.moved(
            from: tall(1600, content: 1733), to: tall(1600, content: 2000), by: .nobody)
        #expect(asked == .bottom)
        return follow
    }

    @Test func aFrameThatMovesTheListDownSpendsWhatTheRowsShrank() {
        var follow = Self.longCatchUp()
        _ = follow.moved(
            from: Self.tall(1600, content: 2000), to: Self.tall(1600, content: 1977), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1600, content: 1977), to: Self.tall(1640, content: 1977), by: .nobody)
        let up = follow.moved(
            from: Self.tall(1640, content: 1977), to: Self.tall(1620, content: 1977), by: .nobody)
        #expect(
            up == .stay && !follow.isFollowing,
            "the rows shrank 23 pt, a frame moved the list down 40, then the knob went up 20")
    }

    static func shrankAndGrewBackThreeTimes() -> LinesFollow {
        var follow = longCatchUp()
        let heights: [CGFloat] = [2000, 1977, 2010, 1980, 2020, 1995]
        for (old, new) in zip(heights, heights.dropFirst()) {
            _ = follow.moved(
                from: tall(1600, content: old), to: tall(1600, content: new), by: .nobody)
        }
        return follow
    }

    @Test func rowsThatShrinkAndGrowBackKeepOnlyTheLastShrink() {
        var follow = Self.shrankAndGrewBackThreeTimes()
        let up = follow.moved(
            from: Self.tall(1600, content: 1995), to: Self.tall(1530, content: 1995), by: .nobody)
        #expect(
            up == .stay && !follow.isFollowing,
            "shrinks of 23, 30 and 25, each grown back but the last, then the knob went up 70")
    }

    @Test func aKnobDragAfterRowsShrankAndGrewBackStopsFollowing() {
        var follow = Self.shrankAndGrewBackThreeTimes()
        _ = follow.moved(
            from: Self.tall(1600, content: 1995), to: Self.tall(1700, content: 1995), by: .nobody)
        let up = follow.moved(
            from: Self.tall(1700, content: 1995), to: Self.tall(1630, content: 1995), by: .nobody)
        #expect(
            up == .stay && !follow.isFollowing,
            "shrinks of 23, 30 and 25 grown back, a frame down to 1700, then the knob went up 70")
    }

    @Test func aLatestPressStartsWithNothingBanked() {
        var follow = Self.longCatchUp()
        _ = follow.moved(
            from: Self.tall(1600, content: 2000), to: Self.tall(1600, content: 1977), by: .nobody)
        #expect(follow.jump(at: Self.tall(1600, content: 1977)) == .end)
        _ = follow.moved(
            from: Self.tall(1600, content: 1977), to: Self.tall(1580, content: 1977), by: .nobody)
        #expect(
            !follow.isFollowing,
            "the rows shrank 23 pt before Latest was pressed, then the knob went up 20")
    }

    @Test func aCatchUpThatReachesTheBottomLeavesNothingBanked() {
        var follow = Self.longCatchUp()
        _ = follow.moved(
            from: Self.tall(1600, content: 2000), to: Self.tall(1600, content: 1733), by: .nobody)
        _ = follow.moved(
            from: Self.tall(1600, content: 1733), to: Self.tall(1600, content: 1733), by: .nobody)
        let shorter = LinesFollow.Place(offset: 1600, content: 1733, visible: 120)
        #expect(
            follow.moved(from: Self.tall(1600, content: 1733), to: shorter, by: .nobody) == .bottom)
        _ = follow.moved(
            from: shorter, to: LinesFollow.Place(offset: 1580, content: 1733, visible: 120),
            by: .nobody)
        #expect(
            !follow.isFollowing,
            "the rows shrank the list to the bottom, the panel got shorter, then the knob went up 20"
        )
    }

    @Test func aScrollerMoveAtRestRightAfterRowsShrinkIsTheReaders() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        _ = follow.settled(at: Self.place(600))
        _ = follow.moved(
            from: Self.place(600), to: Self.place(600, content: 977), by: .nobody)
        let up = follow.moved(
            from: Self.place(600, content: 977), to: Self.place(590, content: 977), by: .nobody)
        #expect(
            up == .hold && !follow.isFollowing,
            "with no scroll of the list's own under way, only the reader moves the list")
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
}
