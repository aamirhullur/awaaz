import Testing

@testable import Awaaz

@Suite struct SidebarTests {
    @Test func theSidebarListsTheFivePagesThenPrivacyAndSettings() {
        #expect(Page.top.map(\.title) == ["Today", "Takes", "Meetings", "Dictionary", "Apps"])
        #expect(Page.bottom.map(\.title) == ["Privacy", "Settings"])
    }

    @Test func everyPageHasExactlyOneRow() {
        #expect(
            (Page.top + Page.bottom).sorted { $0.rawValue < $1.rawValue }
                == Page.allCases.sorted { $0.rawValue < $1.rawValue })
    }

    @Test(arguments: [(0, nil), (1, 1), (3, 3)] as [(Int, Int?)])
    func todayCountsTheTakesThatDidNotLand(missed: Int, expected: Int?) {
        #expect(Page.today.badge(missedToday: missed) == expected)
    }

    @Test(arguments: [Page.takes, .meetings, .dictionary, .apps, .privacy, .settings])
    func noOtherRowHasABadge(page: Page) {
        #expect(page.badge(missedToday: 2) == nil)
    }

    @Test(arguments: Page.allCases)
    func onlyTheGroupHoldingThePageShowsItSelected(page: Page) {
        let top = Page.selection(in: Page.top, page: page)
        let bottom = Page.selection(in: Page.bottom, page: page)
        #expect([top, bottom].compactMap { $0 } == [page])
    }
}
