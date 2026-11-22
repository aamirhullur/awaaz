import Foundation

enum PasteAgainOutcome: Equatable {
    case pasted
    case copied(focusReturned: Bool)
    case refused
    case failed(String)

    // ADR 0011 D296
    var caption: String? {
        switch self {
        case .pasted: nil
        case .copied: "Copied, paste with Cmd-V"
        case .refused: "Not pasted. The focused field is a password field."
        case .failed(let message): message
        }
    }

    var pill: PreviewPhase? {
        switch self {
        case .pasted: .inserted
        case .copied(let focusReturned): focusReturned ? .clipboardFallback : nil
        case .refused: .error(PreviewPhase.passwordFieldCaption)
        case .failed: nil
        }
    }
}

struct PasteAgainNote: Equatable {
    let take: UUID
    let caption: String
}
