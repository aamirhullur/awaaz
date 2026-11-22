import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

// ADR 0012 D49
@Suite struct CrashSafetyTests {
    // ADR 0011 D334
    @Test func brandColorsResolveOffTheMainThread() async {
        let colors: [SwiftUI.Color] = await MainActor.run {
            [
                Brand.Color.background, Brand.Color.accent, Brand.Color.textPrimary,
                Brand.Color.missed, Brand.Color.page, Brand.Window.onboardingControl,
            ]
        }
        let resolved = await Task.detached {
            colors.compactMap { color -> CGFloat? in
                let dark = NSAppearance(named: .darkAqua)!
                var alpha: CGFloat?
                dark.performAsCurrentDrawingAppearance {
                    alpha = NSColor(color).usingColorSpace(.sRGB)?.alphaComponent
                }
                return alpha
            }
        }.value
        #expect(resolved.count == colors.count)
    }

    @Test func aPointInsideAnOwnWindowIsCovered() {
        let frames = [CGRect(x: 50, y: 100, width: 400, height: 300)]
        #expect(OwnWindows.cover(CGPoint(x: 60, y: 610), frames: frames, primaryHeight: 1000))
        #expect(OwnWindows.cover(CGPoint(x: 449, y: 899), frames: frames, primaryHeight: 1000))
        #expect(!OwnWindows.cover(CGPoint(x: 60, y: 110), frames: frames, primaryHeight: 1000))
        #expect(!OwnWindows.cover(CGPoint(x: 460, y: 700), frames: frames, primaryHeight: 1000))
        #expect(!OwnWindows.cover(CGPoint(x: 60, y: 610), frames: [], primaryHeight: 1000))
    }

    // ADR 0012 D50
    static let report = """
        {"app_name":"Awaaz","bug_type":"309","bundleID":"com.razah.awaaz"}
        {"exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP"},"faultingThread":1,\
        "usedImages":[{"name":"libdispatch.dylib"},{"name":"Awaaz"}],\
        "threads":[{"frames":[{"imageIndex":1,"symbol":"main"}]},{"frames":[\
        {"imageIndex":0,"symbol":"_dispatch_assert_queue_fail"},\
        {"imageIndex":1,"symbol":"closure #1 in static Brand.Color.dynamic(light:dark:)",\
        "sourceFile":"Brand.swift","sourceLine":43},\
        {"imageIndex":1,"symbol":"AccessibilityLandingFinder.field(at:in:)"}]}]}
        """

    @Test func aReportReadsAsItsSignalAndAwaazsFrame() {
        #expect(
            CrashNotice.cause(ofReport: Self.report, executable: "Awaaz")
                == "SIGTRAP in Brand.Color.dynamic(light:dark:) (Brand.swift:43).")
    }

    // ADR 0012 D51
    @Test func aReportWithNoFrameOfTheAppsSaysOnlyTheSignal() {
        #expect(CrashNotice.cause(ofReport: Self.report, executable: "Awaaz Dev") == "SIGTRAP.")
    }

    @Test func anUnreadableReportSaysNothing() {
        #expect(CrashNotice.cause(ofReport: "not a report", executable: "Awaaz") == nil)
        #expect(CrashNotice.cause(ofReport: "{}\nnot json", executable: "Awaaz") == nil)
    }

    @Test(arguments: [
        (
            "closure #1 in static Brand.Color.dynamic(light:dark:)",
            "Brand.Color.dynamic(light:dark:)"
        ),
        ("specialized closure #2 in PreviewView.content.getter", "PreviewView.content.getter"),
        ("partial apply for closure #1 in TakeCoordinator.land(in:)", "TakeCoordinator.land(in:)"),
        ("HangWatchdog.run()", "HangWatchdog.run()"),
    ])
    func aSymbolReadsWithoutItsWrapping(symbol: String, readable: String) {
        #expect(CrashNotice.readable(symbol) == readable)
    }

    @Test func theNoticeSaysWhatCrashedAndHowOften() {
        #expect(
            CrashNotice.body(count: 1, reason: "signal 5 (SIGTRAP)", cause: "SIGTRAP in X.y().")
                == "SIGTRAP in X.y(). The report is in Console, under Crash Reports.")
        #expect(
            CrashNotice.body(count: 2, reason: "signal 5 (SIGTRAP)", cause: nil)
                == "It crashed 2 times. Last: It ended with signal 5 (SIGTRAP). The report is in Console, under Crash Reports."
        )
    }
}

@MainActor
@Suite struct CrashNoticeTests {
    private let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"

    @Test func aCrashIsToldOnceAndAnOldOneNever() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 2_000_000)
        let entries: [[String: Any]] = [
            ["at": now.timeIntervalSince1970 - 3600, "reason": "signal 11 (SIGSEGV)"],
            ["at": now.timeIntervalSince1970 - 5, "reason": "signal 5 (SIGTRAP)"],
        ]
        defaults.set(entries, forKey: CrashNotice.recordKey)
        #expect(
            CrashNotice.recorded(in: defaults).map(\.reason) == [
                "signal 11 (SIGSEGV)", "signal 5 (SIGTRAP)",
            ])
        let untold = try #require(CrashNotice.untold(in: defaults, now: now))
        #expect(untold.latest.reason == "signal 5 (SIGTRAP)")
        #expect(untold.count == 1, "the hour old crash is no news")
        #expect(CrashNotice.untold(in: defaults, now: now) == nil, "told once")
    }

    @Test func onlyOldCrashesTellNothing() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 2_000_000)
        defaults.set(
            [["at": now.timeIntervalSince1970 - 3600, "reason": "exit status 1"]],
            forKey: CrashNotice.recordKey)
        #expect(CrashNotice.untold(in: defaults, now: now) == nil)
    }
}
