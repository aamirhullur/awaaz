/// Whether a capture that would not start on the chosen microphone tries the system default.
public enum CaptureRetry {
    /// True when a pinned device itself refused, gone or unable to start the engine, which the
    /// default input may still do. Never for the default input, which cannot fall back to itself,
    /// nor for a missing grant or a capture already running, which no other device fixes.
    public static func fallsBackToDefault(after error: any Error, pinned: Bool) -> Bool {
        guard pinned, let error = error as? CaptureError else { return false }
        switch error {
        case .deviceGone, .engineFailed:
            return true
        case .microphoneNotAuthorized, .alreadyRunning, .configurationChanged:
            return false
        }
    }

    /// Whether capturing from `device` pins it, which the engine does only for a device other
    /// than the default; nil is the default.
    public static func isPinned(_ device: AudioDevice?) -> Bool {
        device.map { !$0.isDefault } ?? false
    }
}
