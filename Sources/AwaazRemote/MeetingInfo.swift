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
}
