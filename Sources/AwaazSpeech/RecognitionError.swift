import Foundation

/// Why a recognition session could not start or failed.
public enum RecognitionError: Error, Sendable, Equatable, CustomStringConvertible {
    /// No installed or downloadable speech model matches the locale.
    case localeUnsupported(Locale)
    /// The locale is supported but its model is not installed; `SpeechAssets.install` fixes that.
    case assetsMissing(Locale, SpeechAssetStatus)
    /// The analyzer offered no audio format for the transcriber.
    case formatUnavailable
    /// The analyzer or transcriber failed, with the underlying description.
    case analyzerFailed(String)
    /// `start` was called, or a piece handed over to be heard, while a session was running.
    case alreadyRunning
    /// `finish` was called without a session.
    case notStarted
    /// The audio file could not be opened for transcription.
    case fileUnreadable(URL, String)
    /// The asset download or install failed.
    case installFailed(Locale, String)
    // ADR 0002 D173
    /// The engine's models are still loading or compiling, so the take is refused and the next press tries again.
    case modelsPreparing
    // ADR 0002 D181
    /// A piece handed over to be heard, `seconds` long, was longer than one run of the engine.
    case pieceTooLong(seconds: Double)

    public var description: String {
        switch self {
        case .localeUnsupported(let locale):
            "speech is not supported for \(locale.identifier)"
        case .assetsMissing(let locale, let status):
            "speech assets for \(locale.identifier) are \(status)"
        case .formatUnavailable:
            "no analyzer audio format available"
        case .analyzerFailed(let reason):
            "speech analyzer failed: \(reason)"
        case .alreadyRunning:
            "recognition already running"
        case .notStarted:
            "recognition not started"
        case .fileUnreadable(let url, let reason):
            "cannot read \(url.lastPathComponent): \(reason)"
        case .installFailed(let locale, let reason):
            "installing speech assets for \(locale.identifier) failed: \(reason)"
        case .modelsPreparing:
            "the speech models are still being prepared"
        case .pieceTooLong(let seconds):
            "a piece of \(String(format: "%.1f", seconds)) s is longer than one run of the engine"
        }
    }
}
