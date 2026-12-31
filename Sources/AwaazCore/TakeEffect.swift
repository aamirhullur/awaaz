/// Work the coordinator performs after `TakeMachine.handle(_:)`, in the order returned.
public enum TakeEffect: Sendable, Equatable {
    case startCapture
    case stopCapture
    /// Start a recognition session biased toward these words.
    case startRecognition(vocabulary: [String])
    /// Flush the recognizer and collect the final transcript.
    case finishRecognition
    /// Run the shaping pass on the raw transcript: spoken commands in every mode, replacements and snippets outside raw.
    case shape(String, TakeMode)
    case insert(String, TakeContext)
    /// Save the take: final text, raw transcript, context and receipt.
    case store(text: String, raw: String, TakeContext, Receipt?)
    case showPreview
    case hidePreview
    /// Stop capture and recognition, whichever are running.
    case cancelAll
}
