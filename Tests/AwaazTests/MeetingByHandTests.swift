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

    @Test func anAppChosenByHandEndsByTheMicrophoneOnlyOnceSeenThere() async throws {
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

    @Test func aMeetingOfEverythingTapsEveryAppAndFollowsNoApp() async throws {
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

    // ADR 0017 D53
    @Test func aMeetingNoOneSpeaksInForFifteenMinutesEndsOnItsOwnAndSaysWhy() async throws {
        let shown = Shown()
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.meetings.saved = { shown.saved = $0 }
            let clock = call.rig.clock
            try await call.start(.everyApp)
            let quietEnds = clock.now.advanced(by: MeetingCoordinator.quietEnd)
            try #require(await eventually { clock.deadlines.contains(quietEnds) })
            await clock.advance(by: MeetingCoordinator.quietEnd - .seconds(1))
            #expect(call.isRecording)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.transcript?.meeting.ending == .quiet)
            #expect(call.transcript?.meeting.state == .ready)
            #expect(shown.saved?.ending == .quiet)
        }
    }

    // ADR 0017 D53
    @Test func speechOnEitherTrackHoldsOffTheQuietEnd() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(6)
            call.you.pause(1)
            call.you.say(2, loudness: 0.5)
            call.you.pause(3)
            let clock = call.rig.clock
            try await call.start(.everyApp)
            await clock.advance(by: .seconds(10 * 60))
            call.play(through: 6)
            try #require(await eventually { call.lines.count == 1 }, "the person spoke at 10 min")
            await clock.advance(by: .seconds(10 * 60))
            #expect(call.isRecording, "20 min in, but only 10 since the person spoke")
            await clock.advance(by: .seconds(5 * 60))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.transcript?.meeting.ending == .quiet)
        }
    }

    // ADR 0017 D53
    @Test func speechFromTheCallAloneHoldsOffTheQuietEnd() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            call.them.pause(1)
            call.them.say(2, loudness: 0.5)
            call.them.pause(3)
            call.you.pause(6)
            let clock = call.rig.clock
            try await call.start(.everyApp)
            await clock.advance(by: .seconds(10 * 60))
            call.play(through: 6)
            try #require(await eventually { call.lines.count == 1 }, "they spoke at 10 min")
            await clock.advance(by: .seconds(10 * 60))
            #expect(call.isRecording, "20 min in, but only 10 since they spoke")
            await clock.advance(by: .seconds(5 * 60))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.transcript?.meeting.ending == .quiet)
        }
    }

    // ADR 0017 D53
    @Test func aPauseLongerThanTheQuietEndDoesNotEndTheMeeting() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            let clock = call.rig.clock
            try await call.start(.everyApp)
            let quietEnds = clock.now.advanced(by: MeetingCoordinator.quietEnd)
            try #require(await eventually { clock.deadlines.contains(quietEnds) })
            call.meetings.pause()
            #expect(
                await eventually { !clock.deadlines.contains(quietEnds) },
                "a pause stops the count")
            await clock.advance(by: .seconds(20 * 60))
            #expect(call.isRecording, "20 minutes paused is not 15 minutes of quiet")
            await call.meetings.stop()
            #expect(call.transcript?.meeting.ending == nil)
        }
    }

    // ADR 0017 D53
    @Test func afterAResumeTheQuietEndCountsFromTheResume() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            let clock = call.rig.clock
            try await call.start(.everyApp)
            let first = clock.now.advanced(by: MeetingCoordinator.quietEnd)
            try #require(await eventually { clock.deadlines.contains(first) })
            call.meetings.pause()
            await clock.advance(by: .seconds(20 * 60))
            try #require(call.isRecording)
            call.meetings.resume()
            let quietEnds = clock.now.advanced(by: MeetingCoordinator.quietEnd)
            #expect(
                await eventually { clock.deadlines.contains(quietEnds) },
                "the 15 minutes start again at the resume")
            await clock.advance(by: MeetingCoordinator.quietEnd - .seconds(1))
            #expect(call.isRecording)
            await clock.advance(by: .seconds(1))
            #expect(await eventually { call.meetings.phase == .idle })
            #expect(call.transcript?.meeting.ending == .quiet)
        }
    }

    // ADR 0017 D53
    @Test func anAppSeenOnTheMicrophoneEndsByTheMicrophoneNotByQuiet() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: []) { call in
            let clock = call.rig.clock
            try await call.start(.chosen(app: Self.ember, name: "Ember"))
            let quietEnds = clock.now.advanced(by: MeetingCoordinator.quietEnd)
            try #require(await eventually { clock.deadlines.contains(quietEnds) })
            call.inputUse.post([Self.ember])
            #expect(
                await eventually { !clock.deadlines.contains(quietEnds) },
                "seen on the microphone, the app's own end takes over")
            await clock.advance(by: .seconds(20 * 60))
            #expect(call.isRecording)
            await call.meetings.stop()
            #expect(call.transcript?.meeting.ending == nil)
        }
    }

    // ADR 0017 D52
    @Test func aStartWhenTheMicrophoneWasNeverAskedAsksAndRecordsOnceAllowed() async throws {
        let asks = MicrophoneAsks(allow: true)
        try await MeetingCoordinatorTests().withCall(
            callApps: [], youFails: .microphoneNotAuthorized(.notDetermined), youFailures: 1,
            askMicrophone: { asks.ask() }
        ) { call in
            try await call.start(.everyApp)
            #expect(asks.count == 1)
            #expect(call.meetings.failure == nil)
            #expect(call.youTrack.isRunning)
            await call.meetings.stop()
        }
    }

    // ADR 0017 D52
    @Test func aMicrophoneRefusedAtTheFirstAskSaysHowToAllowIt() async throws {
        let asks = MicrophoneAsks(allow: false)
        try await MeetingCoordinatorTests().withCall(
            callApps: [], youFails: .microphoneNotAuthorized(.notDetermined),
            askMicrophone: { asks.ask() }
        ) { call in
            #expect(!(await call.meetings.start(.everyApp)))
            #expect(asks.count == 1)
            #expect(call.meetings.phase == .idle)
            #expect(call.meetings.failure == .microphone)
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
            try #require(await eventually { call.rig.coordinator.line.recognizerHolder == .takes })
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

    // ADR 0011 D398
    @Test func aFailedStartKeepsWhichStartFailed() async throws {
        try await MeetingCoordinatorTests().withCall(
            callApps: [], youFails: .microphoneNotAuthorized(.denied)
        ) { call in
            #expect(!(await call.meetings.start(.everyApp)))
            #expect(
                call.meetings.failed
                    == MeetingCoordinator.Failed(failure: .microphone, source: .everyApp))
        }
    }

    // ADR 0017 D52
    @Test func aStartTheMicrophoneWasRefusedNeverAsksAgain() async throws {
        let asks = MicrophoneAsks(allow: true)
        try await MeetingCoordinatorTests().withCall(
            callApps: [], youFails: .microphoneNotAuthorized(.denied),
            askMicrophone: { asks.ask() }
        ) { call in
            #expect(!(await call.meetings.start(.everyApp)))
            #expect(asks.count == 0, "only a microphone never asked for is asked about")
            #expect(call.meetings.phase == .idle)
            #expect(call.meetings.failure == .microphone)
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

@MainActor final class Shown {
    var saved: SavedMeeting?
}

@MainActor final class MicrophoneAsks {
    let allow: Bool
    var count = 0

    init(allow: Bool) {
        self.allow = allow
    }

    func ask() -> Bool {
        count += 1
        return allow
    }
}
