import Foundation

/// Sorts one call's voices from its audio as it arrives: the speaker pass in the app, fakes in tests.
public protocol VoiceSorting: AnyObject {
    /// Adds 16 kHz mono samples that start `start` seconds into the call; once its task is cancelled it throws `CancellationError`, and the same samples can be added again.
    func add(_ samples: [Float], at start: TimeInterval) async throws
    /// Sorts the call's voices from everything added, and lets go of what sorting them needed.
    func finish() async throws -> SpeakerSorting
}
