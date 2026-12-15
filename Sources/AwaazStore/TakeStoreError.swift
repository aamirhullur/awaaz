import Foundation

/// Why TakeStore could not complete an operation.
public enum TakeStoreError: Error, Sendable, Equatable {
    /// No take has this id.
    case notFound(UUID)
    /// The take was saved without audio.
    case noAudio(UUID)
    /// No meeting has this id.
    case meetingNotFound(UUID)
    /// The meeting is no longer being sorted.
    case meetingNotSorting(UUID)
    /// The meeting is no longer recording.
    case meetingNotRecording(UUID)
    /// A newer reading of the meeting's live speakers is already kept.
    case liveSpeakersOutdated(UUID)
    /// No speaker of that meeting has this id.
    case speakerNotFound(UUID)
    /// No line of that meeting has this id.
    case lineNotFound(Int64)
    /// A meeting date or time cannot be exported.
    case invalidMeetingTime
    /// awaaz.sqlite exists but does not open with the key the custody provided.
    case unreadableDatabase(path: String)
    /// A stored row could not be turned back into its record.
    case corruptRow(id: String, reason: String)
    /// The store was closed, so nothing reads or writes it any more.
    case closed
}
