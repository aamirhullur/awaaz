import Foundation

/// A meeting as the list of meetings shows it.
public struct MeetingSummary: Sendable, Equatable {
    public var meeting: MeetingRecord
    /// From its start to its end, or to its last line's end while it has no end.
    public var duration: TimeInterval
    public var lineCount: Int
    /// Its speakers in label order.
    public var speakers: [MeetingSpeakerRecord]

    /// Creates a summary.
    public init(
        meeting: MeetingRecord, duration: TimeInterval, lineCount: Int,
        speakers: [MeetingSpeakerRecord]
    ) {
        self.meeting = meeting
        self.duration = duration
        self.lineCount = lineCount
        self.speakers = speakers
    }
}
