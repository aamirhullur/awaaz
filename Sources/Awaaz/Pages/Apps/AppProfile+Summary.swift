import AwaazCore
import Foundation

extension AppProfile {
    /// The line under the profile's name on the Apps page: its tone and how far the writer
    /// may edit, such as Plain, light edits.
    var summary: String {
        "\(tone.title), \(rewriteLevel.rawValue) edits"
    }

    /// The name the Apps page lists it under: the Default reads as Everything else, the apps it
    /// answers for.
    var listName: String {
        id == AppProfile.default.id ? "Everything else" : name
    }

    /// Where its writing lands, for the Apps page's sentences: the profile's name, or every
    /// other app for the Default.
    var destination: String {
        id == AppProfile.default.id ? "every other app" : name
    }
}

extension AppProfile.Tone {
    /// The pop-up title: the tone capitalised.
    var title: String {
        rawValue.capitalized
    }

    /// One line on what the tone does, as the writer's prompt words it.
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
    /// The pop-up title: the level capitalised.
    var title: String {
        rawValue.capitalized
    }

    /// One line on how far the writer goes, as the writer's prompt words it.
    var detail: String {
        switch self {
        case .light: "Drops fillers and fixes punctuation. Your sentences stay as you said them."
        case .standard: "Also smooths the wording where it stumbles."
        case .full: "Rewrites for clarity, splitting run-ons and tightening the wording."
        }
    }
}
