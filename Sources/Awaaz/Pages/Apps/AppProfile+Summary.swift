import AwaazCore
import Foundation

extension AppProfile {
    var summary: String {
        "\(tone.title), \(rewriteLevel.rawValue) edits"
    }

    var listName: String {
        id == AppProfile.default.id ? "Everything else" : name
    }

    var destination: String {
        id == AppProfile.default.id ? "every other app" : name
    }
}

extension AppProfile.Tone {
    var title: String {
        rawValue.capitalized
    }

    // ADR 0008 D2
    var detail: String {
        switch self {
        case .plain: "Where your wording leaves room, keep it plain and direct."
        case .casual: "Where your wording leaves room, keep it relaxed, as in a chat."
        case .neutral: "Where your wording leaves room, keep it even."
        case .professional: "Where your wording leaves room, keep it polished, as in an email."
        }
    }
}

extension AppProfile.RewriteLevel {
    var title: String {
        rawValue.capitalized
    }

    // ADR 0008 D3
    var detail: String {
        switch self {
        case .light: "Drops fillers and fixes punctuation. Your sentences stay as you said them."
        case .standard: "Also smooths the wording where it stumbles."
        case .full: "Rewrites for clarity, splitting run-ons and tightening the wording."
        }
    }
}
