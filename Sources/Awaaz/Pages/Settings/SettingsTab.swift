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
        switch self {
        case .general: "General"
        case .keys: "Keys"
        case .microphone: "Microphone"
        case .models: "Models"
        case .dictionary: "Dictionary"
        case .meetings: "Meetings"
        case .history: "History"
        }
    }
}
