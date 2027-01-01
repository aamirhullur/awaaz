// ADR 0003 D225
/// What a running capture tells its take, besides the audio.
public enum CaptureChange: Sendable, Equatable {
    /// The take carries on with this microphone.
    case moved(AudioDevice)
    /// No microphone is left and the stream has ended by itself, for this reason; `heard` when any audio came before.
    case ended(CaptureError, heard: Bool)
}

// ADR 0003 D157
/// A source of microphone buffers: `MicrophoneCapture` in the app, fakes in tests.
public protocol AudioCapturing: Sendable {
    // ADR 0003 D155
    // ADR 0003 D156
    // ADR 0003 D225
    /// Starts capturing from `device`, or the default input when nil, and streams buffers until `stop`. A microphone kept ready begins the take a moment before `pressed`, or at it when not `preRoll`; when one goes away or refuses, the take carries on with the next of `priority` and `changed` is told.
    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool, priority: [String],
        changed: @escaping @Sendable (CaptureChange) -> Void
    ) async throws -> AsyncStream<CapturedBuffer>
    /// Keeps `device` open between takes, or closes the one kept open when nil. A no-op while a take runs.
    func keepReady(on device: AudioDevice?) async
    /// Stops capturing and ends the stream. Returns what the take ran on, or nil when nothing was running.
    @discardableResult
    func stop() async -> CaptureSummary?
}

extension AudioCapturing {
    /// Starts a take pressed now with no order of microphones to fall back on.
    public func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: .now, preRoll: true, priority: []) { _ in }
    }

    public func keepReady(on device: AudioDevice?) async {}
}
