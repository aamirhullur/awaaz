import AwaazTestSupport
import Synchronization
import Testing

@testable import AwaazParakeet

@Suite struct LoadRetryTests {
    private struct Failed: Error {}

    /// A load that fails while the Mac is busy is tried again after each wait, and the attempt
    /// that works is the result.
    @Test func aFailedLoadIsTriedAgainAfterEachWait() async throws {
        let clock = TestClock()
        let attempts = Atomic<Int>(0)
        let retry = LoadRetry(waits: [.seconds(10), .seconds(30)])
        let load = Task {
            try await retry.run(on: clock) {
                let attempt = attempts.add(1, ordering: .relaxed).newValue
                if attempt < 3 { throw Failed() }
                return attempt
            }
        }
        try #require(await clock.run(budget: .zero) { clock.sleeping == 1 })
        #expect(attempts.load(ordering: .relaxed) == 1)
        await clock.advance(by: .seconds(9))
        #expect(attempts.load(ordering: .relaxed) == 1)
        await clock.advance(by: .seconds(1))
        try #require(await clock.run(budget: .zero) { clock.sleeping == 1 })
        #expect(attempts.load(ordering: .relaxed) == 2)
        await clock.advance(by: .seconds(30))
        #expect(try await load.value == 3)
    }

    /// Once the waits run out, the last failure is thrown.
    @Test func theLastFailureIsThrownWhenTheWaitsRunOut() async throws {
        let clock = TestClock()
        let attempts = Atomic<Int>(0)
        let retry = LoadRetry(waits: [.seconds(10)])
        let load = Task {
            try await retry.run(on: clock) {
                attempts.add(1, ordering: .relaxed)
                throw Failed()
            }
        }
        try #require(
            await clock.run(budget: .seconds(10)) { attempts.load(ordering: .relaxed) == 2 })
        await #expect(throws: Failed.self) { try await load.value }
    }

    /// A cancelled load is not tried again.
    @Test func aCancelledLoadIsNotTriedAgain() async {
        let attempts = Atomic<Int>(0)
        await #expect(throws: CancellationError.self) {
            try await LoadRetry(waits: [.seconds(10)]).run(on: TestClock()) {
                attempts.add(1, ordering: .relaxed)
                throw CancellationError()
            }
        }
        #expect(attempts.load(ordering: .relaxed) == 1)
    }
}
