import Foundation
import Testing

@testable import AwaazStore

// ADR 0016 D28
@Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct LiveSpeakersBenchmark {
    @Test func keepingTheLiveSpeakersOfALongCall() throws {
        let count = 2000
        let changes = 60
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            let meeting = MeetingStoreTests.meeting(state: .recording)
            let words = (0..<12).map {
                MeetingWord(text: "word", start: Double($0), end: Double($0) + 0.5)
            }
            let lines = (1...count).map { index in
                MeetingLineRecord(
                    id: Int64(index), track: .call, start: Double(index) * 3,
                    end: Double(index) * 3 + 2, heard: "a line of the call",
                    text: "A line of the call.",
                    words: words)
            }
            try store.restore(
                StoredMeeting(meeting: meeting, speakers: [], lines: lines, names: [], marks: []))
            let speakers = (1...7).map { MeetingSpeakerRecord(label: $0) }
            func reading(_ step: Int) -> [Int64: UUID] {
                Dictionary(
                    uniqueKeysWithValues: (1...(count - changes + step)).map {
                        (Int64($0), speakers[$0 % speakers.count].id)
                    })
            }
            let clock = ContinuousClock()
            let first = try clock.measure {
                try store.keepLiveSpeakers(
                    of: meeting.id, reading: 1, speakers: speakers, lines: reading(0))
            }
            var kept: [Duration] = []
            for step in 1...changes {
                let lines = reading(step)
                kept.append(
                    try clock.measure {
                        try store.keepLiveSpeakers(
                            of: meeting.id, reading: step + 1, speakers: speakers, lines: lines)
                    })
            }
            var read: [Duration] = []
            for _ in 0..<20 {
                read.append(try clock.measure { _ = try store.meeting(id: meeting.id) })
            }
            let stored = try #require(try store.meeting(id: meeting.id))
            #expect(stored.lines.filter { $0.speakerID != nil }.count == count)
            print(
                "BENCH live speakers, \(count) lines: first keep \(Self.ms(first)), "
                    + "keep per change median \(Self.ms(Self.median(kept))) max \(Self.ms(kept.max() ?? .zero)), "
                    + "meeting read median \(Self.ms(Self.median(read))) max \(Self.ms(read.max() ?? .zero))"
            )
        }
    }

    private static func median(_ durations: [Duration]) -> Duration {
        durations.sorted()[durations.count / 2]
    }

    private static func ms(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.2f ms", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
    }
}
