import AwaazTestSupport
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
}
