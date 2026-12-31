import AwaazMeetings
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz
@testable import AwaazSpeakers
@testable import AwaazStore

// ADR 0017 D55
@MainActor @Suite struct MeetingLiveNamesTests {
    nonisolated static let you = CalendarEvent.Attendee(
        name: "Mira Castellanos", email: "mira@kestrel.example", isYou: true)
    nonisolated static let tamsin = CalendarEvent.Attendee(
        name: "Tamsin Hale", email: "tamsin@orbitlabs.example")
    nonisolated static let ines = CalendarEvent.Attendee(
        name: "Ines Okafor", email: "ines@orbitlabs.example")

    nonisolated static let zoom = "us.zoom.xos"
    nonisolated static let link = URL(string: "https://zoom.us/j/4155550123")

    nonisolated static func oneOnOne(link: URL? = link) -> @Sendable (Date) -> [CalendarEvent] {
        { start in
            [
                CalendarEvent(
                    title: "Tamsin and Mira", start: start.addingTimeInterval(-60),
                    end: start.addingTimeInterval(1800), origin: .own, url: link,
                    attendees: [you, tamsin])
            ]
        }
    }

    nonisolated static func threeOfUs() -> @Sendable (Date) -> [CalendarEvent] {
        { start in
            [
                CalendarEvent(
                    title: "Three of us", start: start.addingTimeInterval(-60),
                    end: start.addingTimeInterval(1800), origin: .own, url: link,
                    attendees: [you, tamsin, ines])
            ]
        }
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
        let calendar = FakeCalendar(access: .granted, events: Self.oneOnOne())
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar, callApps: [Self.zoom]
        ) { call in
            threeCallLines(call)
            try await call.start(app: Self.zoom)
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
        let calendar = FakeCalendar(access: .granted, events: Self.threeOfUs())
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar, callApps: [Self.zoom]
        ) { call in
            threeCallLines(call)
            try await call.start(app: Self.zoom)
            try #require(await eventually { call.meetings.eventContext != nil })
            call.play(through: 26)
            try #require(
                await eventually { shown(call) == ["Speaker 1", "Speaker 2", "Speaker 1"] })
            await call.meetings.stop()
            #expect(call.transcript?.speakers.map(\.name) == [nil, nil])
        }
    }

    private func withTalkOfThree(
        _ voices: FakeVoices, _ body: (FakeCall) async throws -> Void
    ) async throws {
        let said = [
            30: "the build is green", 40: "thanks Tamsin", 25: "the notes are out",
            35: "the rest can wait",
        ]
        let recognizer = FakeRecognizer(
            takes: ["hello there"],
            hears: { said[Int((($0.map(abs).max() ?? 0) * 100).rounded())] ?? "" })
        let calendar = FakeCalendar(access: .granted, events: Self.threeOfUs())
        try await MeetingCoordinatorTests().withCall(
            recognizer: recognizer, voices: { voices.startUp() },
            releaseHolds: { voices.releaseHolds() }, calendar: calendar, callApps: [Self.zoom]
        ) { call in
            threeCallLines(call)
            try await call.start(app: Self.zoom)
            try #require(await eventually { call.meetings.eventContext != nil })
            call.play(through: 26)
            try #require(
                await eventually { shown(call) == ["Speaker 1", "Speaker 2", "Speaker 1"] })
            try await body(call)
        }
    }

    // ADR 0016 D18
    // ADR 0017 D72
    @Test func aCallOfSeveralWhoseEndSortFailsStillReadsTheTalkForNames() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0], finishFails: true, tellsVoices: true)
        try await withTalkOfThree(voices) { call in
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.speakers.map(\.name) == [nil, nil])
            #expect(transcript.speakers.map(\.clue?.name) == ["Tamsin Hale", nil])
        }
    }

    // ADR 0016 D18
    // ADR 0017 D72
    @Test func aCallOfSeveralWhoseVoicePassDiesMidCallStillReadsTheTalkForNames() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0], failsAfter: 3, tellsVoices: true)
        try await withTalkOfThree(voices) { call in
            call.them.say(2, loudness: 0.35)
            call.them.pause(3)
            call.you.pause(5)
            call.play(through: 31)
            try #require(
                await eventually {
                    call.lines.count == 4 && !call.meetings.hasRunningSpeakerWorker
                })
            #expect(call.isRecording, "the pass is gone before the call ends")
            #expect(voices.log == ["added", "added", "added", "failed"])
            await call.meetings.stop()
            #expect(voices.finishes == 0)
            let transcript = try #require(call.transcript)
            #expect(transcript.meeting.state == .ready)
            #expect(transcript.lines.map { $0.speakerID != nil } == [true, true, true, false])
            #expect(transcript.speakers.map(\.name) == [nil, nil])
            #expect(transcript.speakers.map(\.clue?.name) == ["Tamsin Hale", nil])
        }
    }

    @Test func anEventWithNoCallLinkNamesNoOne() async throws {
        let voices = FakeVoices(speakers: [0, 0, 0], tellsVoices: true)
        let calendar = FakeCalendar(access: .granted, events: Self.oneOnOne(link: nil))
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            calendar: calendar, callApps: [Self.zoom]
        ) { call in
            threeCallLines(call)
            try await call.start(app: Self.zoom)
            try #require(await eventually { call.meetings.eventContext != nil })
            #expect(call.meetings.eventContext?.invited == nil)
            call.play(through: 26)
            try #require(
                await eventually {
                    callRows(call).count == 3
                        && callRows(call).allSatisfy { $0.voice?.holds == true }
                })
            #expect(shown(call) == ["Speaker 1", "Speaker 1", "Speaker 1"])
            await call.meetings.stop()
            #expect(call.transcript?.speakers.map(\.name) == [nil])
        }
    }

    // ADR 0013 D424
    @Test func anInviteeAloneNamesTheSavedLinesWithNoSortAndNoMarks() async throws {
        let calendar = FakeCalendar(access: .granted, events: Self.oneOnOne())
        let starved = DispatchSemaphore(value: 0)
        defer { starved.signal() }
        try await MeetingCoordinatorTests().withCall(
            voices: {
                if !starved.waitForRealWork() {
                    Issue.record("the held voice load was never let go")
                }
                return nil
            },
            calendar: calendar, callApps: [Self.zoom]
        ) { call in
            threeCallLines(call)
            try await call.start(app: Self.zoom)
            try #require(await eventually { call.meetings.eventContext?.invited == "Tamsin Hale" })
            call.play(through: 26)
            try #require(await eventually { callRows(call).count == 3 })
            #expect(shown(call) == Array(repeating: "Tamsin Hale", count: 3))
            starved.signal()
            #expect(await eventually { !call.meetings.hasRunningSpeakerWorker })
            await call.meetings.stop()
            let transcript = try #require(call.transcript)
            #expect(transcript.speakers.map(\.name) == ["Tamsin Hale"])
            #expect(transcript.speakers.map(\.nameSource) == [.calendar])
            let calls = transcript.lines.filter { $0.track == .call }
            #expect(calls.count == 3)
            #expect(calls.allSatisfy { $0.speakerID == transcript.speakers.first?.id })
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
    @Test func meetThenAVoiceprintThenTheCalendarName() {
        let live = Self.heard([([1, 0, 0], 0), ([0, 1, 0], 100)])
        var excerpt = Self.excerpt([10, 110])
        let cy = Voiceprint(name: "Cy Lindqvist", embedding: [0, 1, 0], speech: 60)
        _ = excerpt.label(by: live, voiceprints: [cy])
        let invited = excerpt.invite("Tamsin Hale")
        #expect(invited)
        #expect(
            excerpt.rows.map(\.name) == ["Tamsin Hale", "Cy Lindqvist"],
            "the voiceprint names its own voice, the calendar only the voice nothing named")
        var row = excerpt.rows[1]
        row.settled = "Odile Brun"
        #expect(row.name == "Odile Brun")
    }

    // ADR 0016 D26
    @Test func aVoiceprintOfTheInviteeKeepsTheCalendarFromNamingAnotherVoice() {
        let live = Self.heard([([1, 0, 0], 0), ([0, 1, 0], 100)])
        var excerpt = Self.excerpt([10, 110])
        let tamsin = Voiceprint(name: "Tamsin Hale", embedding: [0, 1, 0], speech: 60)
        let invited = excerpt.invite("Tamsin Hale")
        #expect(invited)
        #expect(excerpt.rows.map(\.name) == ["Tamsin Hale", "Tamsin Hale"])
        _ = excerpt.label(by: live, voiceprints: [tamsin])
        #expect(excerpt.rows.map(\.name) == [nil, "Tamsin Hale"])
    }

    // ADR 0017 D55
    @Test func onceMeetNamesALineTheCalendarNamesNoOther() {
        var excerpt = Self.excerpt([10, 110])
        let invited = excerpt.invite("Tamsin Hale")
        #expect(invited)
        let named = excerpt.name(
            by: MeetMarks([MeetMarks.Mark(name: "Tam Hale", start: 10, end: 11)]))
        #expect(named)
        #expect(excerpt.rows.map(\.name) == ["Tam Hale", nil])
        excerpt.add([
            HeardLine(track: .call, start: 200, end: 201, words: [], text: "hi", level: 0.2)
        ])
        #expect(excerpt.rows.map(\.name) == ["Tam Hale", nil, nil])
    }

    // ADR 0017 D55
    @Test func meetsRosterLeavesTheCalendarNameOnlyForOneOtherPerson() {
        var meet = MeetSignals()
        #expect(SpeakerNameOrder.invited("Tamsin Hale", meet: nil) == "Tamsin Hale")
        #expect(SpeakerNameOrder.invited("Tamsin Hale", meet: meet) == "Tamsin Hale")
        meet.list([MeetingConversation.you, "Tam Hale"], code: nil)
        #expect(SpeakerNameOrder.invited("Tamsin Hale", meet: meet) == "Tamsin Hale")
        meet.list([MeetingConversation.you, "Tam Hale", "Ines Okafor"], code: nil)
        #expect(SpeakerNameOrder.invited("Tamsin Hale", meet: meet) == nil)
        meet.list([MeetingConversation.you, "Tam Hale"], code: nil)
        #expect(
            SpeakerNameOrder.invited("Tamsin Hale", meet: meet) == nil,
            "anyone the call ever listed counts")
    }
}
