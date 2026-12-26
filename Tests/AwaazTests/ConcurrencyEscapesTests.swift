import Foundation
import Testing

// ADR 0012 D44
@Suite(.scan) nonisolated struct ConcurrencyEscapesTests {
    typealias Reviewed = [String: (count: Int, why: String)]

    // ADR 0012 D45
    static let assumeIsolated: Reviewed = [
        "Awaaz/E2E/BenchControl.swift": (5, "main run loop callbacks, bench branch only"),
        "Awaaz/MenuBar/AwaazStatusItem.swift": (2, "main run loop callbacks, bench branch only"),
        "Awaaz/App/AppState.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Take/CarryOutline.swift": (
            1, "an NSEvent global monitor, whose handler AppKit calls on the main thread"
        ),
        "Awaaz/FixAWord/FixableTextView.swift": (1, "a notification observer on queue .main"),
        "Awaaz/History/HistoryModel.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Meetings/MeetingsModel.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Take/FocusReturn.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Meetings/CallWatcher.swift": (2, "notification observers on queue .main"),
        "Awaaz/Meetings/FrontCallApp.swift": (
            1, "one handler for the workspace's activate and quit notices, on queue .main"
        ),
        "Awaaz/Hotkey/HotkeyRecorderModel.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Window/ListScrollWatch.swift": (
            1, "AppKit's scroll and bounds notifications, which it posts on the main thread"
        ),
        "Awaaz/MenuBar/OverlayScroller.swift": (
            5,
            "key-value observations of a scroll view's scroller style, vertical scroller, "
                + "document view and clip view, each set on the main thread, "
                + "and AppKit's live scroll, frame change, bounds change and window occlusion "
                + "notifications, "
                + "which it posts on the main thread"
        ),
        "Awaaz/App/Presence.swift": (1, "notification observers on queue .main"),
        "Awaaz/Preview/PreviewPanel.swift": (
            1, "an NSEvent global monitor, whose handler AppKit calls on the main thread"
        ),
        "AwaazInsert/Carrier.swift": (
            1, "an NSEvent global monitor, whose handler AppKit calls on the main thread"
        ),
        "AwaazInsert/FieldWatcher.swift": (1, "inside DispatchQueue.main.async"),
    ]

    // ADR 0012 D46
    static let uncheckedSendable: Reviewed = [
        "AwaazAudio/CapturedBuffer.swift": (1, "an immutable buffer, never written after capture"),
        "AwaazAudio/DeviceInput.swift": (
            4,
            "the I/O proc's single producer, single consumer ring, and state each touched only "
                + "on its own thread or queue, as each declaration says"
        ),
        "AwaazAudio/MicrophoneCapture.swift": (2, "handed between threads only through its mutex"),
        "AwaazInsert/ElementChanges.swift": (
            1,
            "an observer and its element, set once and used on one thread at a time: added off "
                + "the main thread, its source on the main run loop, removed after the source leaves"
        ),
        "AwaazInsert/FieldElement.swift": (
            1,
            "an AXUIElement, which is safe on any thread, compared with CFEqual and read for its "
                + "selection"
        ),
        "AwaazInsert/FieldWatcher.swift": (1, "set and read only on the watcher thread"),
        "AwaazInsert/LandingFinder.swift": (
            1, "a field's immutable values and its AXUIElement, which is safe on any thread"
        ),
    ]

    // ADR 0012 D47
    static let detachedInApp: Reviewed = [
        "Awaaz/E2E/BenchControl.swift": (1, "plays a file in real time, bench branch only"),
        "Awaaz/App/Browsers+Running.swift": (
            1, "reads a running app's bundle to tell a Chromium browser, on a Dispatch thread"
        ),
        "Awaaz/Pages/Settings/NeverMuteList.swift": (1, "asks Core Audio which apps play"),
        "Awaaz/Take/TakeCoordinator.swift": (
            7,
            "capture.keepReady and capture.start, which hop to the capture's device queue; and "
                + "Accessibility in the app in front, which is never awaaz (FrontApp.now), or at "
                + "a point after ownWindowCovers, on a Dispatch thread"
        ),
        "Awaaz/Take/CarryOutline.swift": (
            1, "the ring's hit test after OwnWindows.cover, on a Dispatch thread"
        ),
        "Awaaz/Meetings/SpeakerWorker.swift": (1, "making the speaker pass, on a Dispatch thread"),
        "Awaaz/Meetings/CallWatcher.swift": (
            1, "Accessibility in a browser on the microphone, never awaaz, on a Dispatch thread"
        ),
        "Awaaz/Meetings/SystemCalendar.swift": (
            5,
            "EventKit's access check, making a store to ask with, reading events, listing "
                + "calendars and connecting the store that hears changes, each a wait on the "
                + "calendar service, on a Dispatch thread"
        ),
        "Awaaz/App/StoreOpener.swift": (
            1, "opening the store and its keychain retries, on a Dispatch thread"
        ),
        "Awaaz/Tools/ScreenCheck.swift": (
            1, "the --screen-check read of the app in front, on a Dispatch thread"
        ),
        "Awaaz/App/Quit.swift": (
            1,
            "closing the store at quit, which waits for the access in flight, on a Dispatch thread"
        ),
    ]

    // ADR 0012 D48
    static let hitTests: Reviewed = [
        "Awaaz/E2E/TakeCoordinator+E2E.swift": (
            1, "an --e2e-carry run's click check, called only by a drop after ownWindowCovers"
        ),
        "Awaaz/Take/CarryOutline.swift": (1, "the carry ring, after OwnWindows.cover"),
        "Awaaz/Take/TakeCoordinator.swift": (
            2, "landing at the pointer and a drop, after ownWindowCovers"
        ),
    ]

    static let askedByCaller = [
        "Awaaz/E2E/TakeCoordinator+E2E.swift": "Awaaz/Take/TakeCoordinator.swift"
    ]

    static func pattern(_ text: String) -> Regex<AnyRegexOutput> {
        try! Regex<AnyRegexOutput>(text)
    }

    private func check(_ found: [String: Int], against reviewed: Reviewed, what: String) {
        for (file, count) in found {
            #expect(
                reviewed[file]?.count == count,
                "\(file) has \(count) \(what); review them and update ConcurrencyEscapesTests")
        }
        for file in reviewed.keys where found[file] == nil {
            Issue.record("\(file) has no \(what) now; remove it from ConcurrencyEscapesTests")
        }
    }

    static func foundAssumeIsolated() throws -> [String: Int] {
        try SourceScan.count(Self.pattern(#"assumeIsolated"#))
    }

    @Test func everyAssumeIsolatedIsReviewed() throws {
        check(
            try Self.foundAssumeIsolated(), against: Self.assumeIsolated,
            what: "assumeIsolated calls")
    }

    static func foundUncheckedSendable() throws -> [String: Int] {
        try SourceScan.count(Self.pattern(#"@unchecked Sendable|nonisolated\(unsafe\)"#))
    }

    @Test func everyUncheckedSendableIsReviewed() throws {
        check(
            try Self.foundUncheckedSendable(), against: Self.uncheckedSendable,
            what: "unchecked Sendable conformances")
    }

    static func foundDetachedInApp() throws -> [String: Int] {
        try SourceScan.count(Self.pattern(#"Task\.detached|Blocking\.run"#), in: "Awaaz")
    }

    @Test func everyDetachedTaskInTheAppIsReviewed() throws {
        check(
            try Self.foundDetachedInApp(), against: Self.detachedInApp,
            what: "detached tasks and Blocking.run calls")
    }

    static func foundHitTests() throws -> [String: Int] {
        try SourceScan.count(
            Self.pattern(#"\.field\(at:|ringFrame\(at:|clickFocusedField\(at:|element\(at:"#),
            in: "Awaaz")
    }

    @Test func everyHitTestAsksOwnWindowsFirst() throws {
        let found = try Self.foundHitTests()
        check(found, against: Self.hitTests, what: "hit tests at a point")
        for file in found.keys {
            let text = try SourceScan.text(of: Self.askedByCaller[file] ?? file)
            #expect(
                text.contains("OwnWindows.cover(") || text.contains("ownWindowCovers("),
                "\(file) hit tests at a point without asking OwnWindows first")
        }
    }

    // ADR 0005 D184
    @Test func theSystemHitTestIsMadeOnce() throws {
        let found = try SourceScan.count(Self.pattern(#"AXUIElementCopyElementAtPosition"#))
        #expect(found == ["AwaazCore/AccessibilityStart.swift": 1])
    }

    // ADR 0011 D333
    @Test func everyDynamicColorIsMadeInOnePlace() throws {
        let found = try SourceScan.count(Self.pattern(#"NSColor\(name:"#))
        #expect(found == ["Awaaz/Brand/Brand.swift": 1])
    }
}
