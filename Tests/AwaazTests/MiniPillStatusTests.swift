import Foundation
import Testing

@testable import Awaaz

@Suite struct MiniPillStatusTests {
    @Test(arguments: [
        (false, false, TakeCoordinator.Activity.idle, MiniPillStatus.ready),
        (true, false, .idle, .paused),
        (false, true, .idle, .needsPermissions),
        (true, true, .idle, .needsPermissions),
        (false, false, .error("Microphone unavailable"), .ready),
        (true, false, .listening, .listening),
        (false, true, .writing, .writing),
    ])
    func theStatusFollowsTheTakeThenPermissionsThenPause(
        isPaused: Bool, permissionsMissing: Bool, activity: TakeCoordinator.Activity,
        expected: MiniPillStatus
    ) {
        #expect(
            MiniPillStatus(
                isPaused: isPaused, permissionsMissing: permissionsMissing, activity: activity)
                == expected)
    }

    @Test(arguments: [
        (MiniPillStatus.ready, MiniPillStatus.Click.pause),
        (.paused, .resume),
        (.needsPermissions, .grantPermissions),
        (.listening, .none),
        (.writing, .none),
    ])
    func aClickPausesResumesOrNudges(status: MiniPillStatus, expected: MiniPillStatus.Click) {
        #expect(status.click == expected)
    }

    @Test func readyNamesTheHotkey() {
        #expect(MiniPillStatus.ready.title == "Ready")
        #expect(MiniPillStatus.ready.hint(keyName: "Fn", toggles: false) == "Hold Fn")
        #expect(
            MiniPillStatus.ready.hint(keyName: "Right Option", toggles: false)
                == "Hold Right Option")
        #expect(MiniPillStatus.ready.hint(keyName: "Fn", toggles: true) == "Tap Fn")
        #expect(MiniPillStatus.listening.hint(keyName: "Fn", toggles: true) == "Tap Fn to finish")
        #expect(MiniPillStatus.listening.hint(keyName: "Fn", toggles: false) == "Let go to finish")
    }

    // ADR 0011 D357
    @Test(arguments: [
        (false, false, TakeCoordinator.Activity.idle, MiniPillStatus.recording(call: "Zoom call")),
        (true, false, .idle, .recording(call: "Zoom call")),
        (false, true, .idle, .recording(call: "Zoom call")),
        (false, false, .error("Microphone unavailable"), .recording(call: "Zoom call")),
        (true, false, .listening, .listening),
        (false, false, .writing, .writing),
    ])
    func aTakeWinsOverARecordingAndARecordingOverEverythingElse(
        isPaused: Bool, permissionsMissing: Bool, activity: TakeCoordinator.Activity,
        expected: MiniPillStatus
    ) {
        #expect(
            MiniPillStatus(
                isPaused: isPaused, permissionsMissing: permissionsMissing, activity: activity,
                recording: Self.recording(app: "Zoom")) == expected)
    }

    @Test func recordingNamesTheCallAndIgnoresAClick() {
        let status = MiniPillStatus(
            isPaused: false, permissionsMissing: false, activity: .idle,
            recording: Self.recording(app: "Zoom"))
        #expect(status.title == "Recording")
        #expect(status.hint(keyName: "Fn", toggles: false) == "Zoom call")
        #expect(status.click == .none)
        #expect(status.traceStyle == .live)
    }

    // ADR 0017 D50
    @Test func aMeetingWithNoAppStillShowsAsRecording() {
        let status = MiniPillStatus(
            isPaused: true, permissionsMissing: false, activity: .idle,
            recording: Self.recording(app: nil))
        #expect(status.title == "Recording")
        #expect(status.hint(keyName: "Fn", toggles: false) == "Meeting")
    }

    static func recording(app: String?) -> MeetingCoordinator.Recording {
        MeetingCoordinator.Recording(
            id: UUID(), appBundleID: app.map { "com.example.\($0.lowercased())" }, appName: app,
            startedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func pausedSaysHowToComeBack() {
        #expect(MiniPillStatus.paused.title == "Paused")
        #expect(MiniPillStatus.paused.hint(keyName: "Fn", toggles: true) == "Click to listen again")
    }
}
