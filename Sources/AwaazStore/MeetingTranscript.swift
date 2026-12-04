import Foundation

/// One meeting with its speakers in label order and its lines in time order.
public struct MeetingTranscript: Sendable, Equatable, Codable {
    public var meeting: MeetingRecord
    public var speakers: [MeetingSpeakerRecord]
    /// Every line, or from a search only the lines that matched.
    public var lines: [MeetingLineRecord]

    /// Creates a transcript.
    public init(
        meeting: MeetingRecord, speakers: [MeetingSpeakerRecord], lines: [MeetingLineRecord]
    ) {
        self.meeting = meeting
        self.speakers = speakers
        self.lines = lines
    }
}
