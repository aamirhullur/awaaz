import Foundation

// ADR 0010 D75
enum Page: String, CaseIterable, Identifiable {
    case today
    case takes
    case meetings
    case dictionary
    case apps
    case privacy
    case settings

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .takes: "Takes"
        case .meetings: "Meetings"
        case .dictionary: "Dictionary"
        case .apps: "Apps"
        case .privacy: "Privacy"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .today: Brand.Symbol.today
        case .takes: Brand.Symbol.history
        case .meetings: Brand.Symbol.meetings
        case .dictionary: Brand.Symbol.settingsVocabulary
        case .apps: Brand.Symbol.apps
        case .privacy: Brand.Symbol.privacy
        case .settings: Brand.Symbol.settingsGeneral
        }
    }

    static let top: [Page] = [.today, .takes, .meetings, .dictionary, .apps]

    static let bottom: [Page] = [.privacy, .settings]

    func badge(missedToday: Int) -> Int? {
        guard self == .today, missedToday > 0 else { return nil }
        return missedToday
    }

    // ADR 0011 D323
    static func selection(in rows: [Page], page: Page) -> Page? {
        rows.contains(page) ? page : nil
    }

    static let fresh = Page.today

    // ADR 0010 D76
    static func load(from defaults: UserDefaults) -> Page {
        defaults.string(forKey: SettingsKey.page).flatMap(Page.init(rawValue:)) ?? fresh
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: SettingsKey.page)
    }
}
