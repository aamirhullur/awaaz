import Foundation
import Testing

// ADR 0012 D43
@Suite nonisolated struct BlockingCallsTests {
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

    // ADR 0012 D65
    static let accessibilityRequests: [String: (count: Int, why: String)] = [
        "AwaazContext/SystemAccessibility.swift": (
            2,
            "the window's text for screen words, off the main thread (screenWords); the take's "
                + "context at hotkey down is still read on the main actor (#77)"
        ),
        "AwaazInsert/AccessibilityFieldEditor.swift": (
            2, "the undo's select and delete, asked through AccessibilityRequests"
        ),
        "AwaazInsert/AccessibilityFocusReader.swift": (
            4,
            "the reads every reader shares, asked through AccessibilityRequests or on the "
                + "watcher thread; the take's context at hotkey down on the main actor (#77)"
        ),
        "AwaazInsert/AccessibilityWatchSystem.swift": (3, "the field watcher's, on its thread"),
        "AwaazInsert/AccessibilityWatchedField.swift": (3, "the field watcher's, on its thread"),
        "AwaazInsert/ElementChanges.swift": (
            2,
            "added in the caller's request and removed through AccessibilityRequests; only the "
                + "run loop source sits on the main run loop, and its callback asks nothing"
        ),
        "AwaazInsert/LandingFinder.swift": (
            3,
            "landing lookups and the focus request through AccessibilityRequests, the ring and "
                + "drop hit tests in a detached task after OwnWindows"
        ),
    ]

    static var mainActorDeclaration: Regex<AnyRegexOutput> {
        try! Regex(
            #"@MainActor\s+((public|private|fileprivate|internal|package|final|static|nonisolated|override|convenience)\s+)*(class|struct|enum|actor|protocol|extension|func|init|var|let)\b"#
        )
    }

    static var accessibilityHelper: Regex<AnyRegexOutput> {
        try! Regex(
            #"(AccessibilityFocusReader|AccessibilityLandingFinder|SystemAccessibility)\.(?!owner\()[a-z]\w*\("#
        )
    }

    static var accessibilityRequest: Regex<AnyRegexOutput> {
        try! Regex(
            #"AXUIElement(Copy[A-Za-z]+|SetAttributeValue|IsAttributeSettable|PerformAction|GetAttributeValueCount)\(|AXObserver(Add|Remove)Notification\("#
        )
    }

    // ADR 0013 D222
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

    @Test func everyAccessibilityRequestIsReviewed() throws {
        let found = try SourceScan.count(Self.accessibilityRequest)
        for (file, count) in found {
            #expect(
                Self.accessibilityRequests[file]?.count == count,
                "\(file) has \(count) Accessibility requests; review them and update BlockingCallsTests"
            )
            let text = try SourceScan.text(of: file)
            let isMainActor = file.hasPrefix("Awaaz/") || text.contains(Self.mainActorDeclaration)
            #expect(
                !isMainActor,
                "\(file) asks another app's Accessibility from main actor code, which waits at that app's pace; ask it through AccessibilityRequests"
            )
        }
        for file in Self.accessibilityRequests.keys where found[file] == nil {
            Issue.record("\(file) no longer asks Accessibility; remove it from BlockingCallsTests")
        }
    }

    @Test func noMainActorCodeReachesTheAccessibilityHelpers() throws {
        for file in try SourceScan.count(Self.accessibilityHelper).keys {
            let text = try SourceScan.text(of: file)
            #expect(
                !file.hasPrefix("Awaaz/") && !text.contains(Self.mainActorDeclaration),
                "\(file) reaches a synchronous Accessibility helper from main actor code; ask it through AccessibilityRequests"
            )
        }
    }
}
