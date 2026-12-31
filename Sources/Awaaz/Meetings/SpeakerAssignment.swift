import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import Foundation

// ADR 0016 D15
nonisolated struct SpeakerAssignment: Equatable, Sendable {
    private typealias Source = MeetingSpeakerRecord.NameSource

    let speakers: [MeetingSpeakerRecord]
    let lines: [Int64: UUID]

    // ADR 0017 D43
    init(
        _ lines: [MeetingLineRecord], by sorting: SpeakerSorting?, marks: MeetMarks? = nil,
        invited: String? = nil, voiceprints: [Voiceprint] = []
    ) {
        let calls = Self.calls(in: lines)
        let voices = calls.map { sorting?.speaker(from: $0.start, to: $0.end) }
        let naming = marks.map { marks in
            marks.names(
                of: zip(calls, voices).map {
                    MeetMarks.Line(start: $0.start, end: $0.end, voice: $1)
                })
        }
        var named: [Int: (name: String, source: Source)] = [:]
        let owners = Set(voices.compactMap { $0 })
        // ADR 0017 D55
        let meetNamed =
            naming?.voices.isEmpty == false || naming?.lines.contains { $0 != nil } == true
        let calendar = meetNamed ? nil : invited
        for source in SpeakerNameOrder.sources {
            switch source {
            case .meet:
                for voice in 0..<(sorting?.speakers ?? 0) {
                    if let name = naming?.voices[voice] { named[voice] = (name, source) }
                }
            case .calendar:
                guard let calendar, !named.values.contains(where: { $0.name == calendar })
                else { continue }
                let counts = voices.reduce(into: [Int: Int]()) { counts, voice in
                    if let voice, named[voice] == nil { counts[voice, default: 0] += 1 }
                }
                let most = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }
                if let most { named[most.key] = (calendar, source) }
            // ADR 0016 D23
            case .voiceprint:
                guard let sorting else { continue }
                let unnamed = (0..<sorting.speakers).filter {
                    named[$0] == nil && owners.contains($0)
                }
                let given = Set(named.values.map(\.name))
                let matches = VoiceprintMatch.match(
                    unnamed.map { (voice: sorting.centroids[$0], speech: sorting.speech[$0]) },
                    against: voiceprints.map(\.embedding),
                    taken: Set(voiceprints.indices.filter { given.contains(voiceprints[$0].name) }))
                for (voice, match) in zip(unnamed, matches) {
                    if case .named(let index) = match {
                        named[voice] = (voiceprints[index].name, source)
                    }
                }
            case .person, .you:
                continue
            }
        }
        enum Key: Hashable {
            case voice(Int)
            case name(String)
        }
        struct Group {
            let key: Key
            var voices: Set<Int> = []
            var unvoiced: Source?
        }
        var groups: [Group] = []
        var assigned: [Int64: Int] = [:]
        var unvoiced = naming?.lines.makeIterator()
        for (line, voice) in zip(calls, voices) {
            let key: Key
            var source: Source?
            if let voice {
                key = named[voice].map { Key.name($0.name) } ?? Key.voice(voice)
            } else {
                let offered: [Source: String?] = [
                    .meet: unvoiced?.next() ?? nil, .calendar: calendar,
                ]
                guard let given = SpeakerNameOrder.first(offered.compactMapValues(\.self))
                else { continue }
                key = .name(given.name)
                source = given.source
            }
            let group = groups.firstIndex { $0.key == key } ?? groups.endIndex
            if group == groups.endIndex { groups.append(Group(key: key)) }
            if let voice { groups[group].voices.insert(voice) }
            groups[group].unvoiced = groups[group].unvoiced ?? source
            assigned[line.id] = group
        }
        let speakers = groups.enumerated().map { index, group in
            let name: String? = if case .name(let name) = group.key { name } else { nil }
            // ADR 0007 D114
            let voiced = group.voices.compactMap { named[$0]?.source }
            let sources = voiced.isEmpty ? [group.unvoiced].compactMap(\.self) : voiced
            let heard = sorting.flatMap { Self.voice(of: group.voices, in: $0) }
            return MeetingSpeakerRecord(
                label: index + 1, name: name,
                nameSource: SpeakerNameOrder.sources.first { sources.contains($0) },
                voice: heard?.voice, speech: heard?.speech)
        }
        self.speakers = speakers
        self.lines = assigned.mapValues { speakers[$0].id }
    }

    // ADR 0016 D18
    init(
        _ lines: [MeetingLineRecord], keeping kept: [MeetingSpeakerRecord], marks: MeetMarks?,
        invited: String?
    ) {
        let calls = Self.calls(in: lines)
        let meet =
            marks?.names(of: calls.map { MeetMarks.Line(start: $0.start, end: $0.end) }).lines
            ?? []
        let calendar = meet.contains { $0 != nil } ? nil : invited
        let shown = Dictionary(uniqueKeysWithValues: kept.map { ($0.id, $0) })
        var next = kept.map(\.label).max() ?? 0
        var named: [(speaker: MeetingSpeakerRecord, sources: Set<Source>)] = []
        var assigned: [Int64: UUID] = [:]
        for (index, line) in calls.enumerated() {
            let panel = line.speakerID.flatMap { shown[$0] }
            var offered: [Source: String] = [:]
            if let calendar { offered[.calendar] = calendar }
            if let name = panel?.name, let source = panel?.nameSource { offered[source] = name }
            if meet.indices.contains(index), let name = meet[index] { offered[.meet] = name }
            guard let given = SpeakerNameOrder.first(offered) else {
                if let panel { assigned[line.id] = panel.id }
                continue
            }
            let group = named.firstIndex { $0.speaker.name == given.name } ?? named.endIndex
            if group == named.endIndex {
                let known = kept.first { $0.name == given.name }
                if known == nil { next += 1 }
                named.append((known ?? MeetingSpeakerRecord(label: next, name: given.name), []))
            }
            named[group].sources.insert(given.source)
            assigned[line.id] = named[group].speaker.id
        }
        let used = Set(assigned.values)
        let numbered = kept.filter { $0.name == nil && used.contains($0.id) }
        let names = named.map { speaker, sources in
            MeetingSpeakerRecord(
                id: speaker.id, label: speaker.label, name: speaker.name,
                nameSource: SpeakerNameOrder.sources.first { sources.contains($0) },
                voiceprintID: speaker.voiceprintID, voice: speaker.voice, speech: speaker.speech)
        }
        self.speakers = (numbered + names).sorted { $0.label < $1.label }
        self.lines = assigned
    }

    private static func calls(in lines: [MeetingLineRecord]) -> [MeetingLineRecord] {
        lines.filter { $0.track == .call }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    // ADR 0007 D114
    static func voice(
        of voices: Set<Int>, in sorting: SpeakerSorting
    ) -> (voice: [Float], speech: TimeInterval)? {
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
