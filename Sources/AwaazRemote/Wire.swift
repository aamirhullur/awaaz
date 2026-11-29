import Foundation

/// Turns requests and events into JSON lines and back.
public enum Wire {
    enum Field: String, CodingKey {
        case v, type, path, locale, shaped, live, app, english, take
        case committed, tentative, text, heard, engine, reason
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

    static func decode(_ line: some Collection<UInt8>) -> Result<Coded, Rejection> {
        do {
            return .success(try JSONDecoder().decode(Coded.self, from: Data(line)))
        } catch let rejection as Rejection {
            return .failure(rejection)
        } catch {
            return .failure(.unreadableLine)
        }
    }

    enum Kind: String, Codable {
        case status, transcribe, cancel, update, finished, failed, rejected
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
            case .transcribe:
                let path = try fields.decode(String.self, forKey: .path)
                guard path.hasPrefix("/") else { throw Rejection.unreadableLine }
                self = .request(
                    .transcribe(
                        TranscribeRequest(
                            path: path,
                            locale: try fields.decodeIfPresent(String.self, forKey: .locale),
                            shaped: try fields.decodeIfPresent(Bool.self, forKey: .shaped) ?? true,
                            live: try fields.decodeIfPresent(Bool.self, forKey: .live) ?? false)))
            case .update:
                self = .event(
                    .update(
                        TranscriptUpdate(
                            committed: try fields.decode(String.self, forKey: .committed),
                            tentative: try fields.decode(String.self, forKey: .tentative))))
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
                self = .event(.failed(try fields.decode(TranscribeFailure.self, forKey: .reason)))
            case .rejected:
                self = .event(.rejected(try fields.decode(Rejection.self, forKey: .reason)))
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
            case .request(.transcribe(let request)):
                try fields.encode(Kind.transcribe, forKey: .type)
                try fields.encode(request.path, forKey: .path)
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
                try fields.encode(update.committed, forKey: .committed)
                try fields.encode(update.tentative, forKey: .tentative)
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
