/// What the app does for the server: report itself, hear a file with its loaded models and read its meetings.
public protocol RemoteHearing: Sendable {
    /// Reports the app's version, its models and whether a take is running.
    func status() async -> RemoteStatus

    /// Hears the open file `audio`, calling updates before it returns; the server closes `audio` after; throws cancelled when its task is cancelled.
    func transcribe(
        _ request: TranscribeRequest, audio: Int32,
        updates: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async throws(TranscribeFailure) -> Transcript

    /// Whether the person lets other apps make this request; the server asks before serving each one that needs a switch, served or not.
    func allows(_ ask: Ask) async -> Bool

    /// Reads meetings without changing them; throws notFound for a meeting the store does not hold.
    func meetings(_ request: MeetingsRequest) async throws(TranscribeFailure) -> Reply

    /// Takes one signal from a Meet call, in the order it was sent; `call` is the same for every signal of one connection, which ends with left.
    func meet(_ signal: MeetSignal, call: Int) async
}
