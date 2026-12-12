import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@Suite struct PageTests {
    private let defaults = TestDefaults()

    @Test(arguments: Page.allCases)
    func aPageRoundTripsThroughDefaults(page: Page) throws {
        page.save(to: defaults)
        #expect(Page.load(from: defaults) == page)
    }

    @Test func aFreshInstallOpensToday() throws {
        #expect(Page.load(from: defaults) == .today)
    }

    @Test(arguments: ["history", "apps", ""])
    func aPageThatIsNoLongerOneOpensToday(stored: String) throws {
        defaults.set(stored, forKey: SettingsKey.page)
        #expect(Page.load(from: defaults) == .today)
    }

    @Test func thePagesAreInSidebarOrder() {
        #expect(
            Page.allCases.map(\.title) == [
                "Today", "Takes", "Meetings", "Dictionary", "Privacy", "Settings",
            ])
    }
}
