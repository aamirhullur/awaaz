import AwaazTestSupport
import Testing

// ADR 0013 D221
@Suite struct TestClockStopTests {
    final class Ending {
        var ended = false
    }

    @Test func aSleepStartedAfterStopEndsAtOnce() async {
        let clock = TestClock()
        clock.stop()
        let ending = Ending()
        let task = Task {
            defer { ending.ended = true }
            try await clock.sleep(for: .seconds(1))
        }
        #expect(await eventually { clock.sleeping == 1 || ending.ended })
        let left = clock.pending
        task.cancel()
        #expect(left.isEmpty, "a sleep started on a stopped clock was left waiting: \(left)")
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }
}
