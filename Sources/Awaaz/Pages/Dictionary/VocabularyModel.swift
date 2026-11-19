import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

/// The personal dictionary, replacements and snippets: read from the store, edited in Settings,
/// and read again by the coordinator at every hotkey down.
@Observable
final class VocabularyModel {
    private(set) var vocabulary = Vocabulary()
    /// Every replacement with where it came from and how it has fared, for the Dictionary page.
    private(set) var records: [ReplacementRecord] = []
    /// Every dictionary word with where it came from, for the Dictionary page.
    private(set) var wordRecords: [WordRecord] = []
    /// What learning from fixes has done, for the Dictionary page's health line.
    private(set) var health = LearnHealth()
    /// The last store failure, shown under the editor.
    private(set) var error: String?
    /// The Dictionary page's tab in front.
    var tab = DictionaryRows.Tab.all {
        didSet { if tab != oldValue { deriveListing() } }
    }
    /// The Dictionary page's search, over every tab.
    var query = "" {
        didSet { if query != oldValue { deriveListing() } }
    }
    /// The Dictionary page's filter, over the Replacements rows.
    var filter = DictionaryFilter.all {
        didSet { if filter != oldValue { deriveListing() } }
    }
    /// The order of the Dictionary page's lists.
    var sort = DictionarySort.fresh {
        didSet { if sort != oldValue { deriveListing() } }
    }
    /// Every Replacements row as stored, A to Z, the search and the filter aside, for the
    /// taken heard side check. Kept, with everything below, and worked out again only when the
    /// store is read or the tab, the search, the filter or the sort change: the page reads
    /// them on every update, and an update that changed none of them leaves its lists alone.
    private(set) var replacementRows: [DictionaryRow] = []
    /// Every snippet as stored, A to Z.
    private(set) var snippetRows: [DictionaryRow] = []
    /// Every never learn pair as stored, A to Z.
    @ObservationIgnored private var neverLearnPairs: [NeverLearnPair] = []
    /// The Replacements rows the page shows, after the tab, the search, the filter and the sort.
    private(set) var shownReplacements: [DictionaryRow] = []
    /// The snippets the search matches.
    private(set) var shownSnippets: [DictionaryRow] = []
    /// The never learn pairs the search matches, in the sort's order.
    private(set) var shownNeverLearn: [NeverLearnPair] = []
    /// Whether the search has anything in it.
    private(set) var isSearching = false
    /// Each tab's count of what it lists.
    private(set) var tabCounts: [DictionaryRows.Tab: Int] = [:]
    /// Each filter choice's count on the tab in front.
    private(set) var filterCounts: [DictionaryFilter: Int] = [:]
    /// The strip at the top of the page, counting the rows Learned and Never learn list.
    private(set) var learnSummary = DictionaryLearnSummary.howTo
    /// How many rules were learned from fixes, the search aside.
    private(set) var learnedCount = 0
    /// How many rows All lists, whatever the search and the filter.
    private(set) var wordCount = 0
    /// The history store once it is open; edits are dropped with a log line before that.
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

    /// Undoes a word a fix added for `heard`, as the notice's Undo does: the second undo of the
    /// same pair puts it on never learn.
    func undoAddedWord(_ word: String, heard: String) {
        change { try $0.undoAddedWord(word, heard: heard) }
    }

    /// Removes a word a fix added, as Remove on the Dictionary page does, and puts the pair it
    /// was learned from on never learn.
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

    /// Removes a learned replacement, as Remove on the Dictionary page does, and puts its pair
    /// on never learn.
    func removeLearned(spoken: String) {
        change { try $0.removeReplacement(spoken: spoken, neverLearn: true) }
    }

    /// Lets a never learn pair be learned again.
    func removeNeverLearn(_ pair: NeverLearnPair) {
        change { try $0.removeNeverLearn(heard: pair.heard, written: pair.written) }
    }

    /// Removes every learned replacement and every word a fix added, a clean slate: none goes on
    /// never learn, so the same fixes can teach them again, and what the person typed stays.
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

    /// Reads the vocabulary, the replacements' histories and the health counts.
    private func read(_ store: TakeStore) throws {
        vocabulary = try store.vocabulary()
        records = try store.replacementRecords()
        wordRecords = try store.wordRecords()
        health = try store.learnHealth()
        deriveRows()
    }

    /// Works out the rows as stored, the strip and the counts from what was read, then the
    /// listing, and stores only what came out different.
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

    /// Works out what the page lists from the rows as stored, the tab, the search, the filter
    /// and the sort, and stores only what came out different.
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

    /// Stores `value` where it differs from what is there, so an equal one redraws nothing.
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
