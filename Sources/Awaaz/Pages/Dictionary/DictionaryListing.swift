import AwaazCore
import Foundation

struct DictionaryListing: Equatable {
    var replacements: [DictionaryRow] = []
    var snippets: [DictionaryRow] = []
    var neverLearn: [NeverLearnPair] = []
    var counts: [DictionaryRows.Tab: Int] = [:]
    var filterCounts: [DictionaryFilter: Int] = [:]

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
