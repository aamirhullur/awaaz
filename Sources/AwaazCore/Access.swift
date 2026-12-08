/// A kind of request other apps can make, each behind its own switch in Settings, General.
public enum Access: String, Sendable, Codable, CaseIterable {
    /// Hear an audio file the caller sends.
    case hearFiles
    /// List and read takes and meetings.
    case readTakes
    /// Add dictionary words and replacements.
    case changeDictionary
    /// Start, stop, pause and mark a recording.
    case controlRecording
    /// Hand the app who is on a Google Meet call and who speaks, from the Meet extension.
    case meetNames

    /// The switch's name as Settings shows it.
    public var name: String {
        switch self {
        case .hearFiles: "Hear audio files"
        case .readTakes: "Read takes and meetings"
        case .changeDictionary: "Change dictionary"
        case .controlRecording: "Control recording"
        case .meetNames: "Names from Meet"
        }
    }
}
