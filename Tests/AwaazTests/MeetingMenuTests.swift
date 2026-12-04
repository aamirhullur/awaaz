import AwaazAudio
import CoreAudio
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D359
@Suite struct MeetingMenuTests {
    static let zoom = CallApp(bundleID: "us.zoom.xos", name: "zoom.us")
    static let safari = CallApp(bundleID: "com.apple.Safari", name: "Safari")
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let recording = MeetingCoordinator.Recording(
        id: UUID(), appBundleID: zoom.bundleID, appName: zoom.name, startedAt: start)

    @Test func withNothingRecordingEachAppOnTheMicrophoneCanBeRecorded() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [Self.safari, Self.zoom], failure: nil, now: Self.start)
        #expect(menu.items == [.record(Self.safari), .record(Self.zoom)])
        #expect(MeetingMenu.recordTitle(Self.zoom) == "Record zoom.us Call")
    }

    @Test func withNoAppOnTheMicrophoneTheMenuHasNoMeetingItems() {
        #expect(MeetingMenu(phase: .idle, callApps: [], failure: nil, now: Self.start).items == [])
    }

    @Test func aRecordingShowsItsAppAndTimeAndAStop() {
        let menu = MeetingMenu(
            phase: .recording(Self.recording), callApps: [Self.safari], failure: nil,
            now: Self.start.addingTimeInterval(245))
        #expect(menu.items == [.line("Recording zoom.us call, 4:05"), .stop])
        #expect(MeetingMenu.stopTitle == "Stop Recording")
    }

    @Test func startingAndFinishingHaveNoButton() {
        #expect(
            MeetingMenu(
                phase: .starting(appName: "zoom.us"), callApps: [Self.zoom], failure: nil,
                now: Self.start
            ).items == [.line("Starting to record zoom.us")])
        #expect(
            MeetingMenu(
                phase: .stopping(Self.recording), callApps: [], failure: nil, now: Self.start
            ).items == [.line("Finishing zoom.us call")])
    }

    @Test func aFailedStartSaysWhyAboveTheOffer() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], failure: "Could not record the call.",
            now: Self.start)
        #expect(menu.items == [.line("Could not record the call."), .record(Self.zoom)])
    }

    static let dock = [
        open("com.google.Chrome", "Google Chrome"), open("com.emdia.browser", "Emdia"),
        open("us.zoom.xos", "zoom.us"), open("com.microsoft.teams2", "Microsoft Teams"),
        open("com.apple.FaceTime", "FaceTime"), open("com.tinyspeck.slackmacgap", "Slack"),
        open("com.apple.Safari", "Safari"), open("com.apple.finder", "Finder"),
        open("com.razah.awaaz", "Awaaz"), open("com.razah.awaaz.dev", "Awaaz Dev"),
        open("com.razah.awaaz.e2e.dev", "Awaaz E2E"),
    ]

    static func open(_ bundleID: String, _ name: String) -> AppCatalog.Entry {
        AppCatalog.Entry(bundleID: bundleID, name: name, url: nil)
    }

    static func onTheMicrophone(
        _ pid: pid_t, _ bundleID: String, app: String = ""
    )
        -> AudioProcess
    {
        AudioProcess(
            object: AudioObjectID(pid), pid: pid, bundleID: bundleID, app: app, isPlaying: false,
            isRecording: true)
    }

    // ADR 0017 D24
    @Test func onlyAppsOpenInTheDockAreOfferedAndAHelperAsItsApp() {
        let processes = [
            Self.onTheMicrophone(10, "com.apple.CoreSpeech"),
            Self.onTheMicrophone(11, "com.google.Chrome.helper", app: "com.google.Chrome"),
            Self.onTheMicrophone(12, "com.emdia.browser.helper", app: "com.emdia.browser"),
            Self.onTheMicrophone(13, "us.zoom.CptHost", app: "us.zoom.xos"),
            Self.onTheMicrophone(
                14, "com.tinyspeck.slackmacgap.helper", app: "com.tinyspeck.slackmacgap"),
            Self.onTheMicrophone(15, "com.apple.WebKit.GPU"),
            Self.onTheMicrophone(16, "com.razah.awaaz", app: "com.razah.awaaz"),
        ]
        let offered = CallApp.offered(
            usingMicrophone: InputUse.apps(of: processes, ownPID: 1), running: Self.dock)
        #expect(
            offered.map(MeetingMenu.recordTitle) == [
                "Record Emdia Call", "Record Google Chrome Call", "Record Safari Call",
                "Record Slack Call", "Record zoom.us Call",
            ])
    }

    @Test(
        arguments: [
            ("com.apple.CoreSpeech", nil), ("com.apple.Siri", nil), ("com.razah.awaaz", nil),
            ("com.razah.awaaz.dev", nil), ("com.razah.awaaz.e2e.dev", nil),
            ("com.apple.FaceTime", "FaceTime"), ("com.microsoft.teams2", "Microsoft Teams"),
            ("us.zoom.xos", "zoom.us"),
        ] as [(String, String?)])
    func anAppOnTheMicrophoneIsOfferedOnlyOpenInTheDockAndNeverAwaaz(
        bundleID: String, name: String?
    ) {
        #expect(
            CallApp.offered(usingMicrophone: [bundleID], running: Self.dock)
                == (name.map { [CallApp(bundleID: bundleID, name: $0)] } ?? []))
    }

    @Test(arguments: [
        (0.0, "0:00"), (59.9, "0:59"), (61, "1:01"), (3599, "59:59"), (3600, "1:00:00"),
        (7384, "2:03:04"), (-5, "0:00"),
    ])
    func theTimeReadsAsMinutesAndSeconds(seconds: Double, text: String) {
        #expect(MeetingMenu.elapsed(seconds) == text)
    }
}
