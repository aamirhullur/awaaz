/// What the app does for the server: report itself and hear a file with its loaded models.
public protocol RemoteHearing: Sendable {
    /// Reports the app's version, its models and whether a take is running.
    func status() async -> RemoteStatus

    /// Hears the open file `audio`, calling updates before it returns; the server closes `audio` after; throws cancelled when its task is cancelled.
    func transcribe(
        _ request: TranscribeRequest, audio: Int32,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript
}
