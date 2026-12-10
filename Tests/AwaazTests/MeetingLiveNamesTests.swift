import AwaazMeetings
import AwaazStore
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazSpeakers

// ADR 0017 D55
@MainActor @Suite struct MeetingLiveNamesTests {
    nonisolated static let you = CalendarEvent.Attendee(
        name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
    nonisolated static let tamsin = CalendarEvent.Attendee(
        name: "Tamsin Hale", email: "tamsin@orbitlabs.example")

    nonisolated static func oneOnOne(_ start: Date) -> [CalendarEvent] {
        [
            CalendarEvent(
                title: "Tamsin and Mira", start: start.addingTimeInterval(-60),
                end: start.addingTimeInterval(1800), origin: .own, attendees: [you, tamsin])
        ]
    }

    private func callRows(_ call: FakeCall) -> [MeetingExcerpt.Row] {
        call.meetings.excerpt.rows.filter { $0.content.track == .call }
    }

    private func shown(_ call: FakeCall) -> [String] {
        callRows(call).map {
            MeetingPanelRow.speaker(of: $0, on: .call, names: ShortNames([])).shown
        }
    }

    private func threeCallLines(_ call: FakeCall) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.4)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.25)
        call.them.pause(15)
        call.you.pause(27)
    }

    @Test func aCallWithOneOtherInviteeNamesEveryCallLineLiveAndInTheSavedMeeting() async throws {
        let voices = FakeVoices(speakers: [0, 0, 0], tellsVoices: true)
        let calendar = FakeCalendar(access: .granted, events: Self.oneOnOne)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar
        ) { call in
            threeCallLines(call)
            try await call.start()
            try #require(await eventually { call.meetings.eventContext != nil })
            #expect(call.meetings.eventContext?.invited == "Tamsin Hale")
            call.play(through: 3.5)
            try #require(await eventually { callRows(call).count == 1 })
            #expect(
                shown(call) == ["Tamsin Hale"], "the first line is named before any voice is sorted"
            )
            call.play(through: 26)
            try #require(
                await eventually {
                    callRows(call).count == 3
                        && callRows(call).allSatisfy { $0.voice?.holds == true }
                })
            #expect(shown(call) == Array(repeating: "Tamsin Hale", count: 3))
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.speakers.map(\.name) == ["Tamsin Hale"])
            #expect(transcript.speakers.map(\.nameSource) == [.calendar])
            let calls = transcript.lines.filter { $0.track == .call }
            #expect(calls.allSatisfy { $0.speakerID == transcript.speakers.first?.id })
        }
    }

    @Test func aCallWithTwoOtherInviteesNamesNoOneFromTheCalendar() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0], tellsVoices: true)
        let ines = CalendarEvent.Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example")
        let calendar = FakeCalendar(access: .granted) { start in
            [
                CalendarEvent(
                    title: "Three of us", start: start.addingTimeInterval(-60),
                    end: start.addingTimeInterval(1800), origin: .own,
                    attendees: [Self.you, Self.tamsin, ines])
            ]
        }
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar
        ) { call in
            threeCallLines(call)
            try await call.start()
            #expect(await eventually { call.meetings.eventContext != nil })
            call.play(through: 26)
            #expect(await eventually { shown(call) == ["Speaker 1", "Speaker 2", "Speaker 1"] })
            await call.meetings.stop()
            #expect(call.transcript?.speakers.map(\.name) == [nil, nil])
        }
    }

    static func heard(_ voices: [(embedding: [Float], start: Double)]) -> LiveVoices {
        var live = LiveVoices()
        for voice in voices {
            var at = voice.start
            while at < voice.start + 40 {
                let weights = (0..<4).map { _ in [Float(1), 0, 0] }
                live.take(
                    WindowAnalysis(
                        SegmentationOutput(
                            logProbs: [], speakerWeights: [weights], numChunks: 1, numFrames: 4,
                            numSpeakers: 3, chunkOffsets: [at], frameDuration: 0.5),
                        [
                            TimedEmbedding(
                                chunkIndex: 0, speakerIndex: 0, startFrame: 0, endFrame: 4,
                                frameWeights: [], startTime: 0, endTime: 0,
                                embedding256: voice.embedding, rho128: [])
                        ]))
                at += 2
            }
        }
        return live
    }

    static func excerpt(_ starts: [Double]) -> MeetingExcerpt {
        var excerpt = MeetingExcerpt()
        excerpt.add(
            starts.map {
                HeardLine(
                    track: .call, start: $0, end: $0 + 1, words: [], text: "hello", level: 0.2)
            })
        return excerpt
    }

    // ADR 0016 D26
    @Test func aVoiceprintNamesTheLinesOfTheVoiceItMatches() {
        let live = Self.heard([([1, 0, 0], 0), ([0, 1, 0], 100)])
        var excerpt = Self.excerpt([10, 110])
        let cy = Voiceprint(name: "Cy Lindqvist", embedding: [0, 1, 0], speech: 60)
        let labelled = excerpt.label(by: live, voiceprints: [cy])
        #expect(labelled)
        #expect(excerpt.rows.map(\.name) == [nil, "Cy Lindqvist"])
        #expect(
            excerpt.rows.map {
                MeetingPanelRow.speaker(of: $0, on: .call, names: ShortNames([])).shown
            } == ["Speaker 1", "Cy Lindqvist"])
    }

    // ADR 0016 D26
    @Test func meetThenTheCalendarThenAVoiceprintName() {
        let live = Self.heard([([0, 1, 0], 0)])
        var excerpt = Self.excerpt([10, 20])
        let cy = Voiceprint(name: "Cy Lindqvist", embedding: [0, 1, 0], speech: 60)
        _ = excerpt.label(by: live, voiceprints: [cy])
        #expect(excerpt.rows.map(\.name) == ["Cy Lindqvist", "Cy Lindqvist"])
        let invited = excerpt.invite("Tamsin Hale")
        #expect(invited)
        #expect(excerpt.rows.map(\.name) == ["Tamsin Hale", "Tamsin Hale"])
        var row = excerpt.rows[0]
        row.settled = "Odile Brun"
        #expect(row.name == "Odile Brun")
    }

    // ADR 0016 D26
    @Test func aVoiceprintNeverGivesTheInviteesNameToAVoice() {
        let live = Self.heard([([0, 1, 0], 0)])
        var excerpt = Self.excerpt([10])
        let cy = Voiceprint(name: "Cy Lindqvist", embedding: [0, 1, 0], speech: 60)
        _ = excerpt.invite("Cy Lindqvist")
        _ = excerpt.label(by: live, voiceprints: [cy])
        #expect(excerpt.rows.map(\.voiceprint) == [nil], "the name is the invitee's already")
    }
}
