import Foundation

/// The version of the line protocol every message carries as `v`.
public let remoteProtocolVersion = 1

/// Turns requests and events into JSON lines and back.
public enum Wire {
    enum Field: String, CodingKey {
        case v, type, locale, shaped, live, app, english, take
        case text, heard, engine, reason, limit, id, format
        case signal, names, code, name, start, end, value
    }

    /// One request as a JSON line, newline included.
    public static func line(_ request: Request) -> [UInt8] { encode(Coded.request(request)) }

    /// One event as a JSON line, newline included.
    public static func line(_ event: Event) -> [UInt8] { encode(Coded.event(event)) }

    /// Parses a line, newline excluded, into a request, or says why it cannot be one.
    public static func request(from line: some Collection<UInt8>) -> Result<Request, Rejection> {
        decode(line).flatMap { coded in
            guard case .request(let request) = coded else { return .failure(.unreadableLine) }
            return .success(request)
        }
    }

    /// Parses a line, newline excluded, into an event, or says why it cannot be one.
    public static func event(from line: some Collection<UInt8>) -> Result<Event, Rejection> {
        decode(line).flatMap { coded in
            guard case .event(let event) = coded else { return .failure(.unreadableLine) }
            return .success(event)
        }
    }

    static func encode(_ coded: Coded) -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(coded) else { return [] }
        return Array(data) + [UInt8(ascii: "\n")]
    }

    // ADR 0015 D23
    static func isText(_ bytes: some Collection<UInt8>) -> Bool {
        !bytes.contains(0) && String(validating: bytes, as: UTF8.self) != nil
    }

    static func decode(_ line: some Collection<UInt8>) -> Result<Coded, Rejection> {
        guard isText(line) else { return .failure(.unreadableLine) }
        do {
            return .success(try JSONDecoder().decode(Coded.self, from: Data(line)))
        } catch let rejection as Rejection {
            return .failure(rejection)
        } catch {
            return .failure(.unreadableLine)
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

    enum Coded: Codable {
        case request(Request)
        case event(Event)

        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: Field.self)
            let version = try fields.decode(Int.self, forKey: .v)
            guard version <= remoteProtocolVersion else { throw Rejection.newerProtocol }
            guard version >= 1 else { throw Rejection.unreadableLine }
            switch try fields.decode(Kind.self, forKey: .type) {
            case .status where fields.contains(.app):
                self = .event(
                    .status(
                        RemoteStatus(
                            appVersion: try fields.decode(String.self, forKey: .app),
                            english: try fields.decode(ModelState.self, forKey: .english),
                            takeRunning: try fields.decode(Bool.self, forKey: .take))))
            case .status: self = .request(.status)
            case .cancel: self = .request(.cancel)
            case .meet:
                let meet = MeetSignal.Fields(
                    names: try fields.decodeIfPresent([String].self, forKey: .names),
                    code: try fields.decodeIfPresent(String.self, forKey: .code),
                    name: try fields.decodeIfPresent(String.self, forKey: .name),
                    start: try fields.decodeIfPresent(Double.self, forKey: .start),
                    end: try fields.decodeIfPresent(Double.self, forKey: .end),
                    value: try fields.decodeIfPresent(Bool.self, forKey: .value))
                guard
                    let signal = MeetSignal(
                        kind: try fields.decode(String.self, forKey: .signal), fields: meet)
                else { throw Rejection.unreadableLine }
                self = .request(.meet(signal))
            case .transcribe:
                self = .request(
                    .transcribe(
                        TranscribeRequest(
                            locale: try fields.decodeIfPresent(String.self, forKey: .locale),
                            shaped: try fields.decodeIfPresent(Bool.self, forKey: .shaped) ?? true,
                            live: try fields.decodeIfPresent(Bool.self, forKey: .live) ?? false)))
            case .update:
                self = .event(
                    .update(
                        TranscriptUpdate(text: try fields.decode(String.self, forKey: .text))))
            case .finished:
                let seconds = try fields.decode(Double.self, forKey: .heard)
                guard seconds.isFinite, seconds >= 0 else { throw Rejection.unreadableLine }
                self = .event(
                    .finished(
                        Transcript(
                            text: try fields.decode(String.self, forKey: .text),
                            heard: .seconds(seconds),
                            engine: try fields.decode(Engine.self, forKey: .engine))))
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
                self = .request(
                    .meetings(
                        .show(
                            reference,
                            try fields.decodeIfPresent(MeetingFormat.self, forKey: .format)
                                ?? .markdown)))
            case .meeting:
                self = .event(.meeting(try MeetingInfo(from: decoder)))
            case .meetingLine:
                self = .event(.meetingLine(try MeetingLine(from: decoder)))
            case .text:
                self = .event(.text(try fields.decode(String.self, forKey: .text)))
            case .done:
                self = .event(.done)
            }
        }

        func encode(to encoder: any Encoder) throws {
            var fields = encoder.container(keyedBy: Field.self)
            try fields.encode(remoteProtocolVersion, forKey: .v)
            switch self {
            case .request(.status):
                try fields.encode(Kind.status, forKey: .type)
            case .request(.cancel):
                try fields.encode(Kind.cancel, forKey: .type)
            case .request(.meet(let signal)):
                try fields.encode(Kind.meet, forKey: .type)
                try fields.encode(signal.kind, forKey: .signal)
                switch signal {
                case .roster(let names, let code):
                    try fields.encode(names, forKey: .names)
                    try fields.encodeIfPresent(code, forKey: .code)
                case .speaking(let name, let start):
                    try fields.encode(name, forKey: .name)
                    try fields.encode(start, forKey: .start)
                case .stopped(let name, let end):
                    try fields.encode(name, forKey: .name)
                    try fields.encode(end, forKey: .end)
                case .muted(let value):
                    try fields.encode(value, forKey: .value)
                case .left:
                    break
                }
            case .request(.transcribe(let request)):
                try fields.encode(Kind.transcribe, forKey: .type)
                try fields.encodeIfPresent(request.locale, forKey: .locale)
                try fields.encode(request.shaped, forKey: .shaped)
                try fields.encode(request.live, forKey: .live)
            case .event(.status(let status)):
                try fields.encode(Kind.status, forKey: .type)
                try fields.encode(status.appVersion, forKey: .app)
                try fields.encode(status.english, forKey: .english)
                try fields.encode(status.takeRunning, forKey: .take)
            case .event(.update(let update)):
                try fields.encode(Kind.update, forKey: .type)
                try fields.encode(update.text, forKey: .text)
            case .event(.finished(let transcript)):
                try fields.encode(Kind.finished, forKey: .type)
                try fields.encode(transcript.text, forKey: .text)
                try fields.encode(transcript.heard.seconds, forKey: .heard)
                try fields.encode(transcript.engine, forKey: .engine)
            case .event(.failed(let failure)):
                try fields.encode(Kind.failed, forKey: .type)
                try fields.encode(failure, forKey: .reason)
            case .event(.rejected(let rejection)):
                try fields.encode(Kind.rejected, forKey: .type)
                try fields.encode(rejection, forKey: .reason)
            case .request(.meetings(.list(let limit))):
                try fields.encode(Kind.meetingsList, forKey: .type)
                try fields.encode(limit, forKey: .limit)
            case .request(.meetings(.show(let reference, let format))):
                try fields.encode(Kind.meetingsShow, forKey: .type)
                try fields.encode(reference.text, forKey: .id)
                try fields.encode(format, forKey: .format)
            case .event(.meeting(let meeting)):
                try fields.encode(Kind.meeting, forKey: .type)
                try meeting.encode(to: encoder)
            case .event(.meetingLine(let line)):
                try fields.encode(Kind.meetingLine, forKey: .type)
                try line.encode(to: encoder)
            case .event(.text(let text)):
                try fields.encode(Kind.text, forKey: .type)
                try fields.encode(text, forKey: .text)
            case .event(.done):
                try fields.encode(Kind.done, forKey: .type)
            }
        }
    }
}

extension Duration {
    var seconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
