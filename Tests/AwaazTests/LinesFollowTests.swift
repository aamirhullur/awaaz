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
        #expect(grew, "the list scrolls to the new line")
        let step = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(880, content: 1040), by: .list)
        let arrived = follow.moved(
            from: Self.place(880, content: 1040), to: Self.place(907, content: 1040), by: .nobody)
        #expect(!step && !arrived)
        #expect(follow.isFollowing)
    }

    @Test func scrollingUpStopsFollowingAndNewLinesLeaveThePlaceAlone() {
        var follow = LinesFollow()
        let up = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        #expect(!up && !follow.isFollowing)
        let grew = follow.moved(
            from: Self.place(600), to: Self.place(600, content: 1040), by: .nobody)
        let rested = follow.settled(at: Self.place(600, content: 1040))
        #expect(!grew && !rested, "nothing scrolls the person away")
        #expect(!follow.isFollowing)
    }

    @Test func aScrollByAccessibilityOrTheScrollerStopsFollowing() {
        var follow = LinesFollow()
        let moved = follow.moved(from: Self.bottom, to: Self.place(0), by: .nobody)
        #expect(!moved && !follow.isFollowing)
    }

    @Test func aNudgeWithinTheSlackKeepsFollowing() {
        var follow = LinesFollow()
        let nudged = Self.place(867 - LinesFollow.slack)
        let nudge = follow.moved(from: Self.bottom, to: nudged, by: .person)
        #expect(!nudge && follow.isFollowing)
        let grew = follow.moved(
            from: nudged, to: Self.place(nudged.offset, content: 1040), by: .nobody)
        #expect(grew)
    }

    @Test func scrollingBackToTheBottomFollowsAgain() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        let back = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        #expect(!back && follow.isFollowing)
    }

    @Test func theJumpFollowsAtOnceAndItsOwnMovesDoNotStopIt() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        follow.jump()
        #expect(follow.isFollowing)
        _ = follow.moved(from: Self.place(100), to: Self.place(400), by: .nobody)
        #expect(follow.isFollowing, "a step of the jump is not the person scrolling")
        let midJump = follow.moved(
            from: Self.place(400), to: Self.place(500, content: 1040), by: .list)
        #expect(!midJump)
        let rested = follow.settled(at: Self.place(867, content: 1040))
        #expect(rested, "a line came mid-jump, so it scrolls on to it")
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
        follow.jump()
        _ = follow.moved(from: Self.place(300), to: Self.place(200), by: .person)
        #expect(!follow.isFollowing)
        let rested = follow.settled(at: Self.place(200))
        #expect(!rested)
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
        #expect(!up && !follow.isFollowing, "the step up is the reader's, not a new line")
        let rested = follow.settled(at: measured)
        #expect(!rested, "nothing pulls the reader back down")
    }

    @Test func aRowMeasuredWhileCatchingUpIsCaughtUpToo() {
        var follow = LinesFollow()
        let grew = follow.moved(from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(grew)
        let measured = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(907, content: 1060), by: .nobody)
        #expect(measured, "the list goes on to the new bottom")
        #expect(follow.isFollowing)
    }

    @Test func aLineThatArrivesAsThePersonScrollsBackDownIsFollowed() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(600), by: .person)
        _ = follow.moved(from: Self.place(600), to: Self.bottom, by: .person)
        let grew = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .person)
        #expect(!grew && follow.isFollowing, "a line arriving is not the person scrolling up")
        let coasted = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(872, content: 1040), by: .person)
        #expect(!coasted && follow.isFollowing)
        let rested = follow.settled(at: Self.place(872, content: 1040))
        #expect(rested, "once the scroll comes to rest, the list goes on to the new line")
    }

    @Test func noScrollIsAskedForThatWouldNotMove() {
        var follow = LinesFollow()
        let flush = Self.place(867 - LinesFollow.least / 2)
        let rested = follow.settled(at: flush)
        #expect(!rested, "already at the bottom")
        let grew = follow.moved(
            from: flush, to: Self.place(flush.offset, content: 1000 + LinesFollow.least),
            by: .nobody)
        #expect(grew, "a row that grows by a point is scrolled to")
    }

    @Test func aScrollThatRestsJustShortOfTheBottomGoesTheRestOfTheWay() {
        var follow = LinesFollow()
        let short = Self.place(867 - LinesFollow.slack)
        _ = follow.moved(from: Self.place(600), to: short, by: .person)
        #expect(follow.isFollowing, "within the slack the reader is at the bottom")
        let rested = follow.settled(at: short)
        #expect(rested, "the list scrolls the last points to the newest line")
    }

    @Test func aScrollThatNeverCameThenAWheelNotchUpStopsFollowing() {
        var follow = LinesFollow()
        let asked = follow.moved(
            from: Self.bottom, to: Self.place(867, content: 1040), by: .nobody)
        #expect(asked, "the list asks to scroll to the new line")
        let notch = follow.moved(
            from: Self.place(867, content: 1040), to: Self.place(827, content: 1040), by: .nobody)
        #expect(!notch && !follow.isFollowing, "the scroll never came, and the notch up wins")
    }

    @Test func aWheelNotchUpDuringTheListsOwnScrollStopsFollowing() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(100), by: .person)
        follow.jump()
        _ = follow.moved(from: Self.place(100), to: Self.place(500), by: .list)
        let notch = follow.moved(from: Self.place(500), to: Self.place(460), by: .list)
        #expect(!notch && !follow.isFollowing, "the reader wins over the list's own scroll")
        let rested = follow.settled(at: Self.place(460))
        #expect(!rested, "nothing pulls the reader back down")
    }

    @Test func aJumpAsksForNothingUntilItLands() {
        var follow = LinesFollow()
        let top = Self.place(0, content: 120_000)
        _ = follow.moved(from: Self.place(119_867, content: 120_000), to: top, by: .person)
        follow.jump()
        let measured = follow.moved(from: top, to: Self.place(0, content: 128_000), by: .nobody)
        #expect(!measured, "rows built mid-jump leave the jump's own target alone")
        let short = Self.place(120_000, content: 128_000)
        let step = follow.moved(from: Self.place(0, content: 128_000), to: short, by: .nobody)
        #expect(!step && follow.isFollowing, "a step of the jump short of the end asks nothing")
        let landed = Self.place(127_867, content: 128_000)
        let end = follow.moved(from: short, to: landed, by: .nobody)
        #expect(!end && follow.isFollowing)
        let line = follow.moved(
            from: landed, to: Self.place(127_867, content: 128_040), by: .nobody)
        #expect(line, "once landed, the next line is followed")
    }

    @Test func aJumpThatStopsShortGoesTheRestOfTheWayAtRest() {
        var follow = LinesFollow()
        _ = follow.moved(from: Self.bottom, to: Self.place(0), by: .person)
        follow.jump()
        _ = follow.moved(from: Self.place(0), to: Self.place(690), by: .nobody)
        let rested = follow.settled(at: Self.place(690))
        #expect(rested, "at rest, the list scrolls the last 177 pt")
    }

    @Test func rowsMeasuredShorterAboveDuringTheListsScrollKeepFollowing() {
        for mover in [LinesFollow.Mover.list, .nobody] {
            var follow = LinesFollow()
            follow.jump()
            let shifted = follow.moved(
                from: Self.place(500), to: Self.place(480, content: 980), by: mover)
            #expect(
                !shifted && follow.isFollowing, "the offset moved with the rows, not the reader")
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
        #expect(!grew && follow.isFollowing)
    }
}
