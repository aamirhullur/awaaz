import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D398
@MainActor @Suite struct MeetingStartControlTests {
    typealias Start = MeetingStartControl.Start

    static let ember = CallApp(bundleID: "com.example.ember", name: "Ember")
    static let chorus = CallApp(bundleID: "com.example.chorus", name: "Chorus")
    static let northwind = CallApp(
        bundleID: "com.example.northwind", name: "Northwind Conference Room Display")
    static let start = Date(timeIntervalSince1970: 1_000_000)
    static let allSound = "Records all sound on this Mac and your microphone"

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
        #expect(
            control.main
                == Start(
                    title: "Record Meeting in Ember", press: .recordByHand(.app(Self.ember)),
                    hint: "Records Ember and your microphone"))
        #expect(control.byHand == nil)
        #expect(control.line == "Records Ember and your microphone")
        #expect(control.failure == nil && !control.opensMicrophoneSettings)
    }

    @Test func withNoCallAppInFrontItStartsAMeetingOfAllSound() {
        let control = Self.control(.idle)
        #expect(
            control.main
                == Start(
                    title: "Record Meeting, All Sound", press: .recordByHand(.everyApp),
                    hint: Self.allSound))
        #expect(control.byHand == nil)
        #expect(control.line == Self.allSound)
    }

    // ADR 0017 D50
    @Test func aFoundCallComesWithTheStartByHandBesideIt() {
        let control = Self.control(.idle, callApps: [Self.chorus])
        #expect(
            control.main
                == Start(
                    title: "Record Chorus Call", press: .record(Self.chorus),
                    hint: "Records Chorus and your microphone"))
        #expect(
            control.byHand
                == Start(
                    title: "Record Meeting, All Sound", press: .recordByHand(.everyApp),
                    hint: Self.allSound))
        #expect(control.line == "Records Chorus and your microphone")
        let elsewhere = Self.control(.idle, callApps: [Self.chorus], byHand: .app(Self.ember))
        #expect(elsewhere.main.press == .record(Self.chorus))
        #expect(elsewhere.byHand?.press == .recordByHand(.app(Self.ember)))
        #expect(elsewhere.byHand?.title == "Record Meeting in Ember")
    }

    // ADR 0017 D50
    @Test func theStartByHandIsLeftOutWhenItWouldRecordTheFoundCallsApp() {
        let control = Self.control(
            .idle, callApps: [Self.chorus, Self.ember], byHand: .app(Self.ember))
        #expect(control.main.press == .record(Self.ember))
        #expect(control.byHand == nil)
        let first = Self.control(.idle, callApps: [Self.chorus, Self.ember])
        #expect(first.main.press == .record(Self.chorus))
    }

    @Test func aLongAppNameIsShortenedOnThePageButNotInWhatItSaysItRecords() {
        let control = Self.control(.idle, byHand: .app(Self.northwind))
        #expect(control.main.title == "Record Meeting in Northwind Conference...")
        #expect(control.line == "Records Northwind Conference... and your microphone")
        #expect(
            control.main.hint == "Records Northwind Conference Room Display and your microphone")
        let found = Self.control(.idle, callApps: [Self.northwind])
        #expect(found.main.title == "Record Northwind Conference...")
        #expect(
            found.main.hint == "Records Northwind Conference Room Display and your microphone")
        let short = CallApp(bundleID: "com.example.twentyfour", name: "Twenty Four Letters Long")
        #expect(Self.control(.idle, byHand: .app(short)).main.title.hasSuffix("Letters Long"))
        #expect(
            MeetingStartControl.short("Lanternfish Desktop Edition") == "Lanternfish Desktop...")
        #expect(
            MeetingStartControl.short("Quillworthstationeryapp Pro") == "Quillworthstationerya...")
    }

    @Test func whileItRecordsThePressStopsAndTheLineSaysWhatIsRecording() {
        let control = Self.control(
            .recording(Self.recording(app: Self.ember)), callApps: [Self.chorus])
        #expect(
            control.main
                == Start(
                    title: "Stop Recording", press: .stop,
                    hint: "Stops recording and saves the meeting"))
        #expect(control.byHand == nil)
        #expect(control.line == "Recording Ember call")
        #expect(
            Self.control(.recording(Self.recording(app: Self.ember)), minute: 3).line
                == "Recording Ember call, 3 min")
        #expect(Self.control(.recording(Self.recording(app: nil))).line == "Recording meeting")
    }

    @Test func startingAndFinishingCannotBePressed() {
        let starting = Self.control(.starting(appName: "Ember"), callApps: [Self.chorus])
        #expect(starting.main == Start(title: "Starting...", press: nil, hint: nil))
        #expect(starting.byHand == nil)
        #expect(starting.line == "Starting to record Ember")
        #expect(Self.control(.starting(appName: nil)).line == "Starting to record")
        let finishing = Self.control(.stopping(Self.recording(app: nil)))
        #expect(finishing.main == Start(title: "Finishing...", press: nil, hint: nil))
        #expect(finishing.line == "Finishing meeting")
        #expect(Self.control(.sorting(Self.recording(app: Self.ember))).main.press == nil)
    }

    // ADR 0017 D52
    @Test func aFailedStartKeepsWhatItRecordsAndSaysWhatWentWrongBelowIt() {
        let control = Self.control(.idle, callApps: [Self.chorus], failure: .microphone)
        #expect(control.line == "Records Chorus and your microphone")
        #expect(control.failure == "Awaaz can't use the microphone.")
        #expect(control.opensMicrophoneSettings)
        #expect(control.main.press == .record(Self.chorus))
        #expect(control.byHand?.press == .recordByHand(.everyApp))
        let tracks = Self.control(.idle, failure: .tracks)
        #expect(tracks.line == Self.allSound)
        #expect(tracks.failure == "Could not record the call.")
        #expect(!tracks.opensMicrophoneSettings)
        let recording = Self.control(
            .recording(Self.recording(app: Self.ember)), failure: .microphone)
        #expect(recording.failure == nil && !recording.opensMicrophoneSettings)
    }
}
