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
            switch edit {
            case .addWord(let word): change { try $0.addWord(word) }
            case .removeWord(let word): removeWord(word)
            case .removeLearnedWord(let word): change { try $0.removeLearnedWord(word) }
            case .setReplacement(let spoken, let written):
                setReplacement(spoken: spoken, written: written)
            case .removeReplacement(let spoken): removeReplacement(spoken: spoken)
            case .removeLearned(let spoken): removeLearned(spoken: spoken)
            case .setSnippet(let trigger, let text):
                change { try $0.setSnippet(Snippet(trigger: trigger, text: text)) }
            case .removeSnippet(let trigger): change { try $0.removeSnippet(trigger: trigger) }
            }
        }
    }

    func removeWord(_ word: String) {
        change { try $0.removeWord(word) }
    }

    // ADR 0009 D62
    func undoAddedWord(_ word: String, heard: String) {
        change { try $0.undoAddedWord(word, heard: heard) }
    }

    func setReplacement(spoken: String, written: String) {
        let row = DictionaryRow(heard: spoken, written: written).trimmed
        guard !row.heard.isEmpty, !row.written.isEmpty else { return }
        change { try $0.setReplacement(Replacement(spoken: row.heard, written: row.written)) }
    }

    func removeReplacement(spoken: String) {
        change { try $0.removeReplacement(spoken: spoken) }
    }

    func removeLearned(spoken: String) {
        change { try $0.removeReplacement(spoken: spoken, neverLearn: true) }
    }

    func removeNeverLearn(_ pair: NeverLearnPair) {
        change { try $0.removeNeverLearn(heard: pair.heard, written: pair.written) }
    }

    // ADR 0009 D63
    func removeAllLearned() {
        change { try $0.removeLearnedReplacements() }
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
