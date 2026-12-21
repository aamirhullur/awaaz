import AwaazCore

// ADR 0019 D1
/// Takes out the words a speaker corrected, restarted or repeated, never adding or changing a word.
public protocol WordCutting: Sendable {
    // ADR 0019 D12
    /// Whether `cut` has a model to run, checked before a take reaches for it.
    var isInstalled: Bool { get }

    // ADR 0019 D13
    /// Starts loading what `cut` needs, so the take that is starting does not wait for it.
    func prepare() async

    /// `text` without the words to cut, or `text` unchanged with the reason when the cut could not run.
    func cut(_ text: ShapedText, by deadline: ContinuousClock.Instant) async -> CutText
}

/// A cut's answer: the text, and why it is the input unchanged when it is.
public struct CutText: Sendable, Equatable {
    // ADR 0019 D9
    /// Why a cut gave back its input.
    public enum Fallback: String, Sendable, Equatable {
        /// The model is not installed.
        case notInstalled
        /// The model could not be loaded.
        case loadFailed
        /// The deadline passed before every part of the text was tagged.
        case deadline
        /// The model failed on this text.
        case failed
        /// The cuts would change what the spoken commands do.
        case changesCommands
    }

    /// The text to use.
    public let text: ShapedText
    /// Why `text` is the input unchanged, nil when the cut ran.
    public let fallback: Fallback?

    /// A cut that ran.
    public static func cut(_ text: ShapedText) -> CutText {
        CutText(text: text, fallback: nil)
    }

    /// The input, unchanged, for `reason`.
    public static func unchanged(_ text: ShapedText, _ reason: Fallback) -> CutText {
        CutText(text: text, fallback: reason)
    }
}
