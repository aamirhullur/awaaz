import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D384
@MainActor @Suite struct SavedCardTests {
    nonisolated struct Summary: Sendable, CustomTestStringConvertible {
        let minutes: Double
        let screens: Int
        let marks: Int
        let text: String
        var testDescription: String { text }
    }

    nonisolated static let summaries: [Summary] = [
        Summary(minutes: 46, screens: 23, marks: 3, text: "46 min, 23 screens, 3 marked"),
        Summary(minutes: 46, screens: 0, marks: 3, text: "46 min, 3 marked"),
        Summary(minutes: 46, screens: 23, marks: 0, text: "46 min, 23 screens"),
        Summary(minutes: 46, screens: 1, marks: 1, text: "46 min, 1 screen, 1 marked"),
        Summary(minutes: 0.3, screens: 0, marks: 0, text: "Under a minute"),
        Summary(minutes: 1.5, screens: 0, marks: 0, text: "2 min"),
        Summary(minutes: 60, screens: 0, marks: 0, text: "1 h"),
        Summary(minutes: 128, screens: 0, marks: 2, text: "2 h 8 min, 2 marked"),
    ]

    @Test(arguments: summaries)
    func theSummaryShowsOnlyWhatTheMeetingHas(_ expected: Summary) {
        let saved = SavedMeeting(
            id: UUID(), duration: expected.minutes * 60, screens: expected.screens,
            marks: expected.marks)
        #expect(saved.summary == expected.text)
    }

    @Test(arguments: [false, true])
    func aCallReportsItsSavedMeetingOnceItIsReady(sorted: Bool) async throws {
        let voices = sorted ? FakeVoices(speakers: [0]) : nil
        try await MeetingCoordinatorTests().withCall(voices: { voices }) { call in
            var saved: [SavedMeeting] = []
            var phaseWhenSaved: [MeetingCoordinator.Phase] = []
            call.meetings.saved = { [meetings = call.meetings] in
                saved.append($0)
                phaseWhenSaved.append(meetings.phase)
            }
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.you.pause(6)
            try await call.start()
            let id = try #require(call.meeting)
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 })
            await call.meetings.mark()
            await call.meetings.mark()
            #expect(saved.isEmpty)
            await call.meetings.stop()
            #expect(call.transcript?.meeting.state == .ready)
            #expect(saved.map(\.id) == [id])
            #expect(saved.first?.marks == 2)
            #expect(saved.first?.screens == 0)
            #expect((saved.first?.duration ?? -1) >= 0)
            #expect(phaseWhenSaved == [.idle], "the card shows once the call is over")
        }
    }

    @Test func aCallTheAppQuitInIsNeverReportedSaved() async throws {
        let voices = FakeVoices(speakers: [0])
        try await MeetingCoordinatorTests().withCall(voices: { voices }) { call in
            var saved: [SavedMeeting] = []
            call.meetings.saved = { saved.append($0) }
            call.them.pause(0.5)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3.5)
            call.you.pause(6)
            voices.holdFinish()
            defer { voices.releaseFinish() }
            try await call.start()
            call.play(through: 4)
            try #require(await eventually { call.lines.count == 1 && voices.added.count == 1 })
            let stopping = Task { await call.meetings.stop() }
            try #require(await eventually { voices.finishWaits })
            call.meetings.endAtQuit()
            voices.releaseFinish()
            await stopping.value
            #expect(saved.isEmpty)
        }
    }
}

// ADR 0011 D383
@MainActor @Suite struct CardHoldTests {
    @Test func theHoldEndsOnceAfterItsTime() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .milliseconds(7999))
        #expect(ended == 0)
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { ended == 1 })
        #expect(!hold.isHolding)
        #expect(clock.woken == 1, "one sleep, no polling")
    }

    @Test func thePointerOnTheCardPausesTheHoldAndItRunsOnForWhatIsLeft() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .seconds(5))
        hold.isPointerOn = true
        #expect(await eventually { clock.sleeping == 0 })
        await clock.advance(by: .seconds(60))
        #expect(ended == 0)
        hold.isPointerOn = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .milliseconds(2999))
        #expect(ended == 0)
        await clock.advance(by: .milliseconds(1))
        #expect(await eventually { ended == 1 })
    }

    @Test func aCardShownUnderThePointerWaitsForItToLeave() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.isPointerOn = true
        hold.start(.seconds(8))
        await clock.advance(by: .seconds(30))
        #expect(ended == 0)
        #expect(clock.sleeping == 0)
        hold.isPointerOn = false
        #expect(await eventually { clock.sleeping == 1 })
        await clock.advance(by: .seconds(8))
        #expect(await eventually { ended == 1 })
    }

    @Test func aCancelledHoldNeverEnds() async {
        let clock = TestClock()
        defer { clock.stop() }
        let hold = CardHold(clock: clock)
        var ended = 0
        hold.ends = { ended += 1 }
        hold.start(.seconds(8))
        #expect(await eventually { clock.sleeping == 1 })
        hold.cancel()
        #expect(await eventually { clock.sleeping == 0 })
        await clock.advance(by: .seconds(20))
        hold.isPointerOn = true
        hold.isPointerOn = false
        await clock.advance(by: .seconds(20))
        #expect(ended == 0)
    }
}
