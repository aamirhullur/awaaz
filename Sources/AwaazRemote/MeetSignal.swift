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

    private static let codeBytes = Set(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    struct Fields: Codable {
        var type: String?
        var names: [String]?
        var code: String?
        var name: String?
        var start: Double?
        var end: Double?
        var value: Bool?
    }

    /// Reads one message as the extension sends it, such as `{"type":"left"}`; nil for anything malformed or of a type this version does not know.
    public init?(message: some Collection<UInt8>) {
        guard Wire.isText(message),
            let fields = try? JSONDecoder().decode(Fields.self, from: Data(message)),
            let kind = fields.type
        else { return nil }
        self.init(kind: kind, fields: fields)
    }

    init?(kind: String, fields: Fields) {
        let name = fields.name.flatMap { Self.isName($0) ? $0 : nil }
        switch kind {
        case "roster":
            guard let names = fields.names, names.count <= Self.rosterLimit,
                names.allSatisfy(Self.isName), fields.code.map(Self.isCode) != false
            else { return nil }
            self = .roster(names: Array(Set(names)).sorted(), code: fields.code)
        case "speaking":
            guard let name, let start = Self.time(fields.start) else { return nil }
            self = .speaking(name: name, start: start)
        case "stopped":
            guard let name, let end = Self.time(fields.end) else { return nil }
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

    var fields: Fields {
        switch self {
        case .roster(let names, let code): Fields(names: names, code: code)
        case .speaking(let name, let start): Fields(name: name, start: Double(start))
        case .stopped(let name, let end): Fields(name: name, end: Double(end))
        case .muted(let value): Fields(value: value)
        case .left: Fields()
        }
    }

    private static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= nameLimit
            && name.trimmingCharacters(in: .whitespacesAndNewlines) == name
            && !name.unicodeScalars.contains {
                [.control, .format, .lineSeparator, .paragraphSeparator]
                    .contains($0.properties.generalCategory)
            }
    }

    private static func isCode(_ code: String) -> Bool {
        (1...codeLimit).contains(code.utf8.count) && code.utf8.allSatisfy(codeBytes.contains)
    }

    private static func time(_ milliseconds: Double?) -> Int64? {
        guard let milliseconds, (0...Double(latestTime)).contains(milliseconds) else { return nil }
        return Int64(milliseconds.rounded())
    }
}
