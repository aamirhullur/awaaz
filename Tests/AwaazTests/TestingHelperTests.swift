import AwaazTestSupport
import Darwin
import Foundation
import Testing

@Suite nonisolated struct TestingHelperTests {
    static let childKey = "AWAAZ_TESTING_HELPER_PAUSE"

    // ADR 0012 D70
    @Test(.timeLimit(.minutes(1))) func aChildPastItsDeadlineIsStoppedAndCountsAsFailed()
        async throws
    {
        guard ProcessInfo.processInfo.environment[Self.childKey] == nil else { return }
        let child = try await TestingHelper.run(
            filter: "pausesUntilTheDeadlineStopsIt", adding: [Self.childKey: "1"],
            within: .seconds(1))
        #expect(child.timedOut, "\(child.report)")
        #expect(!child.succeeded)
        #expect(child.report.hasPrefix("the child was stopped past its deadline"), "\(child.report)")
    }

    @Test func pausesUntilTheDeadlineStopsIt() {
        guard ProcessInfo.processInfo.environment[Self.childKey] != nil else { return }
        // a backstop, so a broken deadline leaves no paused child behind
        alarm(120)
        pause()
    }

    // ADR 0014 D95
    @Test(.timeLimit(.minutes(1))) func aFilterThatMatchesNoTestCountsAsFailed() async throws {
        let child = try await TestingHelper.run(filter: "noTestHasThisName", adding: [:])
        #expect(!child.ranATest, "\(child.report)")
        #expect(!child.succeeded)
        #expect(!child.timedOut)
        #expect(child.report.contains("having run no test"), "\(child.report)")
    }
}
