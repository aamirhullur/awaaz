import AwaazCore
import AwaazStore
import Foundation

// ADR 0007 D34
enum VocabularySync {
    static func export(to file: URL, from store: HeadlessStore) async throws {
        let opened = try await store.open()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(try opened.store.vocabulary()).write(to: file, options: .atomic)
    }

    static func importing(from file: URL, into store: HeadlessStore) async throws {
        let vocabulary = try JSONDecoder().decode(Vocabulary.self, from: Data(contentsOf: file))
        let merge = try await store.open().store.merge(vocabulary)
        print(
            "imported \(merge.words) words, \(merge.replacements) replacements, "
                + "\(merge.snippets) snippets, \(merge.neverLearn) never learn pairs, "
                + "removed \(merge.removed) rules")
    }

    static func removingWords(listedIn file: URL, from store: HeadlessStore) async throws {
        let words = try String(contentsOf: file, encoding: .utf8)
            .split(separator: "\n").map(String.init)
        let takes = try await store.open().store
        let known = Set(try takes.vocabulary().words)
        for word in words where known.contains(word) {
            try takes.removeWord(word)
        }
        print("removed \(words.filter(known.contains).count) of \(words.count) words")
    }
}
