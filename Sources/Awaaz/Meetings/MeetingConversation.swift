import AwaazStore
import Foundation

nonisolated struct MeetingConversation: Equatable {
    enum Voice: Hashable {
        case you
        case speaker(UUID)
        case them
    }

    struct Turn: Identifiable, Equatable {
        let voice: Voice
        let speaker: String
        let lines: [MeetingLineRecord]
        let start: TimeInterval

        init(
            voice: Voice, speaker: String, lines: [MeetingLineRecord],
            start: TimeInterval? = nil
        ) {
            self.voice = voice
            self.speaker = speaker
            self.lines = lines
            self.start = start ?? lines.first?.start ?? 0
        }

        var id: Int64 { lines.first?.id ?? 0 }
        var text: String { lines.map(\.text).joined(separator: " ") }

        // ADR 0011 D361
        func continues(with line: MeetingLineRecord, from voice: Voice) -> Bool {
            guard voice == self.voice, let last = lines.last else { return false }
            return last.end - start < MeetingConversation.paragraphLength
                || !MeetingConversation.endsASentence(last.text)
        }
    }

    struct Person: Identifiable, Equatable {
        let voice: Voice
        let name: String

        var id: Voice { voice }
    }

    let transcript: MeetingTranscript
    let people: [Person]
    let you: UUID?
    let turns: [Turn]

    // ADR 0011 D361
    init(_ transcript: MeetingTranscript, keeping starts: Set<Int64> = []) {
        self.transcript = transcript
        let speakers = Dictionary(
            transcript.speakers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let yours = transcript.lines.first { $0.track == .you && $0.speakerID != nil }?.speakerID
        func isYou(_ speaker: MeetingSpeakerRecord) -> Bool {
            speaker.nameSource == .you || speaker.id == yours
        }
        let you = transcript.speakers.first(where: isYou)
        let youName = you.flatMap { $0.nameSource == .you ? nil : $0.name } ?? Self.you
        func voice(of line: MeetingLineRecord) -> Voice {
            guard line.track == .call else { return .you }
            guard let id = line.speakerID, let speaker = speakers[id] else { return .them }
            return isYou(speaker) ? .you : .speaker(id)
        }
        func name(of voice: Voice) -> String {
            switch voice {
            case .you: youName
            case .them: Self.them
            case .speaker(let id): speakers[id].map(Self.name) ?? Self.them
            }
        }
        var turns: [Turn] = []
        for line in transcript.lines {
            let voice = voice(of: line)
            if let last = turns.last, !starts.contains(line.id),
                last.continues(with: line, from: voice)
            {
                turns[turns.count - 1] = Turn(
                    voice: voice, speaker: last.speaker, lines: last.lines + [line])
            } else {
                turns.append(Turn(voice: voice, speaker: name(of: voice), lines: [line]))
            }
        }
        self.turns = turns
        self.you = you?.id
        let others = transcript.speakers.filter { !isYou($0) }.map {
            Person(voice: .speaker($0.id), name: Self.name($0))
        }
        let unsorted = transcript.lines.contains { voice(of: $0) == .them }
        people =
            [Person(voice: .you, name: youName)] + others
            + (unsorted ? [Person(voice: .them, name: Self.them)] : [])
    }

    // ADR 0011 D361
    var starts: Set<Int64> { Set(turns.map(\.id)) }

    var lineCounts: [Voice: Int] {
        turns.reduce(into: [:]) { counts, turn in counts[turn.voice, default: 0] += turn.lines.count
        }
    }

    func name(of voice: Voice) -> String? {
        people.first { $0.voice == voice }?.name
    }

    // ADR 0017 D68
    var hasUnnamedVoice: Bool {
        let named = transcript.speakers.filter { $0.name != nil }.map { Voice.speaker($0.id) }
        return people.contains { $0.voice != .you && !named.contains($0.voice) }
    }

    static let you = "You"
    static let them = "Them"
    // ADR 0011 D361
    static let paragraphLength: TimeInterval = 40

    // ADR 0011 D361
    static let closers = "\"')]}\u{2019}\u{201D}\u{00AB}\u{00BB}\u{2039}\u{203A}"
    static let stops = ".?!\u{2026}\u{0964}\u{0965}\u{3002}\u{FF01}\u{FF1F}"
    static let abbreviations: Set<String> = [
        "mr.", "mrs.", "ms.", "dr.", "prof.", "st.", "jr.", "sr.", "vs.", "e.g.", "i.e.",
    ]

    // ADR 0011 D361
    static func endsASentence(_ text: String) -> Bool {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        while let last = rest.last, closers.contains(last) {
            rest = rest.dropLast()
        }
        guard let last = rest.last, stops.contains(last) else { return false }
        let word = rest.split(separator: " ").last.map { $0.lowercased() } ?? ""
        return !abbreviations.contains(word)
    }

    static func name(_ speaker: MeetingSpeakerRecord) -> String {
        speaker.name ?? "Speaker \(speaker.label)"
    }

    var title: String {
        MeetingListRow.title(of: transcript.meeting)
    }

    var duration: TimeInterval {
        let meeting = transcript.meeting
        return meeting.endedAt.map { $0.timeIntervalSince(meeting.startedAt) }
            ?? transcript.lines.map(\.end).max() ?? 0
    }

    var note: String? {
        MeetingListRow.note(
            for: transcript.meeting.state, ending: transcript.meeting.ending, after: duration)
    }

    // ADR 0011 D362
    func found(_ query: String) -> [Turn] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        return turns.flatMap { turn in
            turn.lines.filter {
                $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
                    != nil
            }.map {
                Turn(voice: turn.voice, speaker: turn.speaker, lines: [$0], start: turn.start)
            }
        }
    }

    func turn(holding line: Int64) -> Turn? {
        turns.first { turn in turn.lines.contains { $0.id == line } }
    }

    // ADR 0011 D363
    func markdown() -> String {
        let meeting = transcript.meeting
        let when = meeting.startedAt.formatted(
            .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
        let with = people.map { Self.escaped($0.name) }.formatted(.list(type: .and))
        var parts = [
            "# \(title)",
            "\(when), \(MeetingListRow.durationLabel(duration)). With \(with).",
        ]
        if let note {
            parts.append("_\(note)_")
        }
        parts += turns.map { turn in
            "**\(Self.escaped(turn.speaker))** (\(Self.clock(turn.start))): \(turn.text)"
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    // ADR 0011 D363
    static func escaped(_ name: String) -> String {
        var escaped = ""
        for character in name {
            if "\\*_`[".contains(character) {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return escaped
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(Int(seconds.rounded(.down)), 0)
        let hours = whole / 3600
        let minutes = whole % 3600 / 60
        let rest = String(format: "%02d", whole % 60)
        return hours > 0
            ? "\(hours):\(String(format: "%02d", minutes)):\(rest)" : "\(minutes):\(rest)"
    }
}
