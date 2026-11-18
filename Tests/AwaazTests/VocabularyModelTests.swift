import AwaazCore
import AwaazStore
import Foundation
import Observation
import Testing
import os

@testable import Awaaz

@Suite struct VocabularyModelTests {
    private static let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Runs `body` with a model over a fresh store holding two typed rules, a learned one, a
    /// word, a snippet and nothing on Never learn.
    private func withModel(_ body: (VocabularyModel, TakeStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-vocabulary-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
        try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"), at: Self.day)
        try store.setReplacement(
            Replacement(spoken: "awaz", written: "awaaz"), at: Self.day.addingTimeInterval(120))
        try store.learnReplacement(
            Replacement(spoken: "post grass", written: "Postgres"),
            at: Self.day.addingTimeInterval(60))
        try store.addWord("GRDB", at: Self.day.addingTimeInterval(-60))
        try store.setSnippet(Snippet(trigger: "my email", text: "name@example.com"))
        try store.recordFirings(spoken: ["sequel", "sequel", "post grass"])
        let model = VocabularyModel()
        model.store = store
        try body(model, store)
    }

    /// Whether `change` writes a property `read` reads.
    private func redraws(_ read: () -> Void, when change: () -> Void) -> Bool {
        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking(read) {
            changed.withLock { $0 = true }
        }
        change()
        return changed.withLock { $0 }
    }

    @Test func theStoreIsListedAsItIsRead() throws {
        try withModel { model, _ in
            #expect(model.replacementRows.map(\.heard) == ["awaz", "GRDB", "post grass", "sequel"])
            #expect(model.shownReplacements == model.replacementRows)
            #expect(model.snippetRows.map(\.heard) == ["my email"])
            #expect(model.tabCounts == [.all: 4, .learned: 1, .snippets: 1, .neverLearn: 0])
            #expect(model.wordCount == 4)
            #expect(model.learnedCount == 1)
            #expect(model.learnSummary.countsLine == "1 learned from your fixes, 0 put back by you")
        }
    }

    @Test func theTabTheSearchTheFilterAndTheSortEachListAgain() throws {
        try withModel { model, _ in
            model.sort = .mostUsed
            #expect(
                model.shownReplacements.map(\.heard) == ["sequel", "post grass", "awaz", "GRDB"])
            model.sort = .newest
            #expect(
                model.shownReplacements.map(\.heard) == ["awaz", "post grass", "sequel", "GRDB"])
            model.filter = .unused
            #expect(model.shownReplacements.map(\.heard) == ["awaz"])
            model.filter = .all
            model.tab = .learned
            #expect(model.shownReplacements.map(\.heard) == ["post grass"])
            model.tab = .all
            model.query = "s"
            #expect(model.isSearching)
            #expect(model.shownReplacements.map(\.heard) == ["post grass", "sequel"])
            #expect(model.tabCounts[.snippets] == 0)
            // Every row as stored stays whole for the taken heard side check.
            #expect(model.replacementRows.count == 4)
            #expect(model.wordCount == 4)
        }
    }

    @Test func anEditIsListedAtOnce() throws {
        try withModel { model, _ in
            model.filter = .words
            model.addWord("Tailscale")
            #expect(model.shownReplacements.map(\.heard) == ["GRDB", "Tailscale"])
            #expect(model.filterCounts[.words] == 2)
            model.removeLearned(spoken: "post grass")
            #expect(model.learnedCount == 0)
            #expect(model.tabCounts[.neverLearn] == 1)
            #expect(model.shownNeverLearn.map(\.heard) == ["post grass"])
        }
    }

    @Test func aChangeThatListsTheSameLeavesTheListsAlone() throws {
        try withModel { model, _ in
            // A reload that read the same store, a tab that shows no Replacements and a search
            // every row matches write none of the lists.
            #expect(!redraws({ _ = model.shownReplacements }, when: { model.reload() }))
            #expect(!redraws({ _ = model.replacementRows }, when: { model.reload() }))
            #expect(!redraws({ _ = model.learnSummary }, when: { model.reload() }))
            #expect(!redraws({ _ = model.tabCounts }, when: { model.reload() }))
            #expect(!redraws({ _ = model.shownReplacements }, when: { model.tab = .snippets }))
            #expect(!redraws({ _ = model.shownSnippets }, when: { model.query = "a" }))
            #expect(redraws({ _ = model.shownReplacements }, when: { model.query = "aw" }))
            // A snippet has nothing to sort by, so a new sort leaves its list alone.
            #expect(!redraws({ _ = model.shownSnippets }, when: { model.sort = .newest }))
        }
    }

    @Test func withoutAStoreNothingIsListed() throws {
        try withModel { model, _ in
            model.store = nil
            #expect(model.replacementRows.isEmpty)
            #expect(model.shownReplacements.isEmpty)
            #expect(model.tabCounts == [.all: 0, .learned: 0, .snippets: 0, .neverLearn: 0])
            #expect(model.learnSummary == .howTo)
        }
    }
}
