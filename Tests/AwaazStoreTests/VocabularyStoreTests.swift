import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct VocabularyStoreTests {
    @Test func wordsAddSortedAndIgnoreDuplicates() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.addWord("razah")
            try store.addWord("awaaz")
            try store.addWord("razah")
            #expect(try store.vocabulary().words == ["awaaz", "razah"])
            try store.removeWord("razah")
            try store.removeWord("never there")
            #expect(try store.vocabulary().words == ["awaaz"])
        }
    }

    @Test func replacementsUpsertBySpokenForm() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQL"))
            try store.setReplacement(Replacement(spoken: "a wax", written: "awaaz"))
            try store.setReplacement(Replacement(spoken: "sequel", written: "SQLite"))
            #expect(
                try store.vocabulary().replacements == [
                    Replacement(spoken: "a wax", written: "awaaz"),
                    Replacement(spoken: "sequel", written: "SQLite"),
                ])
            try store.removeReplacement(spoken: "a wax")
            try store.removeReplacement(spoken: "never there")
            #expect(
                try store.vocabulary().replacements == [
                    Replacement(spoken: "sequel", written: "SQLite")
                ])
        }
    }

    @Test func snippetsUpsertByTrigger() throws {
        try withTemporaryDirectory { directory in
            let store = try TakeStore(directory: directory, custody: InMemoryKeyCustody())
            try store.setSnippet(Snippet(trigger: "my email", text: "a@example.com"))
            try store.setSnippet(Snippet(trigger: "calendar link", text: "https://cal.example.com"))
            try store.setSnippet(Snippet(trigger: "my email", text: "b@example.com"))
            #expect(
                try store.vocabulary().snippets == [
                    Snippet(trigger: "calendar link", text: "https://cal.example.com"),
                    Snippet(trigger: "my email", text: "b@example.com"),
                ])
            try store.removeSnippet(trigger: "calendar link")
            #expect(
                try store.vocabulary().snippets == [
                    Snippet(trigger: "my email", text: "b@example.com")
                ])
        }
    }
}
