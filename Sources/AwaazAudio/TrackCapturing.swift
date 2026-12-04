// ADR 0003 D183
/// One track of a call, as `CaptureStream.format` buffers stamped on the host clock: the call app's audio (`CallTap`) or the person's microphone (`TrackMicrophone`) in the app, fakes in tests.
public protocol TrackCapturing: Sendable {
    /// Opens the track and streams it until `stop`, following it as its app's processes or the microphones change.
    func start() async throws -> AsyncStream<CapturedBuffer>
    /// Closes the track once its last buffer is out, and ends its stream. A no-op while idle.
    func stop() async
}
