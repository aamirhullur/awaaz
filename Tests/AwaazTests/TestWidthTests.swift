import Foundation
import Testing
import os

// ADR 0013 D395
nonisolated enum TestWidth {
    static let asked = ProcessInfo.processInfo.environment["AWAAZ_TEST_WIDTH"].flatMap { Int($0) }
}

// ADR 0013 D395
@Suite(.enabled(if: TestWidth.asked != nil)) nonisolated struct TestWidthTests {
    static let running = OSAllocatedUnfairLock(initialState: (now: 0, peak: 0))

    // ADR 0013 D395
    @Test(arguments: 0..<128)
    func noMoreTestsRunAtOnceThanVerifyAsks(probe: Int) async throws {
        let width = try #require(TestWidth.asked)
        Self.running.withLock { state in
            state.now += 1
            state.peak = max(state.peak, state.now)
        }
        defer { Self.running.withLock { $0.now -= 1 } }
        for _ in 0..<20_000 where Self.running.withLock({ $0.peak }) <= width {
            await Task.yield()
        }
        let peak = Self.running.withLock { $0.peak }
        #expect(
            peak <= width,
            "\(peak) of these tests ran at once, but script/verify.py asked for at most \(width): the toolchain no longer honors SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH (ADR 0013 D395)"
        )
    }
}
