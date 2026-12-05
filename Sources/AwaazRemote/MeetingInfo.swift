import Foundation

/// One meeting's fields, as a list or a meeting's header sends them.
public struct MeetingInfo: Sendable, Equatable, Codable {
    /// How far along a meeting is.
    public enum State: String, Sendable, Codable {
        case recording
        case sorting
        case ready
        case interrupted
    }

    public let id: UUID
    public let started: Date
    /// Nil while it records, or when the app stopped first.
    public let ended: Date?
    /// Its title, or the call app's name and the word call.
    public let title: String
    /// The call app's name, when it is known.
    public let app: String?
    /// Its length, rounded to whole minutes.
    public let minutes: Int
    public let state: State
    public let lineCount: Int
    /// The names of the other people in it, without the person's own.
    public let people: [String]
    /// The moments the person marked, in seconds from its start; nil in a list.
    public let marks: [Double]?

    /// Makes a meeting's fields.
    public init(
        id: UUID, started: Date, ended: Date?, title: String, app: String?, minutes: Int,
        state: State, lineCount: Int, people: [String], marks: [Double]? = nil
    ) {
        self.id = id
        self.started = started
        self.ended = ended
        self.title = title
        self.app = app
        self.minutes = minutes
        self.state = state
        self.lineCount = lineCount
        self.people = people
        self.marks = marks
    }

    enum Field: String, CodingKey {
        case id, started, ended, title, app, minutes, state, lineCount, people, marks
    }

    /// Reads a meeting's fields, its times as ISO 8601 text.
    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Field.self)
        id = try fields.decode(UUID.self, forKey: .id)
        started = try Self.date(try fields.decode(String.self, forKey: .started))
        ended = try fields.decodeIfPresent(String.self, forKey: .ended).map(Self.date)
        title = try fields.decode(String.self, forKey: .title)
        app = try fields.decodeIfPresent(String.self, forKey: .app)
        minutes = try fields.decode(Int.self, forKey: .minutes)
        state = try fields.decode(State.self, forKey: .state)
        lineCount = try fields.decode(Int.self, forKey: .lineCount)
        people = try fields.decode([String].self, forKey: .people)
        marks = try fields.decodeIfPresent([Double].self, forKey: .marks)
    }

    /// Writes a meeting's fields, its times as ISO 8601 text.
    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: Field.self)
        try fields.encode(id, forKey: .id)
        try fields.encode(Self.text(started), forKey: .started)
        try fields.encodeIfPresent(ended.map(Self.text), forKey: .ended)
        try fields.encode(title, forKey: .title)
        try fields.encodeIfPresent(app, forKey: .app)
        try fields.encode(minutes, forKey: .minutes)
        try fields.encode(state, forKey: .state)
        try fields.encode(lineCount, forKey: .lineCount)
        try fields.encode(people, forKey: .people)
        try fields.encodeIfPresent(marks, forKey: .marks)
    }

    static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func text(_ date: Date) -> String { date.formatted(style) }

    static func date(_ text: String) throws -> Date { try style.parse(text) }
}
