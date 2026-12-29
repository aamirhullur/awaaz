import AwaazCore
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
        return Array(data)
    }

    static func jsonLine(_ json: [UInt8]) -> [UInt8] {
        let body = json.last == UInt8(ascii: "\n") ? json.dropLast() : json[...]
        return Array(escaped(String(decoding: body, as: UTF8.self)).utf8) + [UInt8(ascii: "\n")]
    }

    // ADR 0015 D17
    static func escaped(_ json: String) -> String {
        var shown = ""
        for scalar in json.unicodeScalars {
            if Printable.hides(scalar) {
                for unit in String(scalar).utf16 {
                    let hex = String(unit, radix: 16, uppercase: true)
                    shown += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                }
            } else {
                shown.unicodeScalars.append(scalar)
            }
        }
        return shown
    }

    static let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        .dateSeparator(.dash).dateTimeSeparator(.space).time(includingFractionalSeconds: false)
        .timeSeparator(.colon)

    static func row(_ meeting: MeetingInfo) -> String {
        let lines = meeting.lineCount == 1 ? "1 line" : "\(meeting.lineCount) lines"
        let title = Printable.cleaned(meeting.title, keepingLines: false)
        return [
            meeting.id.uuidString, meeting.started.formatted(day), "\(meeting.minutes) min",
            meeting.state.rawValue, lines, title,
        ].joined(separator: "  ")
    }
}
