import Foundation

/// The version of the line protocol every message carries as `v`.
public let remoteProtocolVersion = 1

/// Turns requests and events into JSON lines and back.
public enum Wire {
    enum Field: String, CodingKey {
        case v, type, app, locale, shaped, live, text, reason, limit, id, format, signal
    }

    /// One request as a JSON line, newline included.
    public static func line(_ request: Request) -> [UInt8] { line(Message.request(request)) }

    /// One event as a JSON line, newline included.
    public static func line(_ event: Event) -> [UInt8] { line(Message.event(event)) }

    private static func line(_ message: Message) -> [UInt8] {
        let bytes = json(message)
        return bytes.isEmpty ? [] : bytes + [UInt8(ascii: "\n")]
    }

    /// Parses a line, newline excluded, into a request, or says why it cannot be one.
    public static func request(from line: some Collection<UInt8>) -> Result<Request, Rejection> {
        decode(line).flatMap { message in
            guard case .request(let request) = message else { return .failure(.unreadableLine) }
            return .success(request)
        }
    }

    /// Parses a line, newline excluded, into an event, or says why it cannot be one.
    public static func event(from line: some Collection<UInt8>) -> Result<Event, Rejection> {
        decode(line).flatMap { message in
            guard case .event(let event) = message else { return .failure(.unreadableLine) }
            return .success(event)
        }
    }

    private static let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// A value as JSON with sorted keys, its times as ISO 8601 text.
    public static func json(_ value: some Encodable) -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var text = encoder.singleValueContainer()
            try text.encode(date.formatted(time))
        }
        guard let data = try? encoder.encode(value) else { return [] }
        return Array(data)
    }

    static func read<Value: Decodable>(_ type: Value.Type, from json: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try time.parse(try decoder.singleValueContainer().decode(String.self))
        }
        return try decoder.decode(type, from: json)
    }

    // ADR 0015 D23
    static func isText(_ bytes: some Collection<UInt8>) -> Bool {
        !bytes.contains(0) && String(validating: bytes, as: UTF8.self) != nil
    }

    private static func decode(_ line: some Collection<UInt8>) -> Result<Message, Rejection> {
        guard isText(line) else { return .failure(.unreadableLine) }
        do {
            return .success(try read(Message.self, from: Data(line)))
        } catch {
            return .failure(error as? Rejection ?? .unreadableLine)
        }
    }

    enum Kind: String, Codable {
        case status, transcribe, cancel, meet, update, finished, failed, rejected
        case meetingsList = "meetings.list"
        case meetingsShow = "meetings.show"
        case meeting
        case meetingLine = "line"
        case text, done
    }

    private struct Heard: Codable {
        let text: String
        let heard: Double
        let engine: Engine
    }

    enum Message: Codable {
        case request(Request)
        case event(Event)

        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: Field.self)
            let version = try fields.decode(Int.self, forKey: .v)
            guard version <= remoteProtocolVersion else { throw Rejection.newerProtocol }
            guard version >= 1 else { throw Rejection.unreadableLine }
            switch try fields.decode(Kind.self, forKey: .type) {
            case .status where fields.contains(.app):
                self = .event(.status(try RemoteStatus(from: decoder)))
            case .status: self = .request(.status)
            case .cancel: self = .request(.cancel)
            case .meet:
                guard
                    let signal = MeetSignal(
                        kind: try fields.decode(String.self, forKey: .signal),
                        fields: try MeetSignal.Fields(from: decoder))
                else { throw Rejection.unreadableLine }
                self = .request(.meet(signal))
            case .transcribe:
                self = .request(
                    .transcribe(
                        TranscribeRequest(
                            locale: try fields.decodeIfPresent(String.self, forKey: .locale),
                            shaped: try fields.decodeIfPresent(Bool.self, forKey: .shaped) ?? true,
                            live: try fields.decodeIfPresent(Bool.self, forKey: .live) ?? false)))
            case .update: self = .event(.update(try TranscriptUpdate(from: decoder)))
            case .finished:
                let end = try Heard(from: decoder)
                guard end.heard.isFinite, end.heard >= 0 else { throw Rejection.unreadableLine }
                self = .event(
                    .finished(
                        Transcript(
                            text: end.text, heard: .seconds(end.heard), engine: end.engine)))
            case .failed:
                // ADR 0015 D7
                let reason = try fields.decode(String.self, forKey: .reason)
                self = .event(.failed(TranscribeFailure(rawValue: reason) ?? .internal))
            case .rejected:
                self = .event(.rejected(try fields.decode(Rejection.self, forKey: .reason)))
            case .meetingsList:
                let limit = try fields.decode(Int.self, forKey: .limit)
                guard limit > 0 else { throw Rejection.unreadableLine }
                self = .request(.meetings(.list(limit: limit)))
            case .meetingsShow:
                guard
                    let reference = MeetingReference(try fields.decode(String.self, forKey: .id))
                else { throw Rejection.unreadableLine }
                let format = try fields.decodeIfPresent(MeetingFormat.self, forKey: .format)
                self = .request(.meetings(.show(reference, format ?? .markdown)))
            case .meeting: self = .event(.meeting(try MeetingInfo(from: decoder)))
            case .meetingLine: self = .event(.meetingLine(try MeetingLine(from: decoder)))
            case .text: self = .event(.text(try fields.decode(String.self, forKey: .text)))
            case .done: self = .event(.done)
            }
        }

        private var parts: (kind: Kind, body: (any Encodable)?) {
            switch self {
            case .request(.status): (.status, nil)
            case .request(.cancel): (.cancel, nil)
            case .request(.meet(let signal)): (.meet, signal.fields)
            case .request(.transcribe(let request)): (.transcribe, request)
            case .request(.meetings(.list(let limit))):
                (.meetingsList, ["limit": limit] as [String: Int])
            case .request(.meetings(.show(let reference, let format))):
                (
                    .meetingsShow,
                    ["id": reference.text, "format": format.rawValue] as [String: String]
                )
            case .event(.status(let status)): (.status, status)
            case .event(.update(let update)): (.update, update)
            case .event(.finished(let end)):
                (.finished, Heard(text: end.text, heard: end.heard.seconds, engine: end.engine))
            case .event(.failed(let failure)):
                (.failed, ["reason": failure.rawValue] as [String: String])
            case .event(.rejected(let rejection)):
                (.rejected, ["reason": rejection.rawValue] as [String: String])
            case .event(.meeting(let meeting)): (.meeting, meeting)
            case .event(.meetingLine(let line)): (.meetingLine, line)
            case .event(.text(let text)): (.text, ["text": text] as [String: String])
            case .event(.done): (.done, nil)
            }
        }

        func encode(to encoder: any Encoder) throws {
            let parts = parts
            var fields = encoder.container(keyedBy: Field.self)
            try fields.encode(remoteProtocolVersion, forKey: .v)
            try fields.encode(parts.kind, forKey: .type)
            if case .request(.meet(let signal)) = self {
                try fields.encode(signal.kind, forKey: .signal)
            }
            try parts.body?.encode(to: encoder)
        }
    }
}

extension Duration {
    fileprivate var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
