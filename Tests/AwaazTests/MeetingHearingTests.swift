import AwaazAudio
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz

nonisolated final class FakeGrant: Sendable {
    enum Hang {
        case never
        case untilCancelled
        case evenWhenCancelled
    }

    private struct State {
        var checks = 0
        var cancelled = 0
        var answered = 0
        var held: [CheckedContinuation<Void, Never>] = []
        var wait: (clock: TestClock, delay: Duration)?
    }

    private let answers: [Bool?]
    private let hang: Hang
    private let state = Mutex(State())

    init(_ answers: Bool?..., hangs hang: Hang = .never) {
        self.answers = answers
        self.hang = hang
    }

    var checks: Int { state.withLock { $0.checks } }
    var cancelled: Int { state.withLock { $0.cancelled } }
    var answered: Int { state.withLock { $0.answered } }

    func answers(after delay: Duration, on clock: TestClock) {
        state.withLock { $0.wait = (clock, delay) }
    }

    func check() async -> Bool? {
        let (wait, answer) = state.withLock {
            $0.checks += 1
            return ($0.wait, answers[min($0.checks, answers.count) - 1])
        }
        if let wait { try? await wait.clock.sleep(for: wait.delay) }
        switch hang {
        case .never:
            break
        case .untilCancelled:
            let (never, open) = AsyncStream<Void>.makeStream()
            for await _ in never {}
            open.finish()
            state.withLock { $0.cancelled += 1 }
        case .evenWhenCancelled:
            await withCheckedContinuation { continuation in
                state.withLock { $0.held.append(continuation) }
            }
        }
        state.withLock { $0.answered += 1 }
        return answer
    }

    func releaseFirst() {
        state.withLock {
            guard !$0.held.isEmpty else { return }
            $0.held.removeFirst().resume()
        }
    }

    func release() {
        state.withLock {
            for held in $0.held { held.resume() }
            $0.held = []
        }
    }
}

@MainActor final class Opened {
    var urls: [URL] = []
}

// ADR 0017 D42
@MainActor @Suite struct MeetingHearingTests {
    static let settings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")

    @Test func aCallAwaazMayNotHearSaysSoWithinSecondsAndOpensItsSettings() async throws {
        let grant = FakeGrant(false)
        let opened = Opened()
        try await MeetingCoordinatorTests().withCall(
            systemAudio: grant.check, open: { opened.urls.append($0) }
        ) { call in
            call.them.pause(3.1)
            call.you.pause(3.1)
            try await call.start()
            #expect(!call.meetings.callUnheard)
            call.play(through: 3.1)
            #expect(await eventually { call.meetings.callUnheard })
            #expect(grant.checks == 1)
            let recording = try #require(call.meetings.recording)
            let menu = MeetingMenu(
                phase: call.meetings.phase, callApps: [], failure: nil, calendar: .denied,
                hasMeetings: false, now: recording.startedAt,
                callUnheard: call.meetings.callUnheard)
            #expect(
                menu.items == [
                    .line("Recording Call call, 0:00"), .line("Awaaz can't hear the call."),
                    .audioSettings, .stop,
                ])
            #expect(opened.urls.isEmpty)
            call.meetings.openAudioSettings()
            #expect(opened.urls == [try #require(Self.settings)])
        }
    }

    @Test func theLineClearsOnceTheCallIsHeard() async throws {
        let grant = FakeGrant(false)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.them.say(2, loudness: 0.3)
            call.them.pause(1)
            call.you.pause(7)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { call.meetings.callUnheard })
            call.play(through: 7)
            #expect(await eventually { call.meetings.callHearing == .heard })
            #expect(!call.meetings.callUnheard)
            #expect(grant.checks == 1)
        }
    }

    @Test func aSilentCallAwaazMayHearNeverSaysIt() async throws {
        let grant = FakeGrant(true)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(30)
            call.you.pause(30)
            try await call.start()
            call.play(through: 30)
            #expect(await eventually { call.meetings.callHearing == .quiet })
            #expect(!call.meetings.callUnheard)
            #expect(grant.checks == 1, "one check for the whole silence")
        }
    }

    @Test func aCallThatHasSoundedIsNeverCheckedThroughLaterSilence() async throws {
        let grant = FakeGrant(false)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.say(2, loudness: 0.3)
            call.them.pause(12)
            call.them.say(2, loudness: 0.4)
            call.them.pause(3)
            call.you.pause(19)
            try await call.start()
            call.play(through: 19)
            try #require(await eventually { call.heard.count == 2 })
            #expect(call.meetings.callHearing == .heard)
            #expect(grant.checks == 0)
        }
    }

    @Test func aCheckThatNeverAnswersGivesUpWithoutTheLine() async throws {
        let grant = FakeGrant(false, hangs: .untilCancelled)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.you.pause(4)
            let idle = call.rig.clock.sleeping
            try await call.start()
            let resting = idle + 1
            try #require(await eventually { call.rig.clock.sleeping == resting })
            call.play(through: 4)
            try #require(await eventually { call.rig.clock.sleeping == resting + 1 })
            #expect(call.meetings.callHearing == .checking)
            await call.rig.clock.advance(by: MeetingCoordinator.grantCheckLimit)
            #expect(await eventually { call.meetings.callHearing == .quiet })
            #expect(!call.meetings.callUnheard)
        }
    }

    @Test func aCheckThatIgnoresBeingCancelledStillGivesUpAtTheLimit() async throws {
        let grant = FakeGrant(false, true, hangs: .evenWhenCancelled)
        defer { grant.release() }
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.you.pause(4)
            let idle = call.rig.clock.sleeping
            try await call.start()
            let resting = idle + 1
            try #require(await eventually { call.rig.clock.sleeping == resting })
            call.play(through: 4)
            try #require(await eventually { call.rig.clock.sleeping == resting + 1 })
            await call.rig.clock.advance(by: MeetingCoordinator.grantCheckLimit)
            #expect(await eventually { call.meetings.callHearing == .quiet })
            #expect(!call.meetings.callUnheard)
        }
    }

    @Test func aDeniedCheckWhoseToneStartsLateStillShowsTheLine() async throws {
        let grant = FakeGrant(false)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            let setup = 0.2
            let firstRender = 1.4
            grant.answers(
                after: .seconds(setup + firstRender + SystemAudioGrant.listen), on: call.rig.clock)
            call.them.pause(4)
            call.you.pause(4)
            let idle = call.rig.clock.sleeping
            try await call.start()
            let resting = idle + 1
            try #require(await eventually { call.rig.clock.sleeping == resting })
            call.play(through: 4)
            try #require(await eventually { call.rig.clock.sleeping == resting + 2 })
            await call.rig.clock.advance(by: .seconds(2))
            await call.rig.clock.advance(by: .milliseconds(100))
            #expect(await eventually { call.meetings.callUnheard })
        }
    }

    @Test func aLateAnswerForOneRecordingNeverReachesTheNext() async throws {
        let grant = FakeGrant(false, true, hangs: .evenWhenCancelled)
        defer { grant.release() }
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(9)
            call.you.pause(9)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { grant.checks == 1 })
            #expect(call.meetings.callHearing == .checking)
            await call.meetings.stop()
            try await call.start()
            call.play(through: 8)
            try #require(await eventually { grant.checks == 2 })
            #expect(call.meetings.callHearing == .checking)
            grant.releaseFirst()
            try #require(await eventually { grant.answered == 1 })
            grant.releaseFirst()
            #expect(
                await eventually { call.meetings.callHearing == .quiet },
                "the first recording's no is dropped, and the second's yes answers")
            #expect(!call.meetings.callUnheard)
        }
    }

    @Test func stoppingTheRecordingCancelsItsCheck() async throws {
        let grant = FakeGrant(false, hangs: .untilCancelled)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.you.pause(4)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { grant.checks == 1 })
            await call.meetings.stop()
            #expect(await eventually { grant.cancelled == 1 }, "the tone and the tap end with it")
        }
    }

    @Test func silenceThatArrivesAsTheRecordingStopsStartsNoCheck() async throws {
        let grant = FakeGrant(false)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(9)
            call.you.pause(9)
            try await call.start()
            call.play(through: 2)
            call.callTrack.holdStops()
            call.youTrack.holdStops()
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { !call.isRecording })
            call.play(through: 4)
            call.callTrack.releaseStops()
            call.youTrack.releaseStops()
            await stopping.value
            try await call.start()
            call.play(through: 8)
            try #require(await eventually { call.meetings.callUnheard })
            #expect(
                grant.checks == 1,
                "the zeros that reached three seconds after Stop played no tone; only the next recording's silence was checked"
            )
        }
    }

    @Test func theOtherSideSpeakingDuringTheCheckStopsItsTone() async throws {
        let grant = FakeGrant(false, hangs: .untilCancelled)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(3.5)
            call.them.say(1, loudness: 0.3)
            call.you.pause(4.5)
            try await call.start()
            call.play(through: 3.5)
            try #require(await eventually { grant.checks == 1 })
            call.play(through: 4.5)
            #expect(
                await eventually { grant.cancelled == 1 },
                "the tone and the tap stop once the call sounds")
            #expect(!call.meetings.callUnheard)
        }
    }

    @Test func aNoThatLandsAfterTheCallSoundsNeverShowsTheLine() async throws {
        let grant = FakeGrant(false, hangs: .evenWhenCancelled)
        defer { grant.release() }
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(3.5)
            call.them.say(1, loudness: 0.3)
            call.you.pause(4.5)
            let idle = call.rig.clock.sleeping
            try await call.start()
            let resting = idle + 1
            try #require(await eventually { call.rig.clock.sleeping == resting })
            call.play(through: 3.5)
            try #require(
                await eventually { grant.checks == 1 && call.rig.clock.sleeping == resting + 1 })
            call.play(through: 4.5)
            try #require(await eventually { call.meetings.callHearing != .checking })
            grant.release()
            try #require(await eventually { grant.answered == 1 })
            try #require(
                await eventually { call.rig.clock.sleeping == resting },
                "the check has ended and its answer, if any, has been taken")
            #expect(call.meetings.callHearing == .heard)
            #expect(!call.meetings.callUnheard)
        }
    }

    @Test func quittingCancelsTheCheck() async throws {
        let grant = FakeGrant(false, hangs: .untilCancelled)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.you.pause(4)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { grant.checks == 1 })
            let drain = try #require(call.meetings.drainAtQuit())
            #expect(
                await eventually { grant.cancelled == 1 },
                "the tone and the tap end as Quit begins, not two seconds later")
            await drain.value
            call.meetings.endAtQuit()
        }
    }

    @Test func theLineGoesWithTheRecording() async throws {
        let grant = FakeGrant(false)
        try await MeetingCoordinatorTests().withCall(systemAudio: grant.check) { call in
            call.them.pause(4)
            call.you.pause(4)
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { call.meetings.callUnheard })
            await call.meetings.stop()
            #expect(!call.meetings.callUnheard)
            #expect(
                MeetingMenu(
                    phase: call.meetings.phase, callApps: [], failure: nil, calendar: .denied,
                    hasMeetings: false, now: .now, callUnheard: call.meetings.callUnheard
                ).items.isEmpty)
        }
    }
}
