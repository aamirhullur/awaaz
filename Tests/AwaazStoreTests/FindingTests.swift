import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

// ADR 0007 D119
@Suite struct FindingTests {
    static let start = Date(timeIntervalSinceReferenceDate: 780_000_000)

    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(try TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    private func save(_ texts: [String], every step: TimeInterval = 60, in store: TakeStore) throws
    {
        for (index, text) in texts.enumerated() {
            try store.save(
                TakeRecord(
                    startedAt: Self.start.addingTimeInterval(Double(index) * step),
                    durationMs: 1000, rawText: text, finalText: text, mode: .dictate),
                audioData: nil)
        }
    }

    private func texts(
        holding words: [String], limit: Int, in store: TakeStore
    ) throws -> (found: [String], stretches: Int) {
        var place: SearchPlace? = .newest
        var found: [String] = []
        var stretches = 0
        while let from = place {
            let stretch = try store.takes(holding: words, limit: limit, from: from)
            found += stretch.found.map(\.finalText)
            place = stretch.next
            stretches += 1
        }
        return (found, stretches)
    }

    @Test func everyWordHasToBeThere() throws {
        try withStore { store in
            try save(["Matte paper.", "Paper boats.", "MATTE, and thinner paper."], in: store)
            let read = try texts(holding: ["matte", "paper"], limit: 10, in: store)
            #expect(read.found == ["MATTE, and thinner paper.", "Matte paper."])
            #expect(read.stretches == 1)
        }
    }

    @Test(arguments: [0.0, 60])
    func everyTakeIsReadOnceInStretches(_ step: TimeInterval) throws {
        try withStore { store in
            try save((0..<11).map { "Paper \($0)." }, every: step, in: store)
            let read = try texts(holding: ["paper"], limit: 4, in: store)
            #expect(read.found.count == 11)
            #expect(Set(read.found).count == 11)
            #expect(read.stretches == 3)
        }
    }

    @Test func aStretchWithNothingInItStillGoesOn() throws {
        try withStore { store in
            try save(["The crane."] + (0..<9).map { "Paper \($0)." }, in: store)
            let first = try store.takes(holding: ["crane"], limit: 4, from: .newest)
            #expect(first.found.isEmpty)
            #expect(first.next != nil)
            #expect(try texts(holding: ["crane"], limit: 4, in: store).found == ["The crane."])
        }
    }

    @Test func aWordIsFoundUnderItsAccents() throws {
        try withStore { store in
            try save(["Meet me at the caf\u{E9}.", "The cage.", "Caf\u{E9}s close."], in: store)
            let read = try texts(holding: ["cafe"], limit: 10, in: store)
            #expect(read.found == ["Caf\u{E9}s close.", "Meet me at the caf\u{E9}."])
        }
    }

    @Test func aPercentSignIsAPercentSign() throws {
        try withStore { store in
            try save(["Half of it.", "50% of it."], in: store)
            #expect(try texts(holding: ["0%"], limit: 10, in: store).found == ["50% of it."])
        }
    }

    @Test func aCallIsFoundByItsLinesAndItsPeople() throws {
        try withStore { store in
            for (index, name) in ["Marta", "Joan"].enumerated() {
                let speaker = MeetingSpeakerRecord(label: 1, name: name, nameSource: .person)
                let start = Self.start.addingTimeInterval(Double(index) * 3600)
                try store.restore(
                    StoredMeeting(
                        meeting: MeetingRecord(
                            startedAt: start, endedAt: start.addingTimeInterval(600), title: name,
                            state: .ready, locale: "en_US"),
                        speakers: [speaker],
                        lines: ["The matte paper.", "Two sheets."].enumerated().map { line, text in
                            MeetingLineRecord(
                                id: Int64(index * 10 + line + 1), track: .call,
                                speakerID: speaker.id, start: Double(line) * 10,
                                end: Double(line) * 10 + 5, heard: text, text: text)
                        }, names: [], marks: []))
            }
            func titles(_ words: [String], limit: Int = 10) throws -> [String?] {
                try store.meetings(holding: words, limit: limit, from: .newest).found
                    .map(\.meeting.title)
            }
            #expect(try titles(["matte"]) == ["Joan", "Marta"])
            #expect(try titles(["marta", "matte"]) == ["Marta"])
            #expect(try titles(["crane"]).isEmpty)
            let first = try store.meetings(holding: ["marta"], limit: 1, from: .newest)
            #expect(first.found.isEmpty)
            let second = try store.meetings(
                holding: ["marta"], limit: 1, from: try #require(first.next))
            #expect(second.found.first?.lines.count == 2)
            #expect(second.found.first?.speakers.map(\.name) == ["Marta"])
        }
    }
}
