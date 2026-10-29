import Foundation

/// Why TakeStore could not complete an operation.
public enum TakeStoreError: Error, Sendable, Equatable {
    /// No take has this id.
    case notFound(UUID)
    /// The take was saved without audio.
    case noAudio(UUID)
    /// awaaz.sqlite exists but does not open with the key the custody provided.
    case unreadableDatabase(path: String)
    /// A stored row could not be turned back into a TakeRecord.
    case corruptRow(id: String, reason: String)
}
