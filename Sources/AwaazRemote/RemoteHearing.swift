/// What the app does for the server: report itself and hear a file with its loaded models.
public protocol RemoteHearing: Sendable {
    /// Reports the app's version, its models and whether a take is running.
    func status() async -> RemoteStatus

    /// Hears a file, calling updates before it returns; throws cancelled when its task is cancelled.
    func transcribe(
        _ request: TranscribeRequest, updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript
}
