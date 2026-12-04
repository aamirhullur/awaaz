import Foundation

/// A name a meeting's call showed, which that meeting's dictionary uses.
public struct MeetingName: Sendable, Equatable, Codable {
    /// Where the name came from.
    public enum Source: String, Sendable, Codable {
        /// Google Meet's list of people in the call.
        case meet
        /// The calendar invite.
        case invite
    }

    public var name: String
    public var source: Source

    /// Creates a name.
    public init(name: String, source: Source) {
        self.name = name
        self.source = source
    }
}
