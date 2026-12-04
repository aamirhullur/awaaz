import AwaazRemote
import Foundation

struct Answer {
    struct Shown: Encodable {
        let meeting: MeetingInfo
        let lines: [MeetingLine]

        enum Field: String, CodingKey {
            case lines
        }

        func encode(to encoder: any Encoder) throws {
            try meeting.encode(to: encoder)
            var fields = encoder.container(keyedBy: Field.self)
            try fields.encode(lines, forKey: .lines)
        }
    }

    private(set) var meetings: [MeetingInfo] = []
    private(set) var lines: [MeetingLine] = []
    private(set) var text = ""

    mutating func append(_ event: Event) {
        switch event {
        case .meeting(let meeting): meetings.append(meeting)
        case .meetingLine(let line): lines.append(line)
        case .text(let piece): text += piece
        default: break
        }
    }

    static func json(_ value: some Encodable) -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return [] }
        return Array(data) + [UInt8(ascii: "\n")]
    }

    static let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        .dateSeparator(.dash).dateTimeSeparator(.space).time(includingFractionalSeconds: false)
        .timeSeparator(.colon)

    static func row(_ meeting: MeetingInfo) -> String {
        let lines = meeting.lineCount == 1 ? "1 line" : "\(meeting.lineCount) lines"
        let title = String(meeting.title.map { $0.isNewline ? " " : $0 })
        return [
            meeting.id.uuidString, meeting.started.formatted(day), "\(meeting.minutes) min",
            meeting.state.rawValue, lines, title,
        ].joined(separator: "  ")
    }
}
