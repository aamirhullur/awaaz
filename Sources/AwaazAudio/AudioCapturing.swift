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
    /// Starts capturing from `device`, or the default input when nil, and streams buffers until `stop`.
    func start(device: AudioDevice?) async throws -> AsyncStream<CapturedBuffer>
    // ADR 0003 D156
    /// `start(device:)` for a take whose key went down at `pressed`: a microphone kept ready begins the take a moment before it.
    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant
    ) async throws -> AsyncStream<CapturedBuffer>
    // ADR 0003 D155
    /// `start(device:pressed:)`, without the ready microphone's audio from before the press when not `preRoll`.
    func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool
    ) async throws -> AsyncStream<CapturedBuffer>
    // ADR 0003 D225
    /// `start(device:pressed:preRoll:)` for a take that carries on with the next microphone of `priority` when one goes away or refuses, telling `changed` about it.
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

    public func start(
        device: AudioDevice?, pressed: ContinuousClock.Instant, preRoll: Bool, priority: [String],
        changed: @escaping @Sendable (CaptureChange) -> Void
    ) async throws -> AsyncStream<CapturedBuffer> {
        try await start(device: device, pressed: pressed, preRoll: preRoll)
    }

    public func keepReady(on device: AudioDevice?) async {}
}
