import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

/// A held outcome set again while it is up starts its hold over and is said again.
@Suite struct PreviewModelHoldTests {
    @Test func aSecondCopiedRestartsTheHoldAndAnnouncesAgain() async throws {
        let clock = TestClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        var announced: [String] = []
        preview.announce = { announced.append($0) }
        let hold = try #require(PreviewPhase.copied.hold)

        preview.showAlone(.copied)
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: hold - .milliseconds(100))
        preview.showAlone(.copied)
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .milliseconds(200))
        #expect(preview.phase == .copied)
        #expect(announced == ["Copied", "Copied"])

        await clock.advance(by: hold)
        #expect(preview.phase == .idle)
    }

    /// A miss says so for a moment and goes back to carrying, not away: the take is still
    /// carried, and the ring starts full again with the carrier's clock.
    @Test func aMissGoesBackToCarrying() async throws {
        let clock = TestClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        preview.phase = .carrying
        let started = try #require(preview.carryStartedAt)
        try await Task.sleep(for: .milliseconds(5))
        preview.phase = .carryMissed
        #expect(preview.caption == PreviewPhase.carryMissedCaption)
        let restarted = try #require(preview.carryStartedAt)
        #expect(restarted > started)
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: PreviewPhase.carryMissedHold)
        #expect(preview.phase == .carrying)
        #expect(preview.carryStartedAt == restarted, "the ring runs on from the miss")
    }

    /// Done runs only on its frame and only while a take is carried.
    @Test func doneRunsOnlyOnItsFrameWhileCarrying() {
        let preview = PreviewModel()
        var done = 0
        preview.carryDone = { done += 1 }
        preview.carryDoneFrame = CGRect(x: 400, y: 100, width: 50, height: 22)
        #expect(!preview.tapCarryDone(at: CGPoint(x: 410, y: 110)), "nothing is carried")
        preview.phase = .carrying
        #expect(!preview.tapCarryDone(at: CGPoint(x: 10, y: 110)))
        #expect(preview.tapCarryDone(at: CGPoint(x: 410, y: 110)))
        #expect(done == 1)
    }

    /// The card stands aside for the pointer on it, except on Done.
    @Test func theCardStandsAsideOffDone() {
        let card = CGRect(x: 0, y: 0, width: 480, height: 100)
        let done = CGRect(x: 400, y: 5, width: 60, height: 22)
        #expect(PreviewModel.standsAside(pointer: CGPoint(x: 100, y: 50), card: card, done: done))
        #expect(!PreviewModel.standsAside(pointer: CGPoint(x: 420, y: 10), card: card, done: done))
        #expect(!PreviewModel.standsAside(pointer: CGPoint(x: 600, y: 50), card: card, done: done))
    }
}
