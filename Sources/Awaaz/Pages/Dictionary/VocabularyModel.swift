import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

@Observable
final class VocabularyModel {
    private(set) var vocabulary = Vocabulary()
    private(set) var records: [ReplacementRecord] = []
    private(set) var wordRecords: [WordRecord] = []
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
    var sort = DictionarySort.fresh {
        didSet { if sort != oldValue { deriveListing() } }
    }
    // ADR 0011 D204
    var scrollRequest: AnyHashable?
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
        guard let store else {
            vocabulary = Vocabulary()
            records = []
            wordRecords = []
            health = LearnHealth()
            deriveRows()
            return
        }
        do {
            try read(store)
            error = nil
        } catch {
            fail(error)
        }
    }

    func addWord(_ word: String) {
        guard let word = Self.cleaned(word) else { return }
        change { try $0.addWord(word) }
    }

    func removeWord(_ word: String) {
        change { try $0.removeWord(word) }
    }

    // ADR 0009 D62
    func undoAddedWord(_ word: String, heard: String) {
        change { try $0.undoAddedWord(word, heard: heard) }
    }

    func removeLearnedWord(_ word: String) {
        change { try $0.removeLearnedWord(word) }
    }

    func setReplacement(spoken: String, written: String) {
        guard let spoken = Self.cleaned(spoken), let written = Self.cleaned(written) else {
            return
        }
        change { try $0.setReplacement(Replacement(spoken: spoken, written: written)) }
    }

    func removeReplacement(spoken: String) {
        change { try $0.removeReplacement(spoken: spoken) }
    }

    func setSnippet(trigger: String, text: String) {
        guard let trigger = Self.cleaned(trigger), let text = Self.cleaned(text) else { return }
        change { try $0.setSnippet(Snippet(trigger: trigger, text: text)) }
    }

    func removeSnippet(trigger: String) {
        change { try $0.removeSnippet(trigger: trigger) }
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
            try read(store)
            error = nil
        } catch {
            fail(error)
        }
    }

    private func read(_ store: TakeStore) throws {
        vocabulary = try store.vocabulary()
        records = try store.replacementRecords()
        wordRecords = try store.wordRecords()
        health = try store.learnHealth()
        deriveRows()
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

    private func fail(_ error: any Error) {
        self.error = "Vocabulary could not be saved: \(error)"
        Logger.app.error("vocabulary store failed: \(error)")
    }

    private static func cleaned(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
