/// Why a take stopped short.
public enum TakeFailure: Sendable, Equatable, Error {
    /// The audio tap could not start or died.
    case captureFailed(String)
    /// The recognizer could not start or died.
    case recognitionFailed(String)
    /// The writer produced nothing within the budget.
    case writerTimedOut
    /// No editable field was focused when it was time to paste.
    case noEditableTarget
    /// History could not be written.
    case storeFailed(String)
    /// The English model was still loading or compiling when the take began.
    case enginePreparing
    /// The take was still running long after its release and was dropped.
    case stuck
}

extension TakeFailure: CustomStringConvertible {
    /// A short sentence for the preview and the log.
    public var description: String {
        switch self {
        case .captureFailed(let reason): "Microphone capture failed: \(reason)"
        case .recognitionFailed(let reason): "Speech recognition failed: \(reason)"
        case .writerTimedOut: "The writer timed out"
        case .noEditableTarget: "No text field is focused"
        case .storeFailed(let reason): "Saving the take failed: \(reason)"
        case .enginePreparing: "The English model is still being prepared"
        case .stuck: "The take did not finish"
        }
    }
}
