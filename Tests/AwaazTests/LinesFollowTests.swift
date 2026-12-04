import CoreGraphics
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

    @Test func linesShorterThanThePanelAreAlwaysAtTheBottom() {
        var follow = LinesFollow()
        let short = LinesFollow.Place(offset: 0, content: 60, visible: 133)
        let grew = follow.moved(
            from: short, to: LinesFollow.Place(offset: 0, content: 90, visible: 133), by: .nobody)
        #expect(!grew && follow.isFollowing)
    }
}
