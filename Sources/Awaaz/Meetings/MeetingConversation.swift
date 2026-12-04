import AwaazStore
import Foundation

struct MeetingConversation: Equatable {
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
    }

    let transcript: MeetingTranscript
    let people: [String]
    let turns: [Turn]

    // ADR 0011 D361
    init(_ transcript: MeetingTranscript) {
        self.transcript = transcript
        let speakers = Dictionary(
            transcript.speakers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func voice(of line: MeetingLineRecord) -> Voice {
            guard line.track == .call else { return .you }
            guard let id = line.speakerID, let speaker = speakers[id] else { return .them }
            return speaker.nameSource == .you ? .you : .speaker(id)
        }
        func name(of voice: Voice) -> String {
            switch voice {
            case .you: Self.you
            case .them: Self.them
            case .speaker(let id): speakers[id].map(Self.name) ?? Self.them
            }
        }
        var turns: [Turn] = []
        for line in transcript.lines {
            let voice = voice(of: line)
            if let last = turns.last, last.voice == voice {
                turns[turns.count - 1] = Turn(
                    voice: voice, speaker: last.speaker, lines: last.lines + [line])
            } else {
                turns.append(Turn(voice: voice, speaker: name(of: voice), lines: [line]))
            }
        }
        self.turns = turns
        let others = transcript.speakers.filter { $0.nameSource != .you }.map(Self.name)
        let unsorted = transcript.lines.contains { voice(of: $0) == .them }
        people = [Self.you] + others + (unsorted ? [Self.them] : [])
    }

    static let you = "You"
    static let them = "Them"

    static func name(_ speaker: MeetingSpeakerRecord) -> String {
        speaker.name ?? "Speaker \(speaker.label)"
    }

    var title: String {
        MeetingListRow.title(of: transcript.meeting)
    }

    var peopleList: String {
        people.formatted(.list(type: .and))
    }

    var duration: TimeInterval {
        let meeting = transcript.meeting
        return meeting.endedAt.map { $0.timeIntervalSince(meeting.startedAt) }
            ?? transcript.lines.map(\.end).max() ?? 0
    }

    var note: String? {
        MeetingListRow.note(for: transcript.meeting.state, after: duration)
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
        var parts = [
            "# \(title)",
            "\(when), \(MeetingListRow.durationLabel(duration)). With \(peopleList).",
        ]
        if let note {
            parts.append("_\(note)_")
        }
        parts += turns.map { turn in
            "**\(turn.speaker)** (\(Self.clock(turn.start))): \(turn.text)"
        }
        return parts.joined(separator: "\n\n") + "\n"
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
