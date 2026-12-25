import Foundation

// ADR 0012 D62
nonisolated struct IdleFreeTests {
    typealias Reviewed = [String: (count: Int, why: String)]

    static let repeatingTimers: Reviewed = [
        "AwaazInsert/FieldWatcher.swift": (
            1, "the watcher thread's poll, which runs only while a paste is read back or watched"
        ),
        "AwaazAudio/InputUse.swift": (
            1,
            "reads who uses a microphone once a second, only while an input device runs (ADR 0003 D221)"
        ),
    ]

    static let selfRescheduling: Reviewed = [
        "Awaaz/App/Presence.swift": (
            1, "activates once more after the hop to the Dock; the flag set first stops it there"
        )
    ]

    static let sleepsInLoops: Reviewed = [
        "Awaaz/Take/TakeCoordinator.swift": (
            1, "the live finish starts one deadline per budget, each sleeping once"
        ),
        "AwaazInsert/Carrier.swift": (
            1,
            "a carried take looks again after a click, backing off; a follow-up onto #39's waiter"
        ),
        "AwaazAudio/MicrophoneCapture.swift": (
            1, "the capture's stop waits out the device's last buffers; a follow-up"
        ),
        "Awaaz/Reliability/CrashNotice.swift": (
            1, "after a crash, looks for the system's report every 2 s, 30 s at most; a follow-up"
        ),
        "Awaaz/Preview/PreviewDemoTake.swift": (
            1, "the onboarding demo take's scripted timeline, on the injected clock"
        ),
        "Awaaz/Meetings/MeetingCoordinator.swift": (
            2,
            "the minutes shown and the call window read while a meeting records, one wake a minute"
                + " (ADR 0017 D20, D25); the quiet end of a meeting with no app on the microphone,"
                + " a deadline that moves to the last speech and wakes only when 15 minutes since"
                + " it could have passed, so about two wakes per 15 minutes at worst, cheaper"
                + " than a timer restarted on every phrase (ADR 0017 D53)"
        ),
        "Awaaz/E2E/MeetingFixture.swift": (
            1, "the E2E stand-in call says a line every 3 s while it records, in E2E builds only"
        ),
        "Awaaz/Tools/ListenCheck.swift": (1, "a command line check that pauses between takes"),
        "Awaaz/Tools/Replay.swift": (
            1, "a command line replay, paced at real time only when asked"
        ),
        "AwaazParakeet/Download/ModelDownloader.swift": (
            1, "waits before resuming a dropped download, a few times at most"
        ),
        "AwaazParakeet/LoadRetry.swift": (
            1, "backs off between tries at loading a model, on the injected clock"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            2,
            "the relaunch helper's own process: it waits for the crashed app to be reaped, and "
                + "between tries at open"
        ),
    ]

    static let tickingTimelines: [String: SourceScan.Review] = [
        "Awaaz/Today/TodayPage.swift": .init(
            ["TimelineView(.everyMinute) { timeline in"],
            "Today's counts turn over at midnight and its times read relative to now; one wake a minute while the page shows (ADR 0011 D299)"
        ),
        "Awaaz/Onboarding/OnboardingMenuBarStrip.swift": .init(
            ["TimelineView(.everyMinute) { context in"],
            "the clock in the drawn menu bar, one wake a minute while onboarding shows it"
        ),
        "Awaaz/Pages/Settings/SettingsCalendarCard.swift": .init(
            ["return TimelineView(.everyMinute) { timeline in"],
            "the next meeting's wait counts down and a passed meeting gives way to the next, one wake a minute while the Meetings tab shows (ADR 0017 D63)"
        ),
        "Awaaz/Preview/PreviewIndicatorView.swift": .init(
            ["TimelineView(.periodic(from: start, by: reduceMotion ? 1 : 1.0 / 30)) { context in"],
            "the carry countdown ring, drawn only while a carried take counts down (ADR 0011 D233)"
        ),
    ]

    static func closing(_ code: [UInt8], from open: Int) -> Int {
        let pairs: [UInt8: UInt8] = [
            UInt8(ascii: "("): UInt8(ascii: ")"), UInt8(ascii: "{"): UInt8(ascii: "}"),
        ]
        guard let close = pairs[code[open]] else { return open }
        var depth = 0
        for position in open..<code.count {
            if code[position] == code[open] { depth += 1 }
            if code[position] == close { depth -= 1 }
            if depth == 0 { return position }
        }
        return code.count - 1
    }
}
