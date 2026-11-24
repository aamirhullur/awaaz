import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite struct DayTrackerTests {
    let rows = (0..<4).map { index in
        HistoryRow(
            TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: TimeInterval(-index * 86_400)),
                durationMs: 1000, rawText: "take \(index)", finalText: "Take \(index).",
                mode: .dictate, appBundleID: "com.apple.mail", appName: "Mail"))
    }

    @Test func theListLeadsWithTheTopVisibleRow() {
        var tracker = DayTracker()
        #expect(tracker.row(rows[2].id, isVisible: true, in: rows) == rows[2])
        #expect(tracker.row(rows[1].id, isVisible: true, in: rows) == rows[1])
        #expect(tracker.row(rows[1].id, isVisible: false, in: rows) == rows[2])
    }

    @Test func rowsAHeaderScrollBringsIntoViewNeverLead() {
        var tracker = DayTracker()
        tracker.headerScrolled()
        #expect(tracker.row(rows[0].id, isVisible: true, in: rows) == nil)
        #expect(tracker.row(rows[3].id, isVisible: true, in: rows) == nil)
        #expect(tracker.row(rows[0].id, isVisible: false, in: rows) == nil)
    }

    @Test func theJumpsOwnScrollKeepsTheHeadersDay() {
        var tracker = DayTracker()
        tracker.headerScrolled()
        _ = tracker.row(rows[1].id, isVisible: true, in: rows)
        #expect(tracker.listScrolled(in: rows) == nil)
        tracker.jumpSettled()
        #expect(tracker.row(rows[0].id, isVisible: true, in: rows) == nil)
    }

    @Test func aScrollAfterTheJumpSettlesTakesTheLeadBack() {
        var tracker = DayTracker()
        tracker.headerScrolled()
        _ = tracker.row(rows[1].id, isVisible: true, in: rows)
        _ = tracker.row(rows[2].id, isVisible: true, in: rows)
        tracker.jumpSettled()
        #expect(tracker.listScrolled(in: rows) == rows[1])
        #expect(tracker.row(rows[0].id, isVisible: true, in: rows) == rows[0])
    }

    @Test func aScrollWhileTheListLeadsLeavesTheDayToItsRows() {
        var tracker = DayTracker()
        _ = tracker.row(rows[1].id, isVisible: true, in: rows)
        #expect(tracker.listScrolled(in: rows) == nil)
        tracker.jumpSettled()
        #expect(tracker.row(rows[2].id, isVisible: true, in: rows) == rows[1])
    }

    @Test func aScrollWithNoRowInViewLeadsNowhere() {
        var tracker = DayTracker()
        tracker.headerScrolled()
        tracker.jumpSettled()
        #expect(tracker.listScrolled(in: rows) == nil)
    }
}
