import Foundation

/// Everything stored for one meeting: its record, speakers, lines, the names its call showed, its speaking marks and the person's own marks.
public struct StoredMeeting: Sendable, Equatable, Codable {
    public var meeting: MeetingRecord
    /// Its speakers in label order.
    public var speakers: [MeetingSpeakerRecord]
    /// Its lines in time order.
    public var lines: [MeetingLineRecord]
    public var names: [MeetingName]
    public var marks: [SpeakingMark]
    /// The moments the person marked, in seconds since the meeting began, in time order.
    public var bookmarks: [TimeInterval]

    /// Creates a stored meeting.
    public init(
        meeting: MeetingRecord, speakers: [MeetingSpeakerRecord], lines: [MeetingLineRecord],
        names: [MeetingName], marks: [SpeakingMark], bookmarks: [TimeInterval] = []
    ) {
        self.meeting = meeting
        self.speakers = speakers
        self.lines = lines
        self.names = names
        self.marks = marks
        self.bookmarks = bookmarks
    }
}
