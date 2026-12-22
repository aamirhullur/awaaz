import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D359
@Suite struct MeetingMenuTests {
    static let zoom = CallApp(bundleID: "us.zoom.xos", name: "zoom.us")
    static let safari = CallApp(bundleID: "com.apple.Safari", name: "Safari")
    static let ember = CallApp(bundleID: "com.example.ember", name: "Ember")
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let recording = MeetingCoordinator.Recording(
        id: UUID(), appBundleID: zoom.bundleID, appName: zoom.name, startedAt: start)

    @Test func withNothingRecordingEachAppOnTheMicrophoneCanBeRecorded() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [Self.safari, Self.zoom], byHand: .app(Self.safari),
            failure: nil, calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(menu.items == [.record(Self.safari), .record(Self.zoom)])
        #expect(MeetingMenu.recordTitle(Self.zoom) == "Record zoom.us Call")
    }

    // ADR 0017 D50
    @Test func withNoCallFoundTheMenuStartsAMeetingInTheAppInFront() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [], byHand: .app(Self.ember), failure: nil,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(menu.items == [.recordByHand(.app(Self.ember))])
        #expect(MeetingMenu.recordTitle(.app(Self.ember)) == "Record Meeting in Ember")
    }

    // ADR 0017 D50
    @Test func withNoCallFoundAndNoCallAppInFrontTheMenuStartsAMeetingOfEverything() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [], byHand: .everyApp, failure: nil, calendar: .denied,
            hasMeetings: false, now: Self.start)
        #expect(menu.items == [.recordByHand(.everyApp)])
        #expect(MeetingMenu.recordTitle(.everyApp) == "Record Meeting, All Sound")
    }

    // ADR 0017 D50
    @Test func aFoundCallComesFirstAndTheStartByHandShowsUnlessItNamesTheSameApp() {
        let other = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], byHand: .app(Self.ember), failure: nil,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(other.items == [.record(Self.zoom), .recordByHand(.app(Self.ember))])
        let everything = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], byHand: .everyApp, failure: nil,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(everything.items == [.record(Self.zoom), .recordByHand(.everyApp)])
        let same = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], byHand: .app(Self.zoom), failure: nil,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(same.items == [.record(Self.zoom)])
    }

    // ADR 0017 D50
    @Test func aMeetingOfEverythingReadsAsAMeetingWhileItRecords() {
        let recording = MeetingCoordinator.Recording(
            id: UUID(), appBundleID: nil, appName: nil, startedAt: Self.start)
        let menu = MeetingMenu(
            phase: .recording(recording), callApps: [], failure: nil, calendar: .denied,
            hasMeetings: false, now: Self.start.addingTimeInterval(65))
        #expect(menu.items == [.line("Recording meeting, 1:05"), .stop])
        #expect(
            MeetingMenu(
                phase: .starting(appName: nil), callApps: [], failure: nil, calendar: .denied,
                hasMeetings: false, now: Self.start
            ).items == [.line("Starting to record")])
        #expect(
            MeetingMenu(
                phase: .stopping(recording), callApps: [], failure: nil, calendar: .denied,
                hasMeetings: false, now: Self.start
            ).items == [.line("Finishing meeting")])
    }

    // ADR 0017 D52
    @Test func aStartTheMicrophoneRefusedSaysSoAndOpensItsSetting() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [], byHand: .everyApp, failure: .microphone,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(
            menu.items == [
                .line("Awaaz can't use the microphone."), .microphoneSettings,
                .recordByHand(.everyApp),
            ])
        #expect(MeetingMenu.microphoneSettingsTitle == "Turn On Microphone Access...")
    }

    @Test func aRecordingShowsItsAppAndTimeAndAStop() {
        let menu = MeetingMenu(
            phase: .recording(Self.recording), callApps: [Self.safari], failure: nil,
            calendar: .denied, hasMeetings: false, now: Self.start.addingTimeInterval(245))
        #expect(menu.items == [.line("Recording zoom.us call, 4:05"), .stop])
        #expect(MeetingMenu.stopTitle == "Stop Recording")
    }

    // ADR 0011 D423
    @Test func aCallTheCalendarNamedIsSaidByItsTitleCutToTheMenusWidth() {
        func line(_ phase: MeetingCoordinator.Phase, _ title: String) -> MeetingMenu.Item? {
            MeetingMenu(
                phase: phase, callApps: [], failure: nil, calendar: .denied, hasMeetings: false,
                now: Self.start.addingTimeInterval(245), title: title
            ).items.first
        }
        #expect(
            line(.recording(Self.recording), "Kestrel weekly sync")
                == .line("Recording Kestrel weekly sync, 4:05"))
        #expect(
            line(.sorting(Self.recording), "Kestrel weekly sync")
                == .line("Finishing Kestrel weekly sync"))
        let long = "Planning the spring release with design, support and the two partner teams"
        guard case .line(let cut) = line(.recording(Self.recording), long) else {
            Issue.record("a recording with no line")
            return
        }
        #expect(cut.hasPrefix("Recording Planning the") && cut.hasSuffix("..., 4:05"))
        #expect(cut.count < long.count)
    }

    // ADR 0017 D46
    @Test func aCallAwaazCannotHearSaysSoAndOffersTheSettingAboveStop() {
        let menu = MeetingMenu(
            phase: .recording(Self.recording), callApps: [], failure: nil, calendar: .undecided,
            hasMeetings: true, now: Self.start.addingTimeInterval(12), callUnheard: true)
        #expect(
            menu.items == [
                .line("Recording zoom.us call, 0:12"), .line("Awaaz can't hear the call."),
                .audioSettings, .stop, .useCalendar,
            ])
        #expect(MeetingMenu.audioSettingsTitle == "Turn On System Audio Recording...")
        for phase in [
            MeetingCoordinator.Phase.idle, .starting(appName: "zoom.us"), .stopping(Self.recording),
            .sorting(Self.recording),
        ] {
            #expect(
                !MeetingMenu(
                    phase: phase, callApps: [], failure: nil, calendar: .denied, hasMeetings: false,
                    now: Self.start, callUnheard: true
                ).items.contains(.audioSettings))
        }
    }

    @Test func startingAndFinishingHaveNoButton() {
        #expect(
            MeetingMenu(
                phase: .starting(appName: "zoom.us"), callApps: [Self.zoom], failure: nil,
                calendar: .denied, hasMeetings: false, now: Self.start
            ).items == [.line("Starting to record zoom.us")])
        #expect(
            MeetingMenu(
                phase: .stopping(Self.recording), callApps: [], failure: nil, calendar: .denied,
                hasMeetings: false,
                now: Self.start
            ).items == [.line("Finishing zoom.us call")])
    }

    @Test func aFailedStartSaysWhyAboveTheOffer() {
        let menu = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], byHand: .app(Self.zoom), failure: .tracks,
            calendar: .denied, hasMeetings: false, now: Self.start)
        #expect(menu.items == [.line("Could not record the call."), .record(Self.zoom)])
    }

    // ADR 0011 D383
    @Test func theCalendarIsOfferedOnlyWhileUndecidedLastInTheSection() {
        let idle = MeetingMenu(
            phase: .idle, callApps: [Self.zoom], byHand: .app(Self.zoom), failure: nil,
            calendar: .undecided, hasMeetings: false, now: Self.start)
        #expect(idle.items == [.record(Self.zoom), .useCalendar])
        let recording = MeetingMenu(
            phase: .recording(Self.recording), callApps: [], failure: nil, calendar: .undecided,
            hasMeetings: false, now: Self.start)
        #expect(recording.items == [.line("Recording zoom.us call, 0:00"), .stop, .useCalendar])
        for decided in [CalendarAccess.granted, .addOnly, .denied] {
            let menu = MeetingMenu(
                phase: .idle, callApps: [Self.zoom], byHand: .app(Self.zoom), failure: nil,
                calendar: decided, hasMeetings: true, now: Self.start)
            #expect(menu.items == [.record(Self.zoom)])
        }
        #expect(MeetingMenu.calendarTitle == "Name Meetings from Calendar...")
    }

    // ADR 0011 D383
    @Test func theCalendarIsOfferedOnlyToSomeoneWhoRecordsCalls() {
        let quiet = MeetingMenu(
            phase: .idle, callApps: [], byHand: .everyApp, failure: nil, calendar: .undecided,
            hasMeetings: false, now: Self.start)
        #expect(
            quiet.items == [.recordByHand(.everyApp)],
            "no call app and no meeting yet: nothing to name")
        let recorded = MeetingMenu(
            phase: .idle, callApps: [], byHand: .everyApp, failure: nil, calendar: .undecided,
            hasMeetings: true, now: Self.start)
        #expect(recorded.items == [.recordByHand(.everyApp), .useCalendar])
    }

    @Test(arguments: [
        (0.0, "0:00"), (59.9, "0:59"), (61, "1:01"), (3599, "59:59"), (3600, "1:00:00"),
        (7384, "2:03:04"), (-5, "0:00"),
    ])
    func theTimeReadsAsMinutesAndSeconds(seconds: Double, text: String) {
        #expect(MeetingMenu.elapsed(seconds) == text)
    }
}
