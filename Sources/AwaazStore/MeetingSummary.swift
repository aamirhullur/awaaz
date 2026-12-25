import Foundation

/// A meeting as the list of meetings shows it.
public struct MeetingSummary: Sendable, Equatable {
    public var meeting: MeetingRecord
    /// From its start to its end, or to its last line's end while it has no end.
    public var duration: TimeInterval
    public var lineCount: Int
    /// Its speakers in label order, their voices left unread.
    public var speakers: [MeetingSpeakerRecord]
    /// The text of its first line in time order; nil without lines.
    public var firstLine: String?
    /// The text of its latest line in time order; nil without lines.
    public var lastLine: String?
    /// The speaker its You track's lines point at; nil when they point at none.
    public var you: UUID?

    /// Creates a summary.
    public init(
        meeting: MeetingRecord, duration: TimeInterval, lineCount: Int,
        speakers: [MeetingSpeakerRecord], firstLine: String? = nil, lastLine: String? = nil,
        you: UUID? = nil
    ) {
        self.meeting = meeting
        self.duration = duration
        self.lineCount = lineCount
        self.speakers = speakers
        self.firstLine = firstLine
        self.lastLine = lastLine
        self.you = you
    }
}
