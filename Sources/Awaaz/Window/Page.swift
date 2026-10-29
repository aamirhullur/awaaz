import Foundation

/// The window's pages in sidebar order. The page last shown is kept in defaults so the window
/// reopens where it was; a fresh install opens on Today. Today, Takes, Dictionary and Apps sit
/// at the top of the sidebar, Privacy and Settings at the bottom over the mini pill.
enum Page: String, CaseIterable, Identifiable {
    case today
    case takes
    case dictionary
    case apps
    case privacy
    case settings

    var id: Self { self }

    /// The sidebar label and the window's title while the page is in front.
    var title: String {
        switch self {
        case .today: "Today"
        case .takes: "Takes"
        case .dictionary: "Dictionary"
        case .apps: "Apps"
        case .privacy: "Privacy"
        case .settings: "Settings"
        }
    }

    /// The sidebar symbol.
    var symbol: String {
        switch self {
        case .today: Brand.Symbol.today
        case .takes: Brand.Symbol.history
        case .dictionary: Brand.Symbol.settingsVocabulary
        case .apps: Brand.Symbol.apps
        case .privacy: Brand.Symbol.privacy
        case .settings: Brand.Symbol.settingsGeneral
        }
    }

    /// The pages at the top of the sidebar, in order.
    static let top: [Page] = [.today, .takes, .dictionary, .apps]

    /// The pages at the bottom of the sidebar, in order.
    static let bottom: [Page] = [.privacy, .settings]

    /// The count drawn at the trailing end of the page's sidebar row: today's takes that did
    /// not land, beside Today, and nothing at zero or on any other row.
    func badge(missedToday: Int) -> Int? {
        guard self == .today, missedToday > 0 else { return nil }
        return missedToday
    }

    /// Which of `rows` is selected while `page` is in front: its row, or none when the page
    /// sits in the other group, so only one group ever shows a selection.
    static func selection(in rows: [Page], page: Page) -> Page? {
        rows.contains(page) ? page : nil
    }

    /// The page a window with nothing remembered opens on.
    static let fresh = Page.today

    /// The page stored in `defaults`, or Today when nothing valid is stored, such as the
    /// History page an older build remembered.
    static func load(from defaults: UserDefaults) -> Page {
        defaults.string(forKey: SettingsKey.page).flatMap(Page.init(rawValue:)) ?? fresh
    }

    /// Remembers this page in `defaults`.
    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: SettingsKey.page)
    }
}
