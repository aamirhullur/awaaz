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
        byHand: ManualStart = .everyApp, failed: MeetingCoordinator.Failed? = nil,
        minute: Int = 0
    ) -> MeetingStartControl {
        MeetingStartControl(
            phase: phase, callApps: callApps, byHand: byHand, failed: failed, minute: minute)
    }

    static func failed(
        _ failure: MeetingCoordinator.StartFailure, _ source: MeetingCoordinator.Source
    ) -> MeetingCoordinator.Failed {
        MeetingCoordinator.Failed(failure: failure, source: source)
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
        #expect(control.main.failure == nil && !control.opensMicrophoneSettings)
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

    @Test func aLongAppNameIsWholeInEveryTitleLineAndHint() {
        let control = Self.control(.idle, byHand: .app(Self.northwind))
        #expect(control.main.title == "Record Meeting in Northwind Conference Room Display")
        #expect(control.line == "Records Northwind Conference Room Display and your microphone")
        #expect(
            control.main.hint == "Records Northwind Conference Room Display and your microphone")
        let found = Self.control(.idle, callApps: [Self.northwind])
        #expect(found.main.title == "Record Northwind Conference Room Display Call")
        #expect(found.line == "Records Northwind Conference Room Display and your microphone")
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
        let found = MeetingCoordinator.Source.found(app: Self.chorus.bundleID, name: "Chorus")
        let control = Self.control(
            .idle, callApps: [Self.chorus], failed: Self.failed(.microphone, found))
        #expect(control.line == "Records Chorus and your microphone")
        #expect(control.main.failure == "Awaaz can't use the microphone.")
        #expect(control.byHand?.failure == nil)
        #expect(control.opensMicrophoneSettings)
        #expect(control.main.press == .record(Self.chorus))
        #expect(control.byHand?.press == .recordByHand(.everyApp))
        let tracks = Self.control(.idle, failed: Self.failed(.tracks, .everyApp))
        #expect(tracks.line == Self.allSound)
        #expect(tracks.main.failure == "Could not record the call.")
        #expect(!tracks.opensMicrophoneSettings)
        let recording = Self.control(
            .recording(Self.recording(app: Self.ember)),
            failed: Self.failed(.microphone, .everyApp))
        #expect(recording.main.failure == nil && !recording.opensMicrophoneSettings)
    }

    // ADR 0017 D52
    @Test func aFailedStartByHandSaysSoUnderItselfNotUnderTheFoundCall() {
        let control = Self.control(
            .idle, callApps: [Self.chorus], failed: Self.failed(.microphone, .everyApp))
        #expect(control.main.press == .record(Self.chorus))
        #expect(control.main.failure == nil)
        #expect(control.byHand?.failure == "Awaaz can't use the microphone.")
        #expect(control.line == "Records Chorus and your microphone")
    }

    // ADR 0011 D398
    @Test func aStartByHandThatFailedKeepsItsReasonWhenTheAppInFrontChanges() {
        let emberFailed = Self.failed(
            .microphone, .chosen(app: Self.ember.bundleID, name: Self.ember.name))
        let settingsInFront = Self.control(.idle, callApps: [Self.chorus], failed: emberFailed)
        #expect(settingsInFront.byHand?.press == .recordByHand(.everyApp))
        #expect(settingsInFront.byHand?.failure == "Awaaz can't use the microphone.")
        #expect(settingsInFront.main.failure == nil, "the found call did not fail")
        #expect(settingsInFront.opensMicrophoneSettings)
        let callGone = Self.control(
            .idle,
            failed: Self.failed(
                .tracks, .found(app: Self.chorus.bundleID, name: Self.chorus.name)))
        #expect(callGone.byHand == nil)
        #expect(callGone.main.failure == "Could not record the call.", "the one start left")
    }

    // ADR 0011 D398
    @Test func everyStartIsReadOutWithTheWholeName() {
        let control = Self.control(
            .idle, callApps: [Self.northwind], byHand: .app(Self.chorus))
        #expect(control.main.title == "Record Northwind Conference Room Display Call")
        #expect(control.byHand?.title == "Record Meeting in Chorus")
        #expect(
            control.main.hint == "Records Northwind Conference Room Display and your microphone")
    }
}
