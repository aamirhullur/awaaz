import AwaazCore
import AwaazRemote
import AwaazSpeakers
import AwaazTestSupport
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazMeetings
@testable import AwaazStore

// ADR 0017 D43
@MainActor @Suite struct MeetNamingTests {
    static let browser = "com.google.Chrome"
    static let bothApps: Set<String> = [browser, FakeCall.app]

    private func threeCallLines(_ call: FakeCall) {
        call.them.pause(0.5)
        call.them.say(2, loudness: 0.3)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.4)
        call.them.pause(2.5)
        call.them.say(2, loudness: 0.25)
        call.them.pause(3)
        call.you.pause(3)
        call.you.say(1.5, loudness: 0.2)
        call.you.pause(10)
    }

    private func speakers(_ call: FakeCall) -> [String] {
        call.transcript.map { transcript in
            MeetingConversation(transcript).turns.flatMap { turn in
                turn.lines.map { _ in turn.speaker }
            }
        } ?? []
    }

    // ADR 0017 D47
    private func mark(
        _ call: FakeCall, _ turns: [(String, Double, Double)], late: Double = 0.3
    ) async throws {
        guard !turns.isEmpty else { return }
        let start = try #require(call.meetings.recording).startedAt
        let meet = call.meetings.meet
        func time(_ seconds: Double) -> Int64 {
            Int64(((start.timeIntervalSince1970 + seconds + late) * 1000).rounded())
        }
        func arrival(_ seconds: Double) -> Date {
            start.addingTimeInterval(max(seconds, call.played - call.recordedFrom) + late)
        }
        await AppClock.freeze(at: start) {
            meet.receive(
                .roster(
                    names: ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"],
                    code: "abc-defg-hij"),
                call: 1)
        }
        for (name, from, to) in turns {
            await AppClock.freeze(at: arrival(from)) {
                meet.receive(.speaking(name: name, start: time(from)), call: 1)
            }
            await AppClock.freeze(at: arrival(to)) {
                meet.receive(.stopped(name: name, end: time(to)), call: 1)
            }
        }
    }

    private static let turns = [
        ("Tamsin Rook", 0.5, 2.5), ("Odile Fenwick", 5.0, 7.0), ("Tamsin Rook", 9.5, 11.5),
    ]

    private func record(
        app: String = browser, voices: FakeVoices?, turns: [(String, Double, Double)] = turns,
        in call: FakeCall
    ) async throws {
        let base = call.them.at
        threeCallLines(call)
        try await call.start(app: app)
        try await mark(call, turns)
        call.play(through: base + 14.5)
        try #require(await eventually { call.lines.count == 4 })
        if let voices { try #require(await eventually { voices.added.count == 3 }) }
        await call.meetings.stop()
        #expect(call.transcript?.meeting.state == .ready)
    }

    private func rename(_ label: Int, to name: String, in call: FakeCall) throws {
        let transcript = try #require(call.transcript)
        let speaker = try #require(transcript.speakers.first { $0.label == label })
        let page = MeetingsModel(center: NotificationCenter())
        page.store = call.rig.store
        page.open(transcript.meeting.id)
        page.rename(.speaker(speaker.id), to: name, undo: UndoManager())
    }

    @Test func eachVoiceOfABrowserCallTakesTheNameMeetMarkedOverItsLines() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            callApps: [Self.browser]
        ) { call in
            try await record(voices: voices, in: call)
            let transcript = try #require(call.transcript)
            #expect(speakers(call) == ["Tamsin Rook", "You", "Odile Fenwick", "Tamsin Rook"])
            #expect(transcript.speakers.map(\.nameSource) == [.meet, .meet])
            #expect(transcript.speakers.map(\.label) == [1, 2])
            let stored = try #require(try call.rig.store.storedMeeting(id: transcript.meeting.id))
            #expect(
                Set(stored.names.map(\.name))
                    == ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"])
            #expect(stored.marks.map(\.name) == ["Tamsin Rook", "Odile Fenwick", "Tamsin Rook"])
        }
    }

    @Test func aVoiceKeepsItsNameOnALineMeetMarkedMostlyForSomeoneElse() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0, 1])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            callApps: [Self.browser]
        ) { call in
            threeCallLines(call)
            call.them.say(2, loudness: 0.3)
            call.them.pause(3)
            call.you.pause(5)
            try await call.start(app: Self.browser)
            try await mark(
                call, Self.turns + [("Odile Fenwick", 14.5, 15.0), ("Tamsin Rook", 15.0, 17)])
            call.play(through: 19.5)
            try #require(await eventually { call.lines.count == 5 && voices.added.count == 4 })
            await call.meetings.stop()
            #expect(
                speakers(call)
                    == ["Tamsin Rook", "You", "Odile Fenwick", "Tamsin Rook", "Odile Fenwick"],
                "the last line's marks say Tamsin, its voice says Odile")
        }
    }

    @Test func withoutSpeakerModelsEachLineTakesItsOwnMeetName() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: [Self.browser]) { call in
            try await record(voices: nil, in: call)
            #expect(speakers(call) == ["Tamsin Rook", "You", "Odile Fenwick", "Tamsin Rook"])
            #expect(call.transcript?.speakers.map(\.name) == ["Tamsin Rook", "Odile Fenwick"])
        }
    }

    @Test func aBrowserCallKeepsItsRosterWhenMeetMarkedNoOneSpeaking() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: [Self.browser]) { call in
            threeCallLines(call)
            try await call.start(app: Self.browser)
            call.meetings.meet.receive(
                .roster(names: ["Odile Fenwick", "You"], code: "abc-defg-hij"), call: 1)
            call.play(through: 14.5)
            try #require(await eventually { call.lines.count == 4 })
            await call.meetings.stop()
            let id = try #require(call.transcript?.meeting.id)
            let stored = try #require(try call.rig.store.storedMeeting(id: id))
            #expect(stored.meeting.state == .ready)
            #expect(stored.names.map(\.name) == ["Odile Fenwick"])
            #expect(stored.marks.isEmpty && stored.speakers.isEmpty)
        }
    }

    @Test func aCallOutsideABrowserIgnoresMeet() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() }
        ) { call in
            try await record(app: FakeCall.app, voices: voices, in: call)
            #expect(speakers(call) == ["Speaker 1", "You", "Speaker 2", "Speaker 1"])
            let id = try #require(call.transcript?.meeting.id)
            let stored = try #require(try call.rig.store.storedMeeting(id: id))
            #expect(stored.names.isEmpty && stored.marks.isEmpty)
        }
    }

    // ADR 0011 D373
    @Test func renamingAMeetNameRenamesEveryLineOfItsVoice() async throws {
        let voices = FakeVoices(speakers: [0, 1, 0])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.startUp() }, releaseHolds: { voices.releaseHolds() },
            callApps: [Self.browser]
        ) { call in
            try await record(voices: voices, in: call)
            try rename(1, to: "Tam", in: call)
            #expect(speakers(call) == ["Tam", "You", "Odile Fenwick", "Tam"])
            #expect(call.transcript?.speakers.map(\.nameSource) == [.person, .meet])
        }
    }

    // ADR 0007 D114
    @Test func aVoiceMeetNamedIsNamedByItsVoiceprintOnALaterCallOutsideMeet() async throws {
        let first = FakeVoices(
            speakers: [0, 1, 0], centroids: [[1, 0.1, 0], [0, 1, 0.1]], speech: [60, 45])
        let later = FakeVoices(
            speakers: [0, 1, 0], centroids: [[0.05, 1, 0.1], [1, 0.12, 0.02]], speech: [40, 50])
        let voices = Voices([first, later])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.next() },
            releaseHolds: {
                first.releaseHolds()
                later.releaseHolds()
            },
            callApps: Self.bothApps
        ) { call in
            try await record(voices: first, in: call)
            #expect(speakers(call) == ["Tamsin Rook", "You", "Odile Fenwick", "Tamsin Rook"])
            try await record(app: FakeCall.app, voices: later, turns: [], in: call)
            #expect(speakers(call) == ["Odile Fenwick", "You", "Tamsin Rook", "Odile Fenwick"])
            #expect(call.transcript?.speakers.map(\.nameSource) == [.voiceprint, .voiceprint])
        }
    }

    // ADR 0007 D114
    @Test func aNameThePersonGaveIsRememberedOnTheNextCallAndMeetStillWins() async throws {
        let first = FakeVoices(speakers: [0, 0, 0], centroids: [[0.2, 0, 1]], speech: [50])
        let second = FakeVoices(speakers: [0, 0, 0], centroids: [[0.25, 0.05, 1]], speech: [40])
        let third = FakeVoices(speakers: [0, 0, 0], centroids: [[0.2, 0.02, 1]], speech: [40])
        let voices = Voices([first, second, third])
        try await MeetingCoordinatorTests().withCall(
            voices: { voices.next() },
            releaseHolds: {
                first.releaseHolds()
                second.releaseHolds()
                third.releaseHolds()
            },
            callApps: Self.bothApps
        ) { call in
            try await record(app: FakeCall.app, voices: first, turns: [], in: call)
            #expect(speakers(call) == ["Speaker 1", "You", "Speaker 1", "Speaker 1"])
            try rename(1, to: "Wren Halloway", in: call)
            try await record(app: FakeCall.app, voices: second, turns: [], in: call)
            #expect(speakers(call) == ["Wren Halloway", "You", "Wren Halloway", "Wren Halloway"])
            #expect(call.transcript?.speakers.map(\.nameSource) == [.voiceprint])
            try await record(
                voices: third, turns: Self.turns.map { ("Juno Achterberg", $0.1, $0.2) }, in: call)
            #expect(
                speakers(call) == ["Juno Achterberg", "You", "Juno Achterberg", "Juno Achterberg"],
                "Meet's name wins over a voiceprint")
            #expect(call.transcript?.speakers.map(\.nameSource) == [.meet])
        }
    }

    // ADR 0017 D45
    @Test func aBrowserCallsLinesShowTheNameMeetMarksAsTheyAreHeard() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: [Self.browser]) { call in
            threeCallLines(call)
            try await call.start(app: Self.browser)
            try await mark(call, Self.turns)
            #expect(call.meetings.people == ["Mira Castellanos", "Odile Fenwick", "Tamsin Rook"])
            call.play(through: 14.5)
            try #require(await eventually { call.meetings.excerpt.rows.count == 4 })
            #expect(
                call.meetings.excerpt.rows.map(\.speaker)
                    == ["Tamsin Rook", nil, "Odile Fenwick", "Tamsin Rook"])
            await call.meetings.stop()
            #expect(call.meetings.people.isEmpty)
        }
    }

    // ADR 0017 D45
    @Test func aLineHeardBeforeItsMarkIsNamedInPlaceWhenTheMarkArrives() async throws {
        try await MeetingCoordinatorTests().withCall(callApps: [Self.browser]) { call in
            threeCallLines(call)
            try await call.start(app: Self.browser)
            call.play(through: 14.5)
            try #require(await eventually { call.meetings.excerpt.rows.count == 4 })
            let rows = call.meetings.excerpt.rows
            #expect(rows.allSatisfy { $0.speaker == nil })
            try await mark(call, [("Odile Fenwick", 5.0, 7.0)])
            #expect(call.meetings.excerpt.rows.map(\.id) == rows.map(\.id))
            #expect(
                call.meetings.excerpt.rows.map(\.speaker) == [nil, nil, "Odile Fenwick", nil],
                "both marks came at 14.8 s: Odile's turn ran to then until its end came at 7.3 s")
        }
    }

    @Test func aCallOutsideABrowserShowsNoMeetNamesWhileItRecords() async throws {
        try await MeetingCoordinatorTests().withCall { call in
            threeCallLines(call)
            try await call.start()
            try await mark(call, Self.turns)
            call.play(through: 14.5)
            try #require(await eventually { call.meetings.excerpt.rows.count == 4 })
            #expect(call.meetings.people.isEmpty)
            #expect(call.meetings.excerpt.rows.allSatisfy { $0.speaker == nil })
        }
    }

    @Test func voicesNamedAlikeShareOneSpeakerWithTheirVoicesJoined() throws {
        func line(_ id: Int64, _ start: Double, _ end: Double) -> MeetingLineRecord {
            MeetingLineRecord(id: id, track: .call, start: start, end: end, heard: "", text: "")
        }
        let sorting = SpeakerSorting(
            spans: [
                SpeakerSpan(start: 0, end: 2, speaker: 0),
                SpeakerSpan(start: 3, end: 5, speaker: 1),
                SpeakerSpan(start: 6, end: 8, speaker: 2),
            ],
            speech: [30, 10, 20], centroids: [[1, 0], [0, 1], [0, 1]])
        let marks = MeetMarks([
            .init(name: "Bram Kessler", start: 0, end: 2),
            .init(name: "Juno Achterberg", start: 3, end: 5),
            .init(name: "Bram Kessler", start: 6, end: 8),
        ])
        let assigned = SpeakerAssignment(
            [line(1, 0, 2), line(2, 3, 5), line(3, 6, 8)], by: sorting, marks: marks)
        #expect(assigned.speakers.map(\.name) == ["Bram Kessler", "Juno Achterberg"])
        #expect(assigned.speakers.map(\.speech) == [50, 10])
        let bram = try #require(assigned.speakers.first?.voice)
        #expect(abs(bram[0] - 0.832) < 0.001 && abs(bram[1] - 0.555) < 0.001)
        #expect(assigned.lines[1] == assigned.lines[3])
        #expect(assigned.lines[1] != assigned.lines[2])
    }

    @Test func aVoiceprintNamesOnlyAVoiceMeetLeftUnnamed() {
        func line(_ id: Int64, _ start: Double, _ end: Double) -> MeetingLineRecord {
            MeetingLineRecord(id: id, track: .call, start: start, end: end, heard: "", text: "")
        }
        let sorting = SpeakerSorting(
            spans: [
                SpeakerSpan(start: 0, end: 2, speaker: 0),
                SpeakerSpan(start: 3, end: 5, speaker: 1),
            ],
            speech: [40, 40], centroids: [[1, 0], [0, 1]])
        let marks = MeetMarks([.init(name: "Bram Kessler", start: 0, end: 2)])
        let prints = [
            Voiceprint(name: "Wren Halloway", embedding: [1, 0], speech: 60),
            Voiceprint(name: "Juno Achterberg", embedding: [0, 1], speech: 60),
        ]
        let assigned = SpeakerAssignment(
            [line(1, 0, 2), line(2, 3, 5)], by: sorting, marks: marks, voiceprints: prints)
        #expect(assigned.speakers.map(\.name) == ["Bram Kessler", "Juno Achterberg"])
        #expect(assigned.speakers.map(\.nameSource) == [.meet, .voiceprint])
    }

    // ADR 0007 D114
    @Test func aVoiceprintNeverGivesANameMeetGaveAnotherVoice() throws {
        func line(_ id: Int64, _ start: Double, _ end: Double) -> MeetingLineRecord {
            MeetingLineRecord(id: id, track: .call, start: start, end: end, heard: "", text: "")
        }
        let sorting = SpeakerSorting(
            spans: [
                SpeakerSpan(start: 0, end: 2, speaker: 0),
                SpeakerSpan(start: 3, end: 5, speaker: 1),
                SpeakerSpan(start: 6, end: 8, speaker: 2),
            ],
            speech: [40, 40, 40], centroids: [[1, 0], [0, 1], [-1, 0]])
        let marks = MeetMarks([
            .init(name: "Bram Kessler", start: 0, end: 2),
            .init(name: "Wren Halloway", start: 9, end: 11),
        ])
        let prints = [
            Voiceprint(name: "Bram Kessler", embedding: [0, 1], speech: 60),
            Voiceprint(name: "Wren Halloway", embedding: [-1, 0], speech: 60),
        ]
        let assigned = SpeakerAssignment(
            [line(1, 0, 2), line(2, 3, 5), line(3, 6, 8), line(4, 9, 11)], by: sorting,
            marks: marks, voiceprints: prints)
        #expect(assigned.speakers.map(\.name) == ["Bram Kessler", nil, "Wren Halloway"])
        #expect(assigned.lines[1] != assigned.lines[2] && assigned.lines[3] == assigned.lines[4])
        #expect(
            assigned.speakers.map(\.nameSource) == [.meet, nil, .voiceprint],
            "Wren's voice was named by a voiceprint; only a line no voice covers was Meet's")
        let bram = try #require(assigned.speakers.first)
        #expect(
            bram.voice == [1, 0] && bram.speech == 40,
            "Meet's voice alone, so a match never teaches")
    }
}

nonisolated final class Voices: Sendable {
    private let passes: [FakeVoices]
    private let taken = Mutex(0)

    init(_ passes: [FakeVoices]) {
        self.passes = passes
    }

    func next() -> FakeVoices? {
        let index = taken.withLock { taken in
            defer { taken += 1 }
            return taken
        }
        return passes.indices.contains(index) ? passes[index].startUp() : nil
    }
}
