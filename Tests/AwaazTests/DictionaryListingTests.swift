import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct DictionaryListingTests {
    private static let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private static func rule(
        _ heard: String, _ written: String, _ origin: ReplacementOrigin, minutes: Double,
        fired: Int = 0
    ) -> DictionaryRow {
        DictionaryRow(
            heard: heard, written: written,
            history: .init(
                origin: origin, createdAt: day.addingTimeInterval(minutes * 60), appName: nil,
                firedCount: fired))
    }

    /// A to Z, as the model keeps them: two learned rules, a typed one and two words.
    private let replacements = [
        rule("awaz", "awaaz", .typed, minutes: 1, fired: 4),
        rule("get hub", "GitHub", .learned, minutes: 3),
        DictionaryRow(heard: "Parakeet", written: "Parakeet"),
        DictionaryRow(heard: "SwiftUI", written: "SwiftUI"),
        rule("tide field", "Tidefield", .learned, minutes: 2, fired: 7),
    ]
    private let snippets = [
        DictionaryRow(heard: "my email", written: "sam@example.com"),
        DictionaryRow(heard: "sign off", written: "Thanks, Sam"),
    ]
    private let neverLearn = [
        NeverLearnPair(heard: "their", written: "there", at: day),
        NeverLearnPair(heard: "two", written: "too", at: day.addingTimeInterval(60)),
    ]

    private func listing(
        tab: DictionaryRows.Tab = .all, filter: DictionaryFilter = .all,
        sort: DictionarySort = .name, query: String = ""
    ) -> DictionaryListing {
        DictionaryListing.make(
            replacements: replacements, snippets: snippets, neverLearn: neverLearn, tab: tab,
            filter: filter, sort: sort, query: query)
    }

    @Test func allListsEveryRowAndCountsEveryTab() {
        let listing = listing()
        #expect(listing.replacements == replacements)
        #expect(listing.snippets == snippets)
        #expect(listing.neverLearn == neverLearn)
        #expect(listing.counts == [.all: 5, .learned: 2, .snippets: 2, .neverLearn: 2])
        #expect(listing.filterCounts == [.all: 5, .words: 2, .replacements: 3, .unused: 1])
    }

    @Test func learnedListsOnlyWhatWasLearnedAndCountsTheFilterThere() {
        let listing = listing(tab: .learned)
        #expect(listing.replacements.map(\.heard) == ["get hub", "tide field"])
        #expect(listing.filterCounts == [.all: 2, .words: 0, .replacements: 2, .unused: 1])
    }

    @Test(arguments: [
        (DictionaryFilter.words, ["Parakeet", "SwiftUI"]),
        (.replacements, ["awaz", "get hub", "tide field"]),
        (.unused, ["get hub"]),
    ])
    func theFilterNarrowsTheReplacementsAndTheirTabs(
        filter: DictionaryFilter, heard: [String]
    ) {
        let listing = listing(filter: filter)
        #expect(listing.replacements.map(\.heard) == heard)
        #expect(listing.counts[.all] == heard.count)
        // Snippets and Never learn are not the filter's to narrow.
        #expect(listing.counts[.snippets] == 2)
        #expect(listing.counts[.neverLearn] == 2)
    }

    @Test func theFilterNarrowsLearnedToo() {
        let listing = listing(tab: .learned, filter: .unused)
        #expect(listing.replacements.map(\.heard) == ["get hub"])
        #expect(listing.counts[.learned] == 1)
        #expect(self.listing(filter: .words).counts[.learned] == 0)
    }

    @Test func theSearchNarrowsEveryListAndEveryCount() {
        let listing = listing(query: " SCALE ")
        #expect(listing.replacements.map(\.heard) == ["tide field"])
        #expect(listing.snippets.isEmpty)
        #expect(listing.counts == [.all: 1, .learned: 1, .snippets: 0, .neverLearn: 0])
        #expect(listing.filterCounts == [.all: 1, .words: 0, .replacements: 1, .unused: 0])
        #expect(self.listing(query: "there").neverLearn.map(\.heard) == ["their"])
        #expect(self.listing(query: "sam").snippets.count == 2)
    }

    @Test func theSortOrdersTheReplacementsAndTheNeverLearnPairs() {
        #expect(
            listing(sort: .newest).replacements.map(\.heard)
                == ["get hub", "tide field", "awaz", "Parakeet", "SwiftUI"])
        #expect(
            listing(sort: .mostUsed).replacements.map(\.heard)
                == ["tide field", "awaz", "get hub", "Parakeet", "SwiftUI"])
        #expect(listing(sort: .newest).neverLearn.map(\.heard) == ["two", "their"])
        #expect(listing(sort: .mostUsed).neverLearn == neverLearn)
        // A snippet has nothing to sort by but what is said.
        #expect(listing(sort: .newest).snippets == snippets)
    }

    @Test func theSortTheFilterAndTheSearchWorkTogether() {
        let listing = listing(filter: .replacements, sort: .mostUsed, query: "a")
        #expect(listing.replacements.map(\.heard) == ["tide field", "get hub"])
    }

    @Test func aTabWithoutReplacementsKeepsAllsRows() {
        #expect(listing(tab: .snippets).replacements == listing().replacements)
        #expect(listing(tab: .neverLearn).filterCounts == listing().filterCounts)
    }

    @Test func aFilterNamesItsCountInTheMenuAndAllKindsDoesNot() {
        #expect(DictionaryFilter.all.menuTitle(count: 12) == "All kinds")
        #expect(DictionaryFilter.words.menuTitle(count: 2) == "Words (2)")
        #expect(DictionaryFilter.unused.menuTitle(count: 0) == "Never used (0)")
    }
}
