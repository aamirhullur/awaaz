/// Work the coordinator performs after `TakeMachine.handle(_:)`, in the order returned.
public enum TakeEffect: Sendable, Equatable {
    /// Start the audio tap.
    case startCapture
    /// Stop the audio tap.
    case stopCapture
    /// Start a recognition session biased toward these words.
    case startRecognition(vocabulary: [String])
    /// Flush the recognizer and collect the final transcript.
    case finishRecognition
    /// Run the shaping pass on the raw transcript: spoken commands in every mode, replacements
    /// and snippets outside raw.
    case shape(String, TakeMode)
    /// Run the writer on the shaped text.
    case write(shaped: String, TakeContext, TakeMode)
    /// Paste the text into the focused field.
    case insert(String, TakeContext)
    /// Save the take: final text, raw transcript, context and receipt.
    case store(text: String, raw: String, TakeContext, Receipt?)
    /// Show the preview panel.
    case showPreview
    /// Hide the preview panel.
    case hidePreview
    /// Stop capture, recognition and writing, whichever are running.
    case cancelAll
}
