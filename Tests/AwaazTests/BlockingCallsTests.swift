import Foundation
import Testing

/// Every call in the app that blocks a thread, reviewed. A blocked main thread is a frozen app,
/// and a wait inside a cancellation or termination handler can never finish (2026-10-02: Awaaz
/// froze for good when a cancel's handler waited for the microphone thread). So a new wait,
/// sleep or synchronous dispatch fails this test until it is reviewed and listed here with why
/// it can never run on the main thread or inside a handler.
/// Off the main actor, as every scan of the sources: one takes many seconds in a debug build on
/// a loaded Mac, and every main actor test beside it would wait that long.
@Suite nonisolated struct BlockingCallsTests {
    /// File, relative to Sources, and how many blocking calls it may hold, with the reason.
    static let reviewed: [String: (count: Int, why: String)] = [
        "AwaazAudio/DeviceInput.swift": (
            3,
            "stop waits for the consumer thread's last buffer and is never called on the main "
                + "thread or in a handler; the consumer and watcher threads wait for their own work"
        ),
        "AwaazStore/KeychainKeyCustody.swift": (
            1, "keychain retries back off while the store opens, off the main actor"
        ),
        "Awaaz/Reliability/HangWatchdog.swift": (
            3,
            "the watchdog's own thread, outside Swift concurrency: its sleep, sample and footprint"
        ),
        "Awaaz/App/AwaazApp.swift": (
            1, "the freeze drill, Dev only, blocks the main thread on purpose"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            3,
            "the relaunch helper's own process, with no main thread or handler to keep free: it "
                + "waits for the crashed app to be reaped, between tries at open, and for open"
        ),
    ]

    /// Made at each use: a regex is not Sendable, so a nonisolated suite cannot keep one.
    static var pattern: Regex<AnyRegexOutput> {
        try! Regex(
            #"\.wait\(|Thread\.sleep|usleep\(|[^.\w]sleep\(|\.sync[ ({]|waitUntilExit|\.lock\(\)"#)
    }

    @Test func everyBlockingCallIsReviewed() throws {
        let found = try SourceScan.count(Self.pattern) { !$0.contains("Task.sleep") }
        for (file, count) in found {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) has \(count) blocking calls; review them and update BlockingCallsTests")
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record("\(file) no longer blocks; remove it from BlockingCallsTests")
        }
    }
}
