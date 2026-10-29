import AVFoundation

/// A TCC grant as the app can observe it.
enum PermissionStatus: Equatable {
    case unknown
    case notDetermined
    case granted
    case denied

    init(_ status: AVAuthorizationStatus) {
        switch status {
        case .authorized: self = .granted
        case .notDetermined: self = .notDetermined
        case .denied, .restricted: self = .denied
        @unknown default: self = .unknown
        }
    }
}
