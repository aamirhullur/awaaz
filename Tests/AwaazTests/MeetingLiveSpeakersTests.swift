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

    private func page(_ call: FakeCall) -> [String] {
        guard let transcript = call.transcript else { return [] }
        return MeetingConversation(transcript).turns.flatMap { turn in
            turn.lines.filter { $0.track == .call }.map { _ in turn.speaker }
        }
    }

    private func panelHolds(_ call: FakeCall, _ speakers: [String]) async -> Bool {
        await eventually {
            shown(call) == speakers && callRows(call).allSatisfy { $0.voice?.holds == true }
        }
    }

    // ADR 0016 D28
    @Test func theMeetingPageReadsTheSpeakersThePanelShowsWhileTheCallRecords() async throws {
        let voices = FakeVoices(speakers: [1, 0, 1], tellsVoices: true)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() }
        ) { call in
            threeCallLines(call, quietAfter: 15)
            try await call.start()
            call.play(through: 26)
            try #require(await panelHolds(call, ["Speaker 1", "Speaker 2", "Speaker 1"]))
            #expect(
                await eventually { page(call) == ["Speaker 1", "Speaker 2", "Speaker 1"] },
                "the meeting page reads each call line's speaker as the panel shows it")
            #expect(call.transcript?.meeting.state == .recording)
            await call.meetings.stop()
        }
    }

    // ADR 0016 D28
    @Test func aMeetingEndedAtQuitKeepsTheSpeakersThePanelShowed() async throws {
        let voices = FakeVoices(speakers: [1, 0, 1], tellsVoices: true)
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() }
        ) { call in
            threeCallLines(call, quietAfter: 15)
            try await call.start()
            call.play(through: 26)
            try #require(await panelHolds(call, ["Speaker 1", "Speaker 2", "Speaker 1"]))
            call.meetings.endAtQuit()
            #expect(call.transcript?.meeting.state == .interrupted)
            #expect(
                page(call) == ["Speaker 1", "Speaker 2", "Speaker 1"],
                "a meeting the app stopped mid-call keeps the speakers its panel showed")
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

    // ADR 0016 D28
    @Test func theStoredSpeakersAreTheOnesEachLineShows() {
        var excerpt = MeetingExcerpt()
        let lines = (0..<4).map { index in
            HeardLine(
                track: .call, start: Double(index), end: Double(index) + 1, words: [],
                text: "line", level: 0.2, phrase: nil)
        }
        excerpt.add(lines, stored: [10, 11, 12, 13])
        var shown = excerpt.shown
        #expect(shown.lines.isEmpty, "a line no voice has labelled stays Them")
        var rows = excerpt.rows
        rows[0].voice = LiveSpeakers.Label(speaker: 2, holds: true)
        rows[1].voice = LiveSpeakers.Label(speaker: 1, holds: false)
        rows[2].voice = LiveSpeakers.Label(speaker: 2, holds: true)
        rows[2].voiceprint = "Odile Brun"
        rows[3].voice = LiveSpeakers.Label(speaker: 2, holds: true)
        shown = ShownSpeakers()
        for row in rows { shown.add(row.stored, number: row.voice?.speaker, name: row.naming) }
        var ids: [ShownSpeakers.Speaker: UUID] = [:]
        let kept = shown.kept(&ids, reading: 1)
        let byID = Dictionary(uniqueKeysWithValues: kept.speakers.map { ($0.id, $0) })
        let read = [10, 11, 12, 13].map { line in
            kept.lines[Int64(line)].flatMap { byID[$0] }.map {
                MeetingConversation.name($0)
            }
        }
        #expect(read == ["Speaker 2", "Speaker 1", "Odile Brun", "Speaker 2"])
        #expect(kept.speakers.map(\.label) == [1, 2, 3])
        #expect(kept.speakers.last?.nameSource == .voiceprint)
        #expect(
            shown.kept(&ids, reading: 1) == kept,
            "a speaker keeps its id from one write to the next")
    }

    // ADR 0016 D18
    @Test func meetMarksWithNoEndSortNameTheirLinesAndTheOthersKeepThePanelsSpeakers() async throws
    {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-live-speakers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        let started = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let meeting = MeetingRecord(
            startedAt: started, title: "Standup", appBundleID: "company.thebrowser.Browser",
            appName: "Arvia", state: .recording, locale: "en-US")
        try store.createMeeting(meeting)
        let lines = try (0..<4).map { index in
            try store.appendLine(
                to: meeting.id, track: .call, start: Double(index) * 3,
                end: Double(index) * 3 + 2, heard: "x", text: "X")
        }
        let one = MeetingSpeakerRecord(label: 1)
        let two = MeetingSpeakerRecord(label: 2)
        let odile = MeetingSpeakerRecord(label: 3, name: "Odile Brun", nameSource: .voiceprint)
        try store.keepLiveSpeakers(
            of: meeting.id, reading: 1, speakers: [one, two, odile],
            lines: [lines[0]: one.id, lines[1]: two.id, lines[2]: odile.id])
        try store.endMeeting(id: meeting.id, at: started.addingTimeInterval(20), state: .sorting)
        await MeetingCoordinator.completeSorting(
            of: meeting.id, with: nil,
            marks: MeetMarks([.init(name: "Bram Kessler", start: 3, end: 5)]),
            in: store)
        let transcript = try #require(try store.meeting(id: meeting.id))
        #expect(transcript.meeting.state == .ready)
        let speakers = Dictionary(uniqueKeysWithValues: transcript.speakers.map { ($0.id, $0) })
        #expect(
            transcript.lines.map {
                $0.speakerID.flatMap { speakers[$0] }.map(MeetingConversation.name)
            }
                == ["Speaker 1", "Bram Kessler", "Odile Brun", nil],
            "Meet names the line it marked; every other line reads as the panel last showed it")
        #expect(transcript.speakers.first { $0.name == "Bram Kessler" }?.nameSource == .meet)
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
