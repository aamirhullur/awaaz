import AwaazMeetings
import AwaazStore
import Foundation

// ADR 0011 D403
nonisolated struct LineCall: Identifiable, Equatable {
    struct Turn: Identifiable, Equatable {
        let id: Int64
        let person: Int
        let start: TimeInterval
        let end: TimeInterval
        let text: String
        // ADR 0011 D407
        var lines: [Line] = []

        struct Line: Equatable {
            let id: Int64
            let at: Int
        }
    }

    let id: UUID
    let start: Date
    let length: TimeInterval
    let title: String
    let people: [MeetingConversation.Person]
    let turns: [Turn]
    var said: [LineSaid] = []
    let isLive: Bool
    let others: [String]
    let unnamed: Int

    var end: Date { start.addingTimeInterval(length) }

    // ADR 0011 D405
    var company: String? {
        let rest = unnamed == 1 ? ["someone new"] : unnamed > 1 ? ["\(unnamed) others"] : []
        let all = others + rest
        return all.isEmpty ? nil : all.formatted(.list(type: .and))
    }

    init(_ conversation: MeetingConversation) {
        let meeting = conversation.transcript.meeting
        let people = conversation.people
        id = meeting.id
        start = meeting.startedAt
        isLive = meeting.state == .recording
        length = max(
            isLive
                ? AppClock.now.timeIntervalSince(meeting.startedAt) : conversation.duration, 60)
        title = conversation.title
        self.people = people
        let named = Set(
            conversation.transcript.speakers.filter { $0.name != nil }.map {
                MeetingConversation.Voice.speaker($0.id)
            })
        let rest = people.filter { $0.voice != .you && $0.voice != .them }
        others = rest.filter { named.contains($0.voice) }.map(\.name)
        unnamed = rest.count { !named.contains($0.voice) }
        let turns = conversation.turns.map { turn in
            var at = 0
            let lines = turn.lines.map { line in
                defer { at += line.text.count + 1 }
                return Turn.Line(id: line.id, at: at)
            }
            return Turn(
                id: turn.id, person: people.firstIndex { $0.voice == turn.voice } ?? 0,
                start: turn.start, end: turn.lines.last?.end ?? turn.start, text: turn.text,
                lines: lines)
        }
        self.turns = turns
    }

    // ADR 0011 D415
    init(_ row: MeetingListRow) {
        id = row.id
        start = row.startedAt
        isLive = row.isRecording
        length = max(
            isLive ? AppClock.now.timeIntervalSince(row.startedAt) : row.duration, 60)
        title = row.title
        people = [MeetingConversation.Person(voice: .you, name: MeetingConversation.you)]
        turns = []
        others = []
        unnamed = 0
    }

    // ADR 0011 D415
    func hasSameTalk(as other: LineCall) -> Bool {
        isLive == other.isLive && turns == other.turns
    }

    func name(of turn: Turn) -> String {
        people.indices.contains(turn.person) ? people[turn.person].name : MeetingConversation.them
    }

    func when(_ turn: Turn) -> Date { start.addingTimeInterval(turn.start) }

    func turn(at seconds: TimeInterval) -> Turn? {
        guard seconds >= 0, seconds <= length else { return nil }
        return turns.last { $0.start <= seconds } ?? turns.first
    }
}

nonisolated struct LineEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let people: [String]

    init?(_ event: CalendarEvent) {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !event.isAllDay, !event.isCanceled, !event.youDeclined, event.isYours,
            !title.isEmpty, event.end > event.start
        else { return nil }
        id = (event.externalID ?? title) + "@\(event.start.timeIntervalSinceReferenceDate)"
        self.title = title
        start = event.start
        end = event.end
        people = event.people.filter { !$0.isYou && $0.response != .declined }.compactMap(\.name)
    }
}

nonisolated struct LineDay: Identifiable, Equatable {
    let day: Date
    var talks: [HistoryRow] = []
    var calls: [LineCall] = []
    var events: [LineEvent] = []

    var id: Date { day }
    var isEmpty: Bool { talks.isEmpty && calls.isEmpty && events.isEmpty }

    // ADR 0011 D403
    func hour(_ date: Date) -> Double {
        let zone = AppClock.calendar.timeZone
        let moved = zone.secondsFromGMT(for: date) - zone.secondsFromGMT(for: day)
        return (date.timeIntervalSince(day) + Double(moved)) / 3600
    }

    // ADR 0011 D405
    enum Entry: Identifiable, Equatable {
        case talk(HistoryRow, opens: Bool, closes: Bool)
        case call(LineCall)

        var id: LineSpot {
            switch self {
            case .talk(let row, _, _): .talk(row.id)
            case .call(let call): .call(call.id)
            }
        }
    }

    // ADR 0011 D405
    var entries: [Entry] {
        var groups: [[HistoryRow]] = []
        for row in talks.sorted(by: { $0.startedAt < $1.startedAt }) {
            if let last = groups.last?.last, last.appLabel == row.appLabel,
                !last.didNotLand, !row.didNotLand,
                row.startedAt.timeIntervalSince(last.startedAt) < Brand.Line.gather,
                !calls.contains(where: { $0.start > last.startedAt && $0.start < row.startedAt })
            {
                groups[groups.count - 1].append(row)
            } else {
                groups.append([row])
            }
        }
        let written = groups.map { rows in
            (
                start: rows[0].startedAt,
                entries: rows.enumerated().map { index, row in
                    Entry.talk(row, opens: index == 0, closes: index == rows.count - 1)
                }
            )
        }
        let heard = calls.map { (start: $0.start, entries: [Entry.call($0)]) }
        return (written + heard).sorted { $0.start > $1.start }.flatMap { $0.entries }
    }
}
