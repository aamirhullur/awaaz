import AwaazCore
import Foundation

/// What the Dictionary page lists for the tab in front, the filter, the sort and the search:
/// the three lists as shown, each tab's count and each filter choice's.
struct DictionaryListing: Equatable {
    /// The Replacements rows of the tab in front, All's on a tab that shows none, after the
    /// search and the filter, in the sort's order.
    var replacements: [DictionaryRow] = []
    /// The snippets the search matches, A to Z: a snippet has no date and no count to sort by.
    var snippets: [DictionaryRow] = []
    /// The never learn pairs the search matches, in the sort's order.
    var neverLearn: [NeverLearnPair] = []
    /// Each tab's count of what it would list.
    var counts: [DictionaryRows.Tab: Int] = [:]
    /// Each filter choice's count of the rows it would leave on the tab in front.
    var filterCounts: [DictionaryFilter: Int] = [:]

    /// The listing of `replacements`, `snippets` and `neverLearn`, each as stored and A to Z.
    /// The filter narrows All and Learned only; a sort a list has no date or count for leaves
    /// it A to Z.
    static func make(
        replacements: [DictionaryRow], snippets: [DictionaryRow], neverLearn: [NeverLearnPair],
        tab: DictionaryRows.Tab, filter: DictionaryFilter, sort: DictionarySort, query: String
    ) -> DictionaryListing {
        let searched = replacements.filter { $0.matches(query) }
        let learned = searched.filter(\.isLearned)
        let inFront = tab == .learned ? learned : searched
        let snippets = snippets.filter { $0.matches(query) }
        let neverLearn = neverLearn.filter {
            DictionaryRow(heard: $0.heard, written: $0.written).matches(query)
        }
        return DictionaryListing(
            replacements: sort.ordered(inFront.filter(filter.admits)),
            snippets: snippets,
            neverLearn: sort.ordered(neverLearn),
            counts: [
                .all: searched.count(where: filter.admits),
                .learned: learned.count(where: filter.admits),
                .snippets: snippets.count,
                .neverLearn: neverLearn.count,
            ],
            filterCounts: Dictionary(
                uniqueKeysWithValues: DictionaryFilter.allCases.map { choice in
                    (choice, inFront.count(where: choice.admits))
                }))
    }
}
