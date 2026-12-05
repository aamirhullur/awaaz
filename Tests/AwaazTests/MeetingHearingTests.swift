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

    private let answer: Bool?
    private let hang: Hang
    private let count = Mutex(0)
    private let held = Mutex<CheckedContinuation<Void, Never>?>(nil)

    init(_ answer: Bool?, hangs hang: Hang = .never) {
        self.answer = answer
        self.hang = hang
    }

    var checks: Int { count.withLock { $0 } }

    func check() async -> Bool? {
        count.withLock { $0 += 1 }
        switch hang {
        case .never:
            break
        case .untilCancelled:
            let (never, open) = AsyncStream<Void>.makeStream()
            for await _ in never {}
            open.finish()
        case .evenWhenCancelled:
            await withCheckedContinuation { continuation in
                held.withLock { $0 = continuation }
            }
        }
        return answer
    }

    func release() {
        held.withLock {
            $0?.resume()
            $0 = nil
        }
    }
}

@MainActor final class Opened {
    var urls: [URL] = []
}

// ADR 0017 D25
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
                phase: call.meetings.phase, callApps: [], failure: nil, now: recording.startedAt,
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
        let grant = FakeGrant(false, hangs: .evenWhenCancelled)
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
                    phase: call.meetings.phase, callApps: [], failure: nil, now: .now,
                    callUnheard: call.meetings.callUnheard
                ).items.isEmpty)
        }
    }
}
