import Foundation

/// One thing the Meet extension saw on a call, relayed by the awaaz helper.
public enum MeetSignal: Sendable, Equatable {
    /// The names Meet draws on the call, the person included, and the meeting code when the address has one.
    case roster(names: [String], code: String?)
    /// Someone other than the person began speaking, at milliseconds since 1970 on the browser's clock.
    case speaking(name: String, start: Int64)
    /// That person went quiet, at milliseconds since 1970.
    case stopped(name: String, end: Int64)
    /// The person's microphone was muted or unmuted.
    case muted(Bool)
    /// The person left the call; nothing follows on this connection.
    case left

    // ADR 0015 D23
    static let nameLimit = 200
    static let rosterLimit = 1000
    static let codeLimit = 64
    static let latestTime: Int64 = 4_102_444_800_000

    struct Fields: Decodable {
        var names: [String]?
        var code: String?
        var name: String?
        var start: Double?
        var end: Double?
        var value: Bool?
    }

    struct Message: Decodable {
        let type: String
    }

    /// Reads one message as the extension sends it, such as `{"type":"left"}`; nil for anything malformed or of a type this version does not know.
    public init?(message: some Collection<UInt8>) {
        guard Wire.isText(message) else { return nil }
        let data = Data(message)
        let decoder = JSONDecoder()
        guard let kind = try? decoder.decode(Message.self, from: data).type,
            let fields = try? decoder.decode(Fields.self, from: data),
            let signal = MeetSignal(kind: kind, fields: fields)
        else { return nil }
        self = signal
    }

    init?(kind: String, fields: Fields) {
        switch kind {
        case "roster":
            guard let names = fields.names, names.count <= Self.rosterLimit,
                names.allSatisfy(Self.isName)
            else { return nil }
            if let code = fields.code, !Self.isCode(code) { return nil }
            self = .roster(names: Array(Set(names)).sorted(), code: fields.code)
        case "speaking":
            guard let name = fields.name, Self.isName(name), let start = Self.time(fields.start)
            else { return nil }
            self = .speaking(name: name, start: start)
        case "stopped":
            guard let name = fields.name, Self.isName(name), let end = Self.time(fields.end)
            else { return nil }
            self = .stopped(name: name, end: end)
        case "muted":
            guard let value = fields.value else { return nil }
            self = .muted(value)
        case "left":
            self = .left
        default:
            return nil
        }
    }

    var kind: String {
        switch self {
        case .roster: "roster"
        case .speaking: "speaking"
        case .stopped: "stopped"
        case .muted: "muted"
        case .left: "left"
        }
    }

    static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= nameLimit
            && name.trimmingCharacters(in: .whitespacesAndNewlines) == name
            && !name.unicodeScalars.contains {
                [.control, .format, .lineSeparator, .paragraphSeparator]
                    .contains($0.properties.generalCategory)
            }
    }

    static func isCode(_ code: String) -> Bool {
        !code.isEmpty && code.utf8.count <= codeLimit
            && code.utf8.allSatisfy { byte in
                (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                    || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                    || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                    || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_")
            }
    }

    static func time(_ milliseconds: Double?) -> Int64? {
        guard let milliseconds, milliseconds.isFinite, milliseconds >= 0,
            milliseconds <= Double(latestTime)
        else { return nil }
        return Int64(milliseconds.rounded())
    }
}
