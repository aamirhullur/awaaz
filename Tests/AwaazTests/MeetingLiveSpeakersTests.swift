import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

// ADR 0016 D25
@MainActor @Suite struct MeetingLiveSpeakersTests {
    private func callRows(_ call: FakeCall) -> [MeetingExcerpt.Row] {
        call.meetings.excerpt.rows.filter { $0.content.track == .call }
    }

    private func shown(_ call: FakeCall) -> [String] {
        callRows(call).map {
            MeetingPanelRow.speaker(of: $0, on: .call, names: ShortNames([])).shown
        }
    }

    private func threeCallLines(_ call: FakeCall, quietAfter: Double) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.4)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.25)
        call.them.pause(quietAfter)
        call.you.pause(12 + quietAfter)
    }

    @Test func callLinesReadTheirSpeakerBeforeTheCallEndsAsTheSavedMeetingDoes() async throws {
        let voices = FakeVoices(speakers: [1, 0, 1], tellsVoices: true)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() }
        ) { call in
            threeCallLines(call, quietAfter: 15)
            try await call.start()
            call.play(through: 26)
            try #require(
                await eventually { shown(call) == ["Speaker 1", "Speaker 2", "Speaker 1"] })
            try #require(
                await eventually { callRows(call).allSatisfy { $0.voice?.holds == true } },
                "the settled silence after the last line lets every window over it run")
            let silences = voices.silences
            #expect(!silences.isEmpty)
            #expect(silences == silences.sorted(), "silence is offered forward only")
            for piece in voices.added {
                #expect(
                    !silences.contains { $0 > piece.start + 1e-6 && $0 < piece.end },
                    "no silence is offered over a stretch of call audio")
            }
            let offers = voices.offers
            for (index, silence) in offers.enumerated() where silence.start == silence.end {
                #expect(
                    offers[(index + 1)...].allSatisfy { $0.start >= silence.start - 1e-6 },
                    "no audio offered after a silence starts before it, where the pass would drop it"
                )
            }
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            let label = Dictionary(
                uniqueKeysWithValues: transcript.speakers.map { ($0.id, $0.label) })
            #expect(
                transcript.lines.filter { $0.track == .call }.map {
                    $0.speakerID.flatMap { label[$0] }
                } == [1, 2, 1], "the saved meeting numbers the speakers as the panel showed")
        }
    }

    @Test func aLineNoVoiceHasLabelledYetReadsThem() async throws {
        let voices = FakeVoices(speakers: [nil, nil, nil], tellsVoices: true)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() }
        ) { call in
            threeCallLines(call, quietAfter: 15)
            try await call.start()
            call.play(through: 26)
            try #require(
                await eventually {
                    callRows(call).count == 3
                        && callRows(call).allSatisfy { $0.voice?.holds == true }
                })
            #expect(shown(call) == ["Them", "Them", "Them"])
            await call.meetings.stop()
        }
    }

    @Test func aMeetNameReadsBeforeALiveSpeaker() {
        var excerpt = MeetingExcerpt()
        excerpt.add([
            HeardLine(
                track: .call, start: 0, end: 1, words: [], text: "hello", level: 0.2, phrase: nil)
        ])
        var row = excerpt.rows[0]
        row.voice = LiveSpeakers.Label(speaker: 2, holds: true)
        #expect(
            MeetingPanelRow.speaker(of: row, on: .call, names: ShortNames([])).shown == "Speaker 2")
        row.settled = "Odile Brun"
        #expect(
            MeetingPanelRow.speaker(of: row, on: .call, names: ShortNames(["Odile Brun"])).shown
                == "Odile")
        #expect(MeetingPanelRow.speaker(of: row, on: .you, names: ShortNames([])).shown == "You")
    }
}
