import AwaazTestSupport
import Testing

// ADR 0013 D218
@Suite struct TestClockCancelTests {
    final class Ending {
        var ended = false
    }

    @Test func aCancelJustBeforeASleeperRegistersStillEndsIt() async {
        let clock = TestClock(beforeRegistering: { withUnsafeCurrentTask { $0?.cancel() } })
        let ending = Ending()
        let task = Task {
            defer { ending.ended = true }
            try await clock.sleep(for: .seconds(1))
        }
        #expect(await eventually { clock.sleeping == 1 || ending.ended })
        let left = clock.pending
        clock.stop()
        #expect(left.isEmpty, "\(left)")
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }
}
