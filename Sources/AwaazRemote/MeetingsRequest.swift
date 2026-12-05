import Foundation

/// Asks the app for its recorded meetings; it only reads them.
public enum MeetingsRequest: Sendable, Equatable {
    /// The newest meetings first, at most limit of them.
    case list(limit: Int)
    /// One meeting, as Markdown text or as its fields and lines.
    case show(MeetingReference, MeetingFormat)
}

/// Which meeting a request means.
public enum MeetingReference: Sendable, Equatable {
    case id(UUID)
    /// The meeting that started last.
    case last

    /// Reads `last` or a meeting's id, or nil for anything else.
    public init?(_ text: String) {
        if text == "last" {
            self = .last
        } else if let id = UUID(uuidString: text) {
            self = .id(id)
        } else {
            return nil
        }
    }

    var text: String {
        switch self {
        case .id(let id): id.uuidString
        case .last: "last"
        }
    }
}

/// How a meeting is sent back.
public enum MeetingFormat: String, Sendable, Codable {
    /// The text Copy as Markdown gives on the Meetings page, in text events.
    case markdown
    /// A meeting event, then one line event per line in time order.
    case lines
}
