import Foundation

/// How Paste again on a take that did not land went.
enum PasteAgainOutcome: Equatable {
    /// Pasted into the field focused once the app before awaaz was back in front; the take
    /// now has a receipt.
    case pasted
    /// Left on the clipboard. `focusReturned` says whether the app before awaaz came back to
    /// the front: when it did, nothing in it could take the paste; when it did not, awaaz is
    /// still in front, a take was in flight, or pasting is off.
    case copied(focusReturned: Bool)
    /// Neither pasted nor copied: the focused field is a password field.
    case refused
    /// The take could not be read, or even the copy failed.
    case failed(String)

    /// The line under the take's Paste again for a moment after it ran, or nil when the paste
    /// landed and the marker going says so.
    var caption: String? {
        switch self {
        case .pasted: nil
        case .copied: "Copied, paste with Cmd-V"
        case .refused: "Not pasted. The focused field is a password field."
        case .failed(let message): message
        }
    }

    /// The pill shown over the app the paste went to, or nil when awaaz's window is still in
    /// front and the caption under the take is enough.
    var pill: PreviewPhase? {
        switch self {
        case .pasted: .inserted
        case .copied(let focusReturned): focusReturned ? .clipboardFallback : nil
        case .refused: .error(PreviewPhase.passwordFieldCaption)
        case .failed: nil
        }
    }
}

/// Paste again's caption under one take.
struct PasteAgainNote: Equatable {
    let take: UUID
    let caption: String
}
