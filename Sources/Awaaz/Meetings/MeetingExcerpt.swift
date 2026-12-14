import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import Foundation

// ADR 0017 D22
struct MeetingExcerpt: Equatable {
    struct Row: Identifiable, Equatable {
        enum Content: Equatable {
            case line(Track, String)
            case dictation

            var track: Track? {
                if case .line(let track, _) = self { track } else { nil }
            }
        }

        let id: Int
        let start: Double
        var end: Double
        var content: Content
        var phrase: Int?
        // ADR 0017 D45
        var settled: String?
        var provisional: String?
        // ADR 0016 D25
        var voice: LiveSpeakers.Label?
        // ADR 0017 D55
        var invited: String?
        // ADR 0016 D26
        var voiceprint: String?
        // ADR 0016 D28
        var stored: [Int64] = []

        var speaker: String? { provisional ?? settled }

        // ADR 0017 D55
        var name: String? { naming?.name }

        var naming: (name: String, source: MeetingSpeakerRecord.NameSource)? {
            let names: [MeetingSpeakerRecord.NameSource: String?] = [
                .meet: speaker, .calendar: invited, .voiceprint: voiceprint,
            ]
            return SpeakerNameOrder.first(names.compactMapValues(\.self))
        }
    }

    private(set) var rows: [Row] = []
    private var speakers = LiveSpeakers()
    // ADR 0017 D55
    private(set) var invited: String?
    private var meetNamed = false
    private var marks: [Double] = []
    private var made = 0

    mutating func add(_ lines: [HeardLine], stored ids: [Int64] = []) {
        for (offset, line) in lines.enumerated() {
            let stored = ids.indices.contains(offset) ? [ids[offset]] : []
            if let phrase = line.phrase,
                let index = rows.lastIndex(where: {
                    $0.phrase == phrase && $0.content.track == line.track
                }),
                case .line(let track, let text) = rows[index].content
            {
                rows[index].content = .line(track, text + " " + line.text)
                rows[index].stored += stored
                if line.end > rows[index].end, let voice = rows[index].voice {
                    // ADR 0016 D25
                    rows[index].voice = LiveSpeakers.Label(speaker: voice.speaker, holds: false)
                }
                rows[index].end = max(rows[index].end, line.end)
                continue
            }
            insert(
                start: line.start, end: line.end, content: .line(line.track, line.text),
                phrase: line.phrase, stored: stored)
        }
    }

    // ADR 0016 D28
    var shown: ShownSpeakers {
        var shown = ShownSpeakers()
        for row in rows where row.content.track == .call {
            shown.add(row.stored, number: row.voice?.speaker, name: row.naming)
        }
        return shown
    }

    // ADR 0017 D45
    mutating func name(by marks: MeetMarks) -> Bool {
        let calls = rows.indices.filter { rows[$0].content.track == .call }
            .suffix(MeetMarks.lagLines)
        let lag = marks.lag(
            over: calls.map { MeetMarks.Line(start: rows[$0].start, end: rows[$0].end) })
        let closed = marks.closed
        var changed = false
        for index in calls {
            var row = rows[index]
            let name = marks.name(from: row.start, to: row.end, lag: lag)
            let sure =
                marks.isOpen(from: row.start, to: row.end, lag: lag)
                ? nil : closed.name(from: row.start, to: row.end, lag: lag)
            if let held = row.provisional, !marks.speaking.contains(held) { row.provisional = nil }
            if let sure { row.settled = sure }
            if let name { row.provisional = name == sure ? nil : name }
            guard row != rows[index] else { continue }
            rows[index] = row
            changed = true
        }
        meetNamed = meetNamed || rows.contains { $0.speaker != nil }
        return offerCalendar() || changed
    }

    // ADR 0016 D25
    mutating func label(by live: LiveVoices, voiceprints: [Voiceprint] = []) -> Bool {
        var changed = false
        for index in rows.indices where rows[index].content.track == .call {
            let row = rows[index]
            guard row.voice?.holds != true else { continue }
            let voice = speakers.label(from: row.start, to: row.end, shown: row.voice, by: live)
            guard voice != row.voice else { continue }
            rows[index].voice = voice
            changed = true
        }
        // ADR 0016 D26
        let given = Set(rows.compactMap(\.speaker))
        _ = speakers.name(
            by: live, against: voiceprints.map(\.embedding),
            taken: Set(voiceprints.indices.filter { given.contains(voiceprints[$0].name) }))
        for index in rows.indices where rows[index].content.track == .call {
            let name = rows[index].voice?.speaker
                .flatMap { speakers.voiceprint(of: $0) }.map { voiceprints[$0].name }
            guard name != rows[index].voiceprint else { continue }
            rows[index].voiceprint = name
            changed = true
        }
        return offerCalendar() || changed
    }

    // ADR 0017 D55
    mutating func invite(_ name: String?) -> Bool {
        guard name != invited else { return false }
        invited = name
        _ = offerCalendar()
        return true
    }

    // ADR 0017 D55
    private var calendar: String? {
        guard let invited, !meetNamed, !rows.contains(where: { $0.voiceprint == invited })
        else { return nil }
        return invited
    }

    private mutating func offerCalendar() -> Bool {
        let name = calendar
        var changed = false
        for index in rows.indices
        where rows[index].content.track == .call && rows[index].invited != name {
            rows[index].invited = name
            changed = true
        }
        return changed
    }

    mutating func add(dictationAt start: Double) {
        insert(start: start, end: start, content: .dictation)
    }

    mutating func mark(at offset: Double) {
        marks.append(offset)
    }

    var flagged: Set<Row.ID> {
        Set(
            marks.compactMap { offset in
                rows.last { $0.content != .dictation && $0.start <= offset }?.id
            })
    }

    private mutating func insert(
        start: Double, end: Double, content: Row.Content, phrase: Int? = nil,
        stored: [Int64] = []
    ) {
        let index = rows.lastIndex { $0.start <= start }.map { $0 + 1 } ?? 0
        if content == .dictation {
            let before = index > 0 ? rows[index - 1].content : nil
            let after = index < rows.count ? rows[index].content : nil
            guard before != .dictation, after != .dictation else { return }
        }
        made += 1
        var row = Row(
            id: made, start: start, end: end, content: content, phrase: phrase, stored: stored)
        if content.track == .call { row.invited = calendar }
        rows.insert(row, at: index)
    }
}
