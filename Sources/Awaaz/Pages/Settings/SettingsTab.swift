import Foundation

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case keys
    case microphone
    case models
    case dictionary
    case meetings
    case history

    var id: Self { self }

    var title: String {
        rawValue.capitalized
    }
}
