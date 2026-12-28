import Darwin
import Foundation
import Testing

@testable import AwaazTestSupport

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
        #expect(
            child.report.hasPrefix("the child was stopped past its deadline"), "\(child.report)")
    }

    @Test func pausesUntilTheDeadlineStopsIt() {
        guard ProcessInfo.processInfo.environment[Self.childKey] != nil else { return }
        // ADR 0013 D405
        alarm(120)
        pause()
    }

    // ADR 0014 D95
    @Test(.timeLimit(.minutes(1))) func aFilterThatMatchesNoTestCountsAsFailed() async throws {
        let child = try await TestingHelper.run(
            filter: "noTestHasThisName", adding: [:], within: .seconds(45))
        #expect(!child.ranATest, "\(child.report)")
        #expect(!child.succeeded)
        #expect(!child.timedOut)
        #expect(child.report.contains("having run no test"), "\(child.report)")
    }

    // ADR 0013 D397
    @Test(.timeLimit(.minutes(1))) func anExitTestRunsItsBody() async {
        await #expect(processExitsWith: .exitCode(7)) { _exit(7) }
    }

    // ADR 0014 D95
    @Test func aCleanExitThatRanNoTestIsNotASuccess() {
        func outcome(_ summary: String) -> TestingHelper.Outcome {
            TestingHelper.Outcome(exited: true, status: 0, errors: summary, timedOut: false)
        }
        let ran = outcome("Test run with 1 test in 1 suite passed after 0.012 seconds.\n")
        let none = outcome("Test run with 0 tests in 0 suites passed after 0.001 seconds.\n")
        #expect(ran.ranATest)
        #expect(ran.succeeded, "\(ran.report)")
        #expect(!none.ranATest)
        #expect(!none.succeeded, "\(none.report)")
        #expect(none.report == "the child exited 0, having run no test: \(none.errors)")
    }
}
