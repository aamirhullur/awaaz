import Foundation
import Testing

@testable import Awaaz

@Suite struct PageTests {
    // A path names a suite in the temporary folder: a plain name left an empty plist in
    // ~/Library/Preferences for every test, removePersistentDomain or not.
    private let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suite))
    }

    @Test(arguments: Page.allCases)
    func aPageRoundTripsThroughDefaults(page: Page) throws {
        let defaults = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        page.save(to: defaults)
        #expect(Page.load(from: defaults) == page)
    }

    @Test func aFreshInstallOpensToday() throws {
        let defaults = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(Page.load(from: defaults) == .today)
    }

    @Test(arguments: ["history", ""])
    func aPageThatIsNoLongerOneOpensToday(stored: String) throws {
        let defaults = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(stored, forKey: SettingsKey.page)
        #expect(Page.load(from: defaults) == .today)
    }

    @Test func thePagesAreInSidebarOrder() {
        #expect(
            Page.allCases.map(\.title) == [
                "Today", "Takes", "Dictionary", "Apps", "Privacy", "Settings",
            ])
    }
}
