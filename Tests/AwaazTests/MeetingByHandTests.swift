import AVFoundation
import AwaazAudio
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0017 D50
@MainActor @Suite struct MeetingByHandTests {
    static let ember = "com.example.ember"

    @Test func aMeetingStartedInAnAppTapsThatAppAndIsNamedForIt() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(3)
            call.you.pause(3)
            try await call.start(.chosen(app: Self.ember, name: "Ember"))
            #expect(call.tapped.apps == [Self.ember])
            #expect(call.callTrack.isRunning && call.youTrack.isRunning)
            #expect(call.meetings.recording?.appBundleID == Self.ember)
            #expect(call.meetings.recording?.appName == "Ember")
            #expect(call.transcript?.meeting.appBundleID == Self.ember)
            #expect(call.transcript?.meeting.appName == "Ember")
        }
    }

    @Test func anAppChosenByHandThatNeverTakesTheMicrophoneRecordsUntilStop() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(3)
            call.you.pause(3)
            let clock = call.rig.clock
            try await call.start(.chosen(app: Self.ember, name: "Ember"))
            #expect(call.inputUse.watchers == 1, "the meeting follows the app it was given")
            await clock.advance(by: .seconds(1))
            await clock.advance(by: .seconds(300))
            #expect(call.isRecording, "an app never seen on the microphone has not left it")
            call.inputUse.post([Self.ember])
            await clock.advance(by: .seconds(1))
            let leftEnds = clock.now.advanced(by: MeetingCoordinator.endGrace)
            call.inputUse.post([])
            try #require(
                await eventually { clock.deadlines.contains(leftEnds) },
                "once seen on the microphone, leaving it ends the meeting as for a found call")
            await clock.advance(by: MeetingCoordinator.endGrace)
            #expect(await eventually { call.meetings.phase == .idle })
        }
    }

    @Test func aMeetingOfEverythingTapsEveryAppFollowsNoAppAndEndsOnlyAtStop() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(2.5)
            call.you.pause(5)
            let clock = call.rig.clock
            try await call.start(.everyApp)
            #expect(call.tapped.apps == [nil])
            #expect(call.meetings.recording?.appBundleID == nil)
            #expect(call.meetings.recording?.appName == nil)
            #expect(call.transcript?.meeting.appBundleID == nil)
            #expect(call.transcript?.meeting.appName == nil)
            #expect(call.inputUse.watchers == 0, "no app to follow on the microphone")
            call.play(through: 5)
            #expect(await eventually { call.heard == ["welcome to awaz"] })
            await clock.advance(by: .seconds(600))
            #expect(call.isRecording)
            await call.meetings.stop()
            #expect(call.meetings.phase == .idle)
            #expect(call.transcript?.meeting.state == .ready)
        }
    }

    // ADR 0017 D51
    @Test func aTakeStillHeardWhenAMeetingStartsStaysOutOfItsTranscript() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(9)
            call.you.say(2, loudness: 0.5)
            call.you.pause(1)
            call.you.say(2, loudness: 0.25)
            call.you.pause(4)
            call.rig.key.press(at: 0)
            try #require(await eventually { call.rig.coordinator.recognizerHolder == .takes })
            try await call.start(.everyApp)
            call.play(through: 2.5)
            call.rig.key.release(at: 2.5)
            try #require(await eventually { call.rig.storedTakes() == 1 })
            call.play(through: 9)
            #expect(await eventually { call.lines.count == 1 })
            await call.meetings.stop()
            #expect(call.heard == ["after the take"], "the take said: this is dictation")
            #expect(try call.rig.store.takes(limit: 1).first?.rawText == "hello there")
        }
    }

    // ADR 0017 D52
    @Test func aStartTheMicrophoneRefusesSaysHowToAllowIt() async throws {
        let opened = Opened()
        try await MeetingCoordinatorTests().withCall(
            open: { opened.urls.append($0) }, callApps: [],
            youFails: .microphoneNotAuthorized(.denied)
        ) { call in
            #expect(!(await call.meetings.start(.everyApp)))
            #expect(call.meetings.phase == .idle)
            #expect(call.meetings.failure == .microphone)
            #expect(call.meetings.failure?.message == "Awaaz can't use the microphone.")
            #expect(!call.callTrack.isRunning)
            call.meetings.openMicrophoneSettings()
            #expect(opened.urls == [MeetingCoordinator.microphoneSettings])
            #expect(
                MeetingCoordinator.microphoneSettings.absoluteString
                    == "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
            )
        }
    }
}
