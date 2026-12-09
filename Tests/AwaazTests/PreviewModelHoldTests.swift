import AwaazTestSupport
import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D340
@Suite struct PreviewModelHoldTests {
    // ADR 0013 D408
    static func lateClock() -> TestClock { TestClock(wakesLate: true) }

    @Test func aSecondCopiedRestartsTheHoldAndAnnouncesAgain() async throws {
        let clock = Self.lateClock()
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
        // ADR 0013 D411
        #expect(clock.woken == 0, "the first hold was cancelled and the second has time left")
        #expect(preview.phase == .copied)
        #expect(announced == ["Copied", "Copied"])

        await clock.advance(by: hold)
        #expect(await eventually { preview.phase == .idle })
    }

    @Test func aNoticeHoldWakesOnceWhileThePointerIsAway() async {
        let clock = Self.lateClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        let notice = PreviewNotice.removed
        preview.phase = .notice(notice)
        #expect(await eventually { clock.sleeping == 1 })
        #expect(
            clock.deadlines == [clock.now.advanced(by: notice.hold)],
            "the hold sleeps once, for the whole hold")
        await clock.advance(by: notice.hold)
        #expect(await eventually { preview.phase == .idle })
        #expect(clock.woken == 1)
    }

    @Test func aNoticeWaitsWhileThePointerIsOnTheCard() async {
        let clock = Self.lateClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        let notice = PreviewNotice.removed
        preview.phase = .notice(notice)
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: notice.hold / 2)
        preview.isPointerOnCard = true
        await clock.advance(by: .seconds(10))
        // ADR 0013 D411
        #expect(clock.woken == 0, "the pointer paused the hold before it ran out")
        #expect(preview.phase == .notice(notice))
        preview.isPointerOnCard = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: notice.hold / 2 - .milliseconds(1))
        #expect(clock.woken == 0, "the rest of the hold has a millisecond left")
        #expect(preview.phase == .notice(notice))
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { preview.phase == .idle })
    }

    @Test func aNoticeShownUnderThePointerWaitsForItToGo() async {
        let clock = Self.lateClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        let notice = PreviewNotice.removed
        preview.isPointerOnCard = true
        preview.phase = .notice(notice)
        await clock.advance(by: .seconds(10))
        // ADR 0013 D411
        #expect(
            clock.sleeping == 0 && clock.woken == 0,
            "no hold runs while the pointer is on the card: \(clock.pending)")
        #expect(preview.phase == .notice(notice))
        preview.isPointerOnCard = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: notice.hold)
        #expect(await eventually { preview.phase == .idle })
    }

    // ADR 0011 D341
    @Test func aMissGoesBackToCarrying() async throws {
        let clock = Self.lateClock()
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
        #expect(await eventually { preview.phase == .carrying })
        #expect(preview.carryStartedAt == restarted, "the ring runs on from the miss")
    }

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

    @Test func theCardStandsAsideOffDone() {
        let card = CGRect(x: 0, y: 0, width: 480, height: 100)
        let done = CGRect(x: 400, y: 5, width: 60, height: 22)
        #expect(PreviewModel.standsAside(pointer: CGPoint(x: 100, y: 50), card: card, done: done))
        #expect(!PreviewModel.standsAside(pointer: CGPoint(x: 420, y: 10), card: card, done: done))
        #expect(!PreviewModel.standsAside(pointer: CGPoint(x: 600, y: 50), card: card, done: done))
    }

    // ADR 0011 D392
    @Test(arguments: [
        (true, false, Brand.Timing.dispatchHold), (true, true, Brand.Timing.insertedHold),
        (false, false, Brand.Timing.insertedHold),
    ])
    func insertedHoldsShorterOnlyWhenTheCardFlies(
        hasTarget: Bool, reduceMotion: Bool, hold: Duration
    ) async {
        let clock = Self.lateClock()
        defer { clock.stop() }
        let preview = PreviewModel(clock: clock)
        preview.reduceMotion = { reduceMotion }
        preview.dispatchTarget = hasTarget ? CGPoint(x: 100, y: 100) : nil
        preview.phase = .inserted
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: hold - .milliseconds(1))
        #expect(preview.phase == .inserted)
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { preview.phase == .idle })
    }
}
