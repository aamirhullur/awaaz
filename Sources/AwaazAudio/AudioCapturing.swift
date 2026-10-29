/// A source of microphone buffers: `MicrophoneCapture` in the app, fakes in tests.
///
/// The stream's promise, which every consumer relies on: one format for the whole take
/// (`CaptureStream.format`, 16 kHz mono Float32), and buffers back to back, each one's sample
/// time the frames sent before it. SpeechAnalyzer fails a session whose audio goes back in time.
public protocol AudioCapturing: Sendable {
    /// Starts capturing from `device`, or the default input when nil, and streams buffers until `stop`.
    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer>
    /// `start(device:)` for a take whose key went down at `pressed`: a microphone kept ready
    /// begins the take a moment before it, so a first word spoken with the press is whole.
    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant
    ) async throws -> AsyncStream<CapturedBuffer>
    /// `start(device:pressed:)`, without the ready microphone's audio from before the press
    /// when not `preRoll`: a take that muted other audio at its press, where that audio is
    /// what was playing.
    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer>
    /// Keeps `device` open between takes, or closes the one kept open when nil. A no-op while a
    /// take runs.
    func keepReady(on device: AudioDevice?) async
    /// Stops capturing and ends the stream. Returns what the take ran on, or nil when nothing
    /// was running.
    @discardableResult
    func stop() async -> CaptureSummary?
    /// Why the last stream ended on its own, or nil when it ended through `stop` or has not ended.
    var failure: CaptureError? { get async }
}

extension AudioCapturing {
    public var failure: CaptureError? { nil }

    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device)
    }

    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: pressed)
    }

    public func keepReady(on device: AudioDevice?) async {}
}
