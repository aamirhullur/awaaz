import AwaazStore
import Foundation

// ADR 0016 D28
nonisolated struct ShownSpeakers: Equatable, Sendable {
    enum Speaker: Hashable, Sendable {
        case number(Int)
        case name(String)
    }

    struct Kept: Equatable, Sendable {
        let reading: Int
        let speakers: [MeetingSpeakerRecord]
        let lines: [Int64: UUID]
    }

    private(set) var speakers: [Speaker] = []
    private(set) var sources: [String: MeetingSpeakerRecord.NameSource] = [:]
    private(set) var lines: [Int64: Speaker] = [:]

    mutating func add(
        _ stored: [Int64], number: Int?,
        name: (name: String, source: MeetingSpeakerRecord.NameSource)?
    ) {
        guard !stored.isEmpty else { return }
        let speaker: Speaker
        if let name {
            speaker = .name(name.name)
            if sources[name.name] == nil { sources[name.name] = name.source }
        } else if let number {
            speaker = .number(number)
        } else {
            return
        }
        if !speakers.contains(speaker) { speakers.append(speaker) }
        for line in stored { lines[line] = speaker }
    }

    func kept(_ ids: inout [Speaker: UUID], reading: Int) -> Kept {
        let numbers = speakers.compactMap {
            if case .number(let number) = $0 { number } else { nil }
        }
        var next = numbers.max() ?? 0
        var records: [MeetingSpeakerRecord] = []
        for speaker in speakers {
            let id = ids[speaker] ?? UUID()
            ids[speaker] = id
            switch speaker {
            case .number(let number):
                records.append(MeetingSpeakerRecord(id: id, label: number))
            case .name(let name):
                next += 1
                records.append(
                    MeetingSpeakerRecord(
                        id: id, label: next, name: name, nameSource: sources[name]))
            }
        }
        return Kept(
            reading: reading, speakers: records.sorted { $0.label < $1.label },
            lines: lines.compactMapValues { ids[$0] })
    }
}
