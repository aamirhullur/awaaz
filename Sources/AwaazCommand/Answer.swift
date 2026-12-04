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

    mutating func append(_ event: Event) {
        switch event {
        case .meeting(let meeting): meetings.append(meeting)
        case .meetingLine(let line): lines.append(line)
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
        let title = printable(meeting.title, keepingLines: false)
        return [
            meeting.id.uuidString, meeting.started.formatted(day), "\(meeting.minutes) min",
            meeting.state.rawValue, lines, title,
        ].joined(separator: "  ")
    }

    static let hidden = Set<UInt32>([0x061C, 0x200E, 0x200F]).union(0x202A...0x202E).union(
        0x2066...0x2069)

    // ADR 0015 D17
    static func printable(_ text: String, keepingLines: Bool) -> String {
        var shown = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\n": shown.append(keepingLines ? scalar : " ")
            case "\t": shown.append(scalar)
            case _
            where scalar.properties.generalCategory == .control || hidden.contains(scalar.value):
                shown.append("\u{FFFD}")
            default: shown.append(scalar)
            }
        }
        return String(shown)
    }
}
