import AwaazTestSupport
import Synchronization
import Testing

// ADR 0013 D218
@Suite struct TestClockCancelTests {
    final class Ending {
        var ended = false
    }

    nonisolated final class Hook: Sendable {
        private let count = Mutex(0)

        var runs: Int { count.withLock { $0 } }

        func run() {
            count.withLock { $0 += 1 }
        }
    }

    @Test func aCancelJustBeforeASleeperRegistersStillEndsIt() async {
        let hook = Hook()
        let clock = TestClock(beforeRegistering: {
            hook.run()
            withUnsafeCurrentTask { $0?.cancel() }
        })
        let ending = Ending()
        let task = Task {
            defer { ending.ended = true }
            try await clock.sleep(until: clock.now.advanced(by: .seconds(1)))
        }
        #expect(await eventually { clock.sleeping == 1 || ending.ended })
        let left = clock.pending
        clock.stop()
        #expect(hook.runs == 1, "the cancel is made by the hook, between the checks")
        #expect(left.isEmpty, "\(left)")
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
    }

    @Test func aSleepCancelledBeforeItStartsNeverReachesTheHook() async {
        let hook = Hook()
        let clock = TestClock(beforeRegistering: { hook.run() })
        defer { clock.stop() }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(until: clock.now.advanced(by: .seconds(1)))
        }
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(hook.runs == 0, "the hook runs only after the sleep's own check for a cancel")
    }
}
