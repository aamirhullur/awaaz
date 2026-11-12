import Foundation
import Testing

/// Every way around Swift's data race and isolation checks, reviewed. The checks hold only
/// where the code lets them: an `assumeIsolated` off the main thread, an `@unchecked Sendable`
/// shared without its lock, or main actor code reached from a detached task traps or races at
/// run time, where no compiler sees it (2026-10-28: Awaaz crashed twice when a detached
/// landing hit test ran its own window's SwiftUI off the main thread). So a new one fails this
/// test until it is reviewed and listed here with why it is sound.
/// Off the main actor, as every scan of the sources: one takes many seconds in a debug build on
/// a loaded Mac, and every main actor test beside it would wait that long.
@Suite nonisolated struct ConcurrencyEscapesTests {
    /// What a reviewed file may hold: how many, and why each is sound.
    typealias Reviewed = [String: (count: Int, why: String)]

    /// `MainActor.assumeIsolated` traps when it is wrong, so each must run where the main
    /// thread is certain.
    static let assumeIsolated: Reviewed = [
        "Awaaz/App/AppState.swift": (2, "notification observers on queue .main"),
        "Awaaz/Take/CarryOutline.swift": (1, "a Timer added to RunLoop.main"),
        "Awaaz/FixAWord/FixableTextView.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Take/FocusReturn.swift": (1, "a notification observer on queue .main"),
        "Awaaz/Hotkey/HotkeyRecorderModel.swift": (1, "a notification observer on queue .main"),
        "Awaaz/App/Presence.swift": (1, "notification observers on queue .main"),
        "Awaaz/Preview/PreviewPanel.swift": (
            1, "an NSEvent global monitor, whose handler AppKit calls on the main thread"
        ),
        "AwaazInsert/Carrier.swift": (
            1, "an NSEvent global monitor, whose handler AppKit calls on the main thread"
        ),
        "AwaazInsert/FieldWatcher.swift": (1, "inside DispatchQueue.main.async"),
        "AwaazInsert/SystemKeyEvents.swift": (1, "behind a Thread.isMainThread check"),
    ]

    /// `@unchecked Sendable` and `nonisolated(unsafe)` turn the race checks off for a type or a
    /// value, so each must say what keeps it safe; every one here does at its declaration.
    static let uncheckedSendable: Reviewed = [
        "AwaazAudio/CapturedBuffer.swift": (1, "an immutable buffer, never written after capture"),
        "AwaazAudio/DeviceInput.swift": (
            4,
            "the I/O proc's single producer, single consumer ring, and state each touched only "
                + "on its own thread or queue, as each declaration says"
        ),
        "AwaazAudio/MicrophoneCapture.swift": (2, "handed between threads only through its mutex"),
        "AwaazInsert/FieldWatcher.swift": (1, "set and read only on the watcher thread"),
        "AwaazInsert/LandingFinder.swift": (
            1, "a field's immutable values and its AXUIElement, which is safe on any thread"
        ),
    ]

    /// `Task.detached` in the app target leaves the main actor its code defaults to, so the
    /// work must touch no AppKit, SwiftUI or main actor state, and never Accessibility over
    /// awaaz's own windows (`hitTests` below).
    static let detachedInApp: Reviewed = [
        "Awaaz/Take/CarryOutline.swift": (1, "the ring's hit test, after OwnWindows.cover"),
        "Awaaz/Pages/Apps/AppChooserSheet.swift": (1, "reads the Applications folders"),
        "Awaaz/Pages/Settings/NeverMuteList.swift": (1, "asks Core Audio which apps play"),
        "Awaaz/Take/TakeCoordinator.swift": (
            6,
            "the capture's stop, the microphone's open, and Accessibility in the app in front, "
                + "which is never awaaz (FrontApp.now), or at a point after ownWindowCovers"
        ),
    ]

    /// A hit test at a point, in the app target: each file holding one must also ask
    /// `OwnWindows` first, as a hit test over awaaz's own window traps off the main thread.
    static let hitTests: Reviewed = [
        "Awaaz/E2E/TakeCoordinator+E2E.swift": (
            1, "an --e2e-carry run's click check, called only by a drop after ownWindowCovers"
        ),
        "Awaaz/Take/CarryOutline.swift": (1, "the carry ring, after OwnWindows.cover"),
        "Awaaz/Take/TakeCoordinator.swift": (
            2, "landing at the pointer and a drop, after ownWindowCovers"
        ),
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

    @Test func everyAssumeIsolatedIsReviewed() throws {
        check(
            try SourceScan.count(Self.pattern(#"assumeIsolated"#)), against: Self.assumeIsolated,
            what: "assumeIsolated calls")
    }

    @Test func everyUncheckedSendableIsReviewed() throws {
        check(
            try SourceScan.count(Self.pattern(#"@unchecked Sendable|nonisolated\(unsafe\)"#)),
            against: Self.uncheckedSendable, what: "unchecked Sendable conformances")
    }

    @Test func everyDetachedTaskInTheAppIsReviewed() throws {
        check(
            try SourceScan.count(Self.pattern(#"Task\.detached"#), in: "Awaaz"),
            against: Self.detachedInApp, what: "detached tasks")
    }

    @Test func everyHitTestAsksOwnWindowsFirst() throws {
        let found = try SourceScan.count(
            Self.pattern(#"\.field\(at:|ringFrame\(at:|clickFocusedField\(at:|element\(at:"#),
            in: "Awaaz")
        check(found, against: Self.hitTests, what: "hit tests at a point")
        for file in found.keys {
            let text = try SourceScan.text(of: file)
            #expect(
                text.contains("OwnWindows.cover(") || text.contains("ownWindowCovers("),
                "\(file) hit tests at a point without asking OwnWindows first")
        }
    }

    /// The system hit test is made in one place, which says why it must never run over
    /// awaaz's own windows off the main thread.
    @Test func theSystemHitTestIsMadeOnce() throws {
        let found = try SourceScan.count(Self.pattern(#"AXUIElementCopyElementAtPosition"#))
        #expect(found == ["AwaazInsert/LandingFinder.swift": 1])
    }

    /// Every dynamic color is made by `Brand.Color.appearance`, whose provider is nonisolated:
    /// a provider written in the app target is main actor and traps when an accessibility query
    /// resolves it off the main thread.
    @Test func everyDynamicColorIsMadeInOnePlace() throws {
        let found = try SourceScan.count(Self.pattern(#"NSColor\(name:"#))
        #expect(found == ["Awaaz/Brand/Brand.swift": 1])
    }
}
