/// The Settings page's tabs, in order. Dictionary is there only in a build that
/// learns from fixes, since its one setting turns that learning off.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case keys
    case microphone
    case models
    case dictionary
    case history

    var id: Self { self }

    /// The tab's label.
    var title: String {
        switch self {
        case .general: "General"
        case .keys: "Keys"
        case .microphone: "Microphone"
        case .models: "Models"
        case .dictionary: "Dictionary"
        case .history: "History"
        }
    }
}
