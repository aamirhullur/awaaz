import Foundation

// ADR 0010 D75
enum Page: String, CaseIterable, Identifiable {
    case today
    case takes
    case meetings
    case dictionary
    case privacy
    case settings

    var id: Self { self }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .today: Brand.Symbol.today
        case .takes: Brand.Symbol.history
        case .meetings: Brand.Symbol.meetings
        case .dictionary: Brand.Symbol.settingsVocabulary
        case .privacy: Brand.Symbol.privacy
        case .settings: Brand.Symbol.settingsGeneral
        }
    }

    // ADR 0006 D48
    static let top: [Page] = [.today, .takes, .meetings, .dictionary]

    static let bottom: [Page] = [.privacy, .settings]

    func badge(missedToday: Int) -> Int? {
        self == .today && missedToday > 0 ? missedToday : nil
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
