import AwaazCore
import AwaazRemote
import Foundation

enum Answer {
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

    static func jsonLine(_ json: [UInt8]) -> [UInt8] {
        let body = json.last == UInt8(ascii: "\n") ? json.dropLast() : json[...]
        return Array(escaped(String(decoding: body, as: UTF8.self)).utf8) + [UInt8(ascii: "\n")]
    }

    // ADR 0015 D17
    static func escaped(_ json: String) -> String {
        var shown = ""
        for scalar in json.unicodeScalars {
            if Printable.hides(scalar) {
                for unit in String(scalar).utf16 { shown += String(format: "\\u%04X", unit) }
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
