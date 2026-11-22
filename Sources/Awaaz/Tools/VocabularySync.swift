import AwaazCore
import AwaazStore
import Foundation

// ADR 0007 D34
enum VocabularySync {
    static func export(to file: URL) async -> Int32 {
        do {
            let opened = try await StoreOpener.open(sweepsScratch: false)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(try opened.store.vocabulary()).write(to: file, options: .atomic)
            return 0
        } catch {
            FileHandle.standardError.write(Data("vocabulary export failed: \(error)\n".utf8))
            return 1
        }
    }

    static func importing(from file: URL) async -> Int32 {
        do {
            let vocabulary = try JSONDecoder().decode(Vocabulary.self, from: Data(contentsOf: file))
            let store = try await StoreOpener.open(sweepsScratch: false).store
            let merge = try store.merge(vocabulary)
            print(
                "imported \(merge.words) words, \(merge.replacements) replacements, "
                    + "\(merge.snippets) snippets, \(merge.neverLearn) never learn pairs, "
                    + "removed \(merge.removed) rules")
            return 0
        } catch {
            FileHandle.standardError.write(Data("vocabulary import failed: \(error)\n".utf8))
            return 1
        }
    }

    static func removingWords(listedIn file: URL) async -> Int32 {
        do {
            let words = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            let store = try await StoreOpener.open(sweepsScratch: false).store
            let known = Set(try store.vocabulary().words)
            for word in words where known.contains(word) {
                try store.removeWord(word)
            }
            print("removed \(words.filter(known.contains).count) of \(words.count) words")
            return 0
        } catch {
            FileHandle.standardError.write(Data("removing words failed: \(error)\n".utf8))
            return 1
        }
    }
}
