import Foundation

/// Why a `TakeRecorder` could not create, extend or close its file.
public enum RecordingError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The m4a could not be created at the URL.
    case cannotCreate(URL, String)
    /// The encoder refused a buffer.
    case writeFailed(URL, String)
    /// The recorder was already finished.
    case finished(URL)

    public var description: String {
        switch self {
        case .cannotCreate(let url, let reason):
            "cannot create \(url.lastPathComponent): \(reason)"
        case .writeFailed(let url, let reason):
            "write to \(url.lastPathComponent) failed: \(reason)"
        case .finished(let url):
            "\(url.lastPathComponent) is already finished"
        }
    }
}
