import AwaazSpeakers
import AwaazStore
import Foundation

// ADR 0016 D15
nonisolated struct SpeakerAssignment: Equatable, Sendable {
    let speakers: [MeetingSpeakerRecord]
    let lines: [Int64: UUID]

    init(_ lines: [MeetingLineRecord], by sorting: SpeakerSorting) {
        var records: [Int: MeetingSpeakerRecord] = [:]
        var speakers: [MeetingSpeakerRecord] = []
        var assigned: [Int64: UUID] = [:]
        for line in lines.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) })
        where line.track == .call {
            guard let voice = sorting.speaker(from: line.start, to: line.end) else { continue }
            let speaker =
                records[voice]
                ?? {
                    let record = MeetingSpeakerRecord(label: speakers.count + 1)
                    records[voice] = record
                    speakers.append(record)
                    return record
                }()
            assigned[line.id] = speaker.id
        }
        self.speakers = speakers
        self.lines = assigned
    }
}
