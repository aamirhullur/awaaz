import Darwin
import Foundation
import Testing
import os

@testable import AwaazRelaunch

// ADR 0013 D214
@Suite struct RelaunchWatchTests {
    // ADR 0013 D107
    private let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func history() throws -> RelaunchHistory {
        RelaunchHistory(defaults: try #require(UserDefaults(suiteName: suite)))
    }

    private func removeSuite() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func crashes() throws -> CrashRecord {
        CrashRecord(defaults: try #require(UserDefaults(suiteName: suite)))
    }

    private func watch(
        _ ending: Ending?, after seconds: TimeInterval = 0, history: RelaunchHistory,
        opens: Bool = true, alerts: Alerts = Alerts()
    ) throws -> (verdict: Verdict, relaunched: Bool) {
        let relaunches = Relaunches()
        let verdict = RelaunchWatch(
            name: "Awaaz Test",
            waitForEnd: { ending },
            now: { start.addingTimeInterval(seconds) },
            history: history,
            crashes: try crashes(),
            relaunch: {
                relaunches.count += 1
                return opens
            },
            alert: { alerts.shown.append($0) },
            logger: Logger(subsystem: "com.razah.awaaz.tests", category: "watchdog")
        ).run()
        return (verdict, relaunches.count == 1)
    }

    private final class Relaunches {
        var count = 0
    }

    private final class Alerts {
        var shown: [String] = []
    }

    // ADR 0010 D84
    @Test func aCleanExitStaysClosed() throws {
        defer { removeSuite() }
        let history = try history()
        let result = try watch(.exited(0), history: history)
        #expect(result == (.leave, false))
        #expect(history.load().isEmpty)
    }

    // ADR 0010 D85
    @Test(arguments: [SIGTERM, SIGINT, SIGHUP])
    func aStopSignalStaysClosed(signal: Int32) throws {
        defer { removeSuite() }
        let history = try history()
        #expect(try watch(.signaled(signal), history: history) == (.leave, false))
        #expect(history.load().isEmpty)
    }

    // ADR 0010 D86
    @Test(arguments: [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGKILL])
    func aCrashRelaunches(signal: Int32) throws {
        defer { removeSuite() }
        let history = try history()
        #expect(try watch(.signaled(signal), after: 5, history: history) == (.relaunch, true))
        #expect(history.load() == [start.addingTimeInterval(5)])
    }

    @Test func aFailedExitRelaunches() throws {
        defer { removeSuite() }
        #expect(try watch(.exited(1), history: try history()) == (.relaunch, true))
    }

    // ADR 0010 D87
    @Test func anUnreadableEndingStaysClosed() throws {
        defer { removeSuite() }
        let history = try history()
        #expect(try watch(nil, history: history) == (.leave, false))
        #expect(history.load().isEmpty)
    }

    @Test func theFourthCrashInTwoMinutesStaysClosed() throws {
        defer { removeSuite() }
        let history = try history()
        for seconds in [0.0, 10, 20] {
            let result = try watch(.signaled(SIGSEGV), after: seconds, history: history)
            #expect(result == (.relaunch, true))
        }
        #expect(try watch(.signaled(SIGSEGV), after: 30, history: history) == (.giveUp, false))
        #expect(history.load().count == 3)
    }

    @Test func relaunchesOlderThanTwoMinutesNoLongerCount() throws {
        defer { removeSuite() }
        let history = try history()
        for seconds in [0.0, 10, 20] {
            _ = try watch(.signaled(SIGABRT), after: seconds, history: history)
        }
        #expect(try watch(.signaled(SIGABRT), after: 120, history: history) == (.relaunch, true))
        #expect(history.load() == [10.0, 20, 120].map { start.addingTimeInterval($0) })
    }

    // ADR 0010 D88
    @Test func aCleanExitLeavesTheGuardAsItWas() throws {
        defer { removeSuite() }
        let history = try history()
        _ = try watch(.signaled(SIGSEGV), history: history)
        _ = try watch(.exited(0), after: 5, history: history)
        #expect(history.load() == [start])
    }

    // ADR 0010 D89
    @Test func everyCrashIsRecordedAndNothingElse() throws {
        defer { removeSuite() }
        let history = try history()
        _ = try watch(.exited(0), history: history)
        _ = try watch(.signaled(SIGTERM), after: 1, history: history)
        for seconds in [2.0, 3, 4, 5] {
            _ = try watch(.signaled(SIGTRAP), after: seconds, history: history)
        }
        let recorded = try crashes().load()
        #expect(recorded.map(\.at) == [2.0, 3, 4, 5].map { start.addingTimeInterval($0) })
        #expect(recorded.allSatisfy { $0.reason == "signal 5 (SIGTRAP)" })
    }

    @Test func theRecordKeepsTheNewestTwenty() throws {
        defer { removeSuite() }
        let record = try crashes()
        for second in 0..<25 {
            record.append(at: start.addingTimeInterval(Double(second)), reason: "exit status 1")
        }
        #expect(record.load().count == CrashRecord.limit)
        #expect(record.load().first?.at == start.addingTimeInterval(5))
    }

    // ADR 0010 D90
    @Test func aFailedRelaunchAlerts() throws {
        defer { removeSuite() }
        let alerts = Alerts()
        let result = try watch(
            .signaled(SIGTRAP), history: try history(), opens: false, alerts: alerts)
        #expect(result == (.relaunch, true))
        #expect(alerts.shown == [RelaunchWatch.couldNotReopen("Awaaz Test")])
    }

    @Test func aCrashLoopAlerts() throws {
        defer { removeSuite() }
        let history = try history()
        let alerts = Alerts()
        for seconds in [0.0, 10, 20, 30] {
            _ = try watch(.signaled(SIGSEGV), after: seconds, history: history, alerts: alerts)
        }
        #expect(alerts.shown == [RelaunchWatch.crashLoop("Awaaz Test")])
    }

    @Test func aRelaunchThatWorksShowsNothing() throws {
        defer { removeSuite() }
        let alerts = Alerts()
        _ = try watch(.signaled(SIGBUS), history: try history(), alerts: alerts)
        #expect(alerts.shown.isEmpty)
    }

    @Test func relaunchTimesAfterNowAreIgnored() {
        let later = start.addingTimeInterval(60)
        #expect(RelaunchPolicy.recent([later, later, later], at: start).isEmpty)
        let verdict = RelaunchPolicy.verdict(
            for: .signaled(SIGSEGV), after: [later, later, later], at: start)
        #expect(verdict == .relaunch)
    }

    // ADR 0010 D91
    @Test func aWaitStatusReadsAsTheEnding() {
        #expect(Ending(waitStatus: 11) == .signaled(SIGSEGV))
        #expect(Ending(waitStatus: 6) == .signaled(SIGABRT))
        #expect(Ending(waitStatus: 15) == .signaled(SIGTERM))
        #expect(Ending(waitStatus: 1792) == .exited(7))
        #expect(Ending(waitStatus: 0) == .exited(0))
    }

    @Test func theLogNamesTheSignalOrTheStatus() {
        #expect(Ending.signaled(SIGSEGV).description == "signal 11 (SIGSEGV)")
        #expect(Ending.signaled(SIGABRT).description == "signal 6 (SIGABRT)")
        #expect(Ending.exited(1).description == "exit status 1")
    }
}
