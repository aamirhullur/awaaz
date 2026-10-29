import AVFoundation

/// Why capture could not start, or why a running stream ended on its own.
public enum CaptureError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The microphone grant is missing; the app asks for it, this module never does.
    case microphoneNotAuthorized(AVAuthorizationStatus)
    /// `start` was called while a stream was already running.
    case alreadyRunning
    /// The requested device is no longer attached.
    case deviceGone(AudioDevice)
    /// The engine or its tap refused to start, with the underlying description.
    case engineFailed(String)
    /// The engine's configuration changed mid take (device unplugged, rate changed) and the stream ended.
    case configurationChanged

    public var description: String {
        switch self {
        case .microphoneNotAuthorized(let status):
            "microphone not authorized (status \(status.rawValue))"
        case .alreadyRunning:
            "capture already running"
        case .deviceGone(let device):
            "input device \(device.name) is gone"
        case .engineFailed(let reason):
            "audio engine failed: \(reason)"
        case .configurationChanged:
            "audio configuration changed during capture"
        }
    }
}
