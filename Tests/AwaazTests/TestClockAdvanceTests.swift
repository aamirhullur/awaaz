import AwaazTestSupport
import Testing

// ADR 0013 D219
@Suite struct TestClockAdvanceTests {
    @Test func aSleepStartedAsAnAdvanceEndsIsNotLeftWaiting() async {
        let clock = TestClock(afterLastWake: { clock, target in
            Task.immediate { try? await clock.sleep(until: target) }
        })
        await clock.advance(by: .seconds(1))
        let left = clock.pending
        clock.stop()
        #expect(left.isEmpty, "a sleep due by the advance's target was left waiting: \(left)")
    }
}
