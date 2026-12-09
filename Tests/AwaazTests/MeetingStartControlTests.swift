import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D398
@MainActor @Suite struct MeetingStartControlTests {
    static let ember = CallApp(bundleID: "com.example.ember", name: "Ember")
    static let chorus = CallApp(bundleID: "com.example.chorus", name: "Chorus")
    static let start = Date(timeIntervalSince1970: 1_000_000)

    static func control(
        _ phase: MeetingCoordinator.Phase, callApps: [CallApp] = [],
        byHand: ManualStart = .everyApp, failure: MeetingCoordinator.StartFailure? = nil,
        minute: Int = 0
    ) -> MeetingStartControl {
        MeetingStartControl(
            phase: phase, callApps: callApps, byHand: byHand, failure: failure, minute: minute)
    }

    static func recording(app: CallApp?) -> MeetingCoordinator.Recording {
        MeetingCoordinator.Recording(
            id: UUID(), appBundleID: app?.bundleID, appName: app?.name, startedAt: start)
    }

    @Test func withNoCallFoundItStartsAMeetingInTheAppInFrontAndSaysWhatItRecords() {
        let control = Self.control(.idle, byHand: .app(Self.ember))
        #expect(control.title == "Record Meeting in Ember")
        #expect(control.press == .recordByHand(.app(Self.ember)))
        #expect(control.line == "Records Ember and your microphone")
        #expect(!control.failed && !control.opensMicrophoneSettings)
    }

    @Test func withNoCallAppInFrontItStartsAMeetingOfEverything() {
        let control = Self.control(.idle)
        #expect(control.title == "Record Meeting")
        #expect(control.press == .recordByHand(.everyApp))
        #expect(control.line == "Records all sound on this Mac and your microphone")
    }

    @Test func aFoundCallComesFirstAndTheAppInFrontPicksAmongFoundCalls() {
        let first = Self.control(.idle, callApps: [Self.chorus, Self.ember])
        #expect(first.title == "Record Chorus Call")
        #expect(first.press == .record(Self.chorus))
        #expect(first.line == "Records Chorus and your microphone")
        let front = Self.control(
            .idle, callApps: [Self.chorus, Self.ember], byHand: .app(Self.ember))
        #expect(front.press == .record(Self.ember))
        let elsewhere = Self.control(.idle, callApps: [Self.chorus], byHand: .app(Self.ember))
        #expect(elsewhere.press == .record(Self.chorus))
    }

    @Test func whileItRecordsThePressStopsAndTheLineSaysWhatIsRecording() {
        let control = Self.control(.recording(Self.recording(app: Self.ember)))
        #expect(control.title == "Stop Recording")
        #expect(control.press == .stop)
        #expect(control.line == "Recording Ember call")
        #expect(
            Self.control(.recording(Self.recording(app: Self.ember)), minute: 3).line
                == "Recording Ember call, 3 min")
        #expect(Self.control(.recording(Self.recording(app: nil))).line == "Recording meeting")
    }

    @Test func startingAndFinishingCannotBePressed() {
        let starting = Self.control(.starting(appName: "Ember"))
        #expect(starting.title == "Starting...")
        #expect(starting.press == nil)
        #expect(starting.line == "Starting to record Ember")
        #expect(Self.control(.starting(appName: nil)).line == "Starting to record")
        let finishing = Self.control(.stopping(Self.recording(app: nil)))
        #expect(finishing.title == "Finishing...")
        #expect(finishing.press == nil)
        #expect(finishing.line == "Finishing meeting")
        #expect(Self.control(.sorting(Self.recording(app: Self.ember))).press == nil)
    }

    // ADR 0017 D52
    @Test func aStartTheMicrophoneRefusedSaysSoAndOffersItsSetting() {
        let control = Self.control(.idle, failure: .microphone)
        #expect(control.line == "Awaaz can't use the microphone.")
        #expect(control.failed && control.opensMicrophoneSettings)
        #expect(control.press == .recordByHand(.everyApp))
        let tracks = Self.control(.idle, failure: .tracks)
        #expect(tracks.line == "Could not record the call.")
        #expect(tracks.failed && !tracks.opensMicrophoneSettings)
    }
}
