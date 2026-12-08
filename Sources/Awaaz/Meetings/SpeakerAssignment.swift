import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import Foundation

// ADR 0016 D15
nonisolated struct SpeakerAssignment: Equatable, Sendable {
    let speakers: [MeetingSpeakerRecord]
    let lines: [Int64: UUID]

    // ADR 0017 D43
    /// Who said each call line once the call ends: the voice the sorting heard, named by Meet's marks first and a saved voiceprint second; voices given one name share one speaker, and a line no voice covers takes the speaker its own marks name.
    init(
        _ lines: [MeetingLineRecord], by sorting: SpeakerSorting?, marks: MeetMarks? = nil,
        voiceprints: [Voiceprint] = []
    ) {
        let calls = lines.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) })
            .filter { $0.track == .call }
        let voices = calls.map { sorting?.speaker(from: $0.start, to: $0.end) }
        let naming = marks.map { marks in
            marks.names(
                of: zip(calls, voices).map {
                    MeetMarks.Line(start: $0.start, end: $0.end, voice: $1)
                })
        }
        var named: [Int: (name: String, source: MeetingSpeakerRecord.NameSource)] = [:]
        for voice in 0..<(sorting?.speakers ?? 0) {
            if let name = naming?.voices[voice] {
                named[voice] = (name, .meet)
            } else if let sorting,
                case .named(let index) = VoiceprintMatch.match(
                    sorting.centroids[voice], speech: sorting.speech[voice],
                    against: voiceprints.map(\.embedding))
            {
                named[voice] = (voiceprints[index].name, .voiceprint)
            }
        }
        enum Key: Hashable {
            case voice(Int)
            case name(String)
        }
        var keys: [Key: Int] = [:]
        var groups: [(name: String?, source: MeetingSpeakerRecord.NameSource?, voices: Set<Int>)] =
            []
        var assigned: [Int64: Int] = [:]
        var unvoiced = naming?.lines.makeIterator()
        for (line, voice) in zip(calls, voices) {
            let key: Key
            var source: MeetingSpeakerRecord.NameSource?
            if let voice {
                if let given = named[voice] {
                    key = .name(given.name)
                    source = given.source
                } else {
                    key = .voice(voice)
                }
            } else if case .some(.some(let name)) = unvoiced?.next() {
                key = .name(name)
                source = .meet
            } else {
                continue
            }
            let group =
                keys[key]
                ?? {
                    let name: String? = if case .name(let name) = key { name } else { nil }
                    groups.append((name, source, []))
                    keys[key] = groups.count - 1
                    return groups.count - 1
                }()
            if let voice { groups[group].voices.insert(voice) }
            if source == .meet { groups[group].source = .meet }
            assigned[line.id] = group
        }
        let speakers = groups.enumerated().map { index, group in
            let heard = sorting.flatMap { Self.voice(of: group.voices, in: $0) }
            return MeetingSpeakerRecord(
                label: index + 1, name: group.name,
                nameSource: group.name == nil ? nil : group.source,
                voice: heard?.voice, speech: heard?.speech)
        }
        self.speakers = speakers
        self.lines = assigned.mapValues { speakers[$0].id }
    }

    // ADR 0007 D114
    /// The voice of the voices one speaker took: their unit embeddings averaged by speech.
    static func voice(
        of voices: Set<Int>, in sorting: SpeakerSorting
    ) -> (
        voice: [Float], speech: TimeInterval
    )? {
        var sum: [Double] = []
        var speech = 0.0
        for voice in voices.sorted() where sorting.centroids.indices.contains(voice) {
            guard let unit = VoiceprintMatch.unit(sorting.centroids[voice]) else { continue }
            let seconds = sorting.speech[voice]
            if sum.isEmpty { sum = Array(repeating: 0, count: unit.count) }
            guard sum.count == unit.count else { continue }
            for index in unit.indices { sum[index] += Double(unit[index]) * seconds }
            speech += seconds
        }
        guard speech > 0, let unit = VoiceprintMatch.unit(sum.map(Float.init)) else { return nil }
        return (unit, speech)
    }
}
