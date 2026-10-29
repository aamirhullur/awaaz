import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

@Suite struct DictionarySortTests {
    private static let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// A Replacements row added `days` after the first, fired `fired` times.
    private func rule(_ heard: String, days: Double? = nil, fired: Int = 0) -> DictionaryRow {
        DictionaryRow(
            heard: heard, written: heard.uppercased(),
            history: .init(
                origin: .typed, createdAt: days.map { Self.day.addingTimeInterval($0 * 86_400) },
                appName: nil, firedCount: fired))
    }

    private func word(_ word: String) -> DictionaryRow {
        DictionaryRow(heard: word, written: word)
    }

    @Test func aToZLeavesTheRowsAsGiven() {
        let rows = [rule("alpha", days: 1), word("beta"), rule("gamma", days: 3)]
        #expect(DictionarySort.name.ordered(rows) == rows)
    }

    @Test func newestPutsTheLatestFirstAndTheUndatedLastAToZ() {
        let rows = [
            rule("alpha", days: 1), word("beta"), rule("delta"), rule("gamma", days: 3),
            rule("omega", days: 2),
        ]
        #expect(
            DictionarySort.newest.ordered(rows).map(\.heard)
                == ["gamma", "omega", "alpha", "beta", "delta"])
    }

    @Test func mostUsedPutsTheBusiestFirstTiesAToZAndWordsLast() {
        let rows = [
            rule("alpha", fired: 2), word("beta"), rule("delta", fired: 9), rule("gamma"),
            rule("omega", fired: 2),
        ]
        #expect(
            DictionarySort.mostUsed.ordered(rows).map(\.heard)
                == ["delta", "alpha", "omega", "gamma", "beta"])
    }

    @Test func neverLearnPairsSortByWhenTheyWentOn() {
        let pairs = [
            NeverLearnPair(heard: "a", written: "b", at: Self.day),
            NeverLearnPair(heard: "c", written: "d"),
            NeverLearnPair(heard: "e", written: "f", at: Self.day.addingTimeInterval(60)),
        ]
        #expect(DictionarySort.newest.ordered(pairs).map(\.heard) == ["e", "a", "c"])
        #expect(DictionarySort.name.ordered(pairs) == pairs)
        #expect(DictionarySort.mostUsed.ordered(pairs) == pairs)
    }

    @Test func aTabOffersOnlyTheSortsItsRowsCanTake() {
        #expect(DictionaryRows.Tab.all.sorts == DictionarySort.allCases)
        #expect(DictionaryRows.Tab.learned.sorts == DictionarySort.allCases)
        #expect(DictionaryRows.Tab.snippets.sorts == [.name])
        #expect(DictionaryRows.Tab.neverLearn.sorts == [.name, .newest])
        #expect(DictionaryRows.Tab.snippets.sort(for: .mostUsed) == .name)
        #expect(DictionaryRows.Tab.neverLearn.sort(for: .newest) == .newest)
        #expect(DictionaryRows.Tab.neverLearn.sort(for: .mostUsed) == .name)
    }

    @Test func theSortIsRememberedAndAnUnknownOneReadsAToZ() throws {
        // A path names a suite in the temporary folder: a plain name left an empty plist in
        // ~/Library/Preferences for every test, removePersistentDomain or not.
        let suite = NSTemporaryDirectory() + "awaaz-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(DictionarySort.load(from: defaults) == .name)
        DictionarySort.mostUsed.save(to: defaults)
        #expect(DictionarySort.load(from: defaults) == .mostUsed)
        defaults.set("byMood", forKey: SettingsKey.dictionarySort)
        #expect(DictionarySort.load(from: defaults) == .name)
    }
}
