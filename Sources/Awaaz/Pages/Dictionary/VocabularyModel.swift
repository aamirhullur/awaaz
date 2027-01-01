import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

@Observable
final class VocabularyModel {
    private(set) var vocabulary = Vocabulary()
    private(set) var records: [ReplacementRecord] = []
    private var wordRecords: [WordRecord] = []
    private(set) var health = LearnHealth()
    private(set) var error: String?
    var tab = DictionaryRows.Tab.all {
        didSet { if tab != oldValue { deriveListing() } }
    }
    var query = "" {
        didSet { if query != oldValue { deriveListing() } }
    }
    var filter = DictionaryFilter.all {
        didSet { if filter != oldValue { deriveListing() } }
    }
    var sort = DictionarySort.name {
        didSet { if sort != oldValue { deriveListing() } }
    }
    // ADR 0011 D204
    var scrollRequest: String?
    // ADR 0011 D213
    private(set) var replacementRows: [DictionaryRow] = []
    private(set) var snippetRows: [DictionaryRow] = []
    @ObservationIgnored private var neverLearnPairs: [NeverLearnPair] = []
    private(set) var shownReplacements: [DictionaryRow] = []
    private(set) var shownSnippets: [DictionaryRow] = []
    private(set) var shownNeverLearn: [NeverLearnPair] = []
    private(set) var isSearching = false
    private(set) var tabCounts: [DictionaryRows.Tab: Int] = [:]
    private(set) var filterCounts: [DictionaryFilter: Int] = [:]
    private(set) var learnSummary = DictionaryLearnSummary.howTo
    private(set) var learnedCount = 0
    private(set) var wordCount = 0
    var store: TakeStore? {
        didSet { reload() }
    }

    func reload() {
        guard store != nil else {
            vocabulary = Vocabulary()
            records = []
            wordRecords = []
            health = LearnHealth()
            deriveRows()
            return
        }
        change { _ in }
    }

    func apply(_ edits: [DictionaryRows.Edit]) {
        for edit in edits {
            change { try edit.apply(to: $0) }
        }
    }

    private func change(_ edit: (TakeStore) throws -> Void) {
        guard let store else {
            Logger.app.error("vocabulary edit dropped: the store is not open")
            return
        }
        do {
            try edit(store)
            vocabulary = try store.vocabulary()
            records = try store.replacementRecords()
            wordRecords = try store.wordRecords()
            health = try store.learnHealth()
            deriveRows()
            error = nil
        } catch {
            self.error = "Vocabulary could not be saved: \(error)"
            Logger.app.error("vocabulary store failed: \(error)")
        }
    }

    private func deriveRows() {
        let replacements = DictionaryRows.replacements(
            from: vocabulary, records: records, words: wordRecords)
        neverLearnPairs = DictionaryRows.neverLearn(from: vocabulary)
        keep(replacements, in: \.replacementRows)
        keep(DictionaryRows.snippets(from: vocabulary), in: \.snippetRows)
        keep(
            DictionaryLearnSummary.make(
                health: health, records: records, replacements: replacements,
                neverLearn: neverLearnPairs),
            in: \.learnSummary)
        keep(replacements.count(where: \.isLearned), in: \.learnedCount)
        keep(replacements.count, in: \.wordCount)
        deriveListing()
    }

    private func deriveListing() {
        let listing = DictionaryListing.make(
            replacements: replacementRows, snippets: snippetRows, neverLearn: neverLearnPairs,
            tab: tab, filter: filter, sort: sort, query: query)
        keep(listing.replacements, in: \.shownReplacements)
        keep(listing.snippets, in: \.shownSnippets)
        keep(listing.neverLearn, in: \.shownNeverLearn)
        keep(listing.counts, in: \.tabCounts)
        keep(listing.filterCounts, in: \.filterCounts)
        keep(!query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, in: \.isSearching)
    }

    // ADR 0011 D214
    private func keep<Value: Equatable>(
        _ value: Value, in path: ReferenceWritableKeyPath<VocabularyModel, Value>
    ) {
        if self[keyPath: path] != value {
            self[keyPath: path] = value
        }
    }
}
