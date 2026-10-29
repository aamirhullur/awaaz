import Speech

/// Whether the on-device speech model for a locale is present.
public enum SpeechAssetStatus: Sendable, Equatable {
    case unsupported
    case notInstalled
    case downloading
    case installed

    init(_ status: AssetInventory.Status) {
        switch status {
        case .unsupported: self = .unsupported
        case .supported: self = .notInstalled
        case .downloading: self = .downloading
        case .installed: self = .installed
        // A status this build does not know is treated as something an install can fix.
        @unknown default: self = .notInstalled
        }
    }
}
