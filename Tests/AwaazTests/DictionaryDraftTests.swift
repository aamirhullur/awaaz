import Testing

@testable import Awaaz

@Suite struct DictionaryDraftTests {
    private let rows = [
        DictionaryRow(heard: "a carrot", written: "Acare"),
        DictionaryRow(heard: "awaaz", written: "awaaz"),
    ]

    @Test func anEmptyDraftIsIncompleteAndPreviewsNothing() {
        let draft = DictionaryDraft(kind: .replacement)
        #expect(draft.edits(among: rows) == .failure(.incomplete))
        #expect(draft.preview == nil)
        #expect(DictionaryDraft.Problem.incomplete.message == nil)
    }

    @Test func writtenAloneIsAWordInAnySpelling() {
        var draft = DictionaryDraft(kind: .replacement)
        draft.written = "  Parakeet "
        #expect(draft.edits(among: rows) == .success([.addWord("Parakeet")]))
        #expect(draft.preview?.heard == nil)
        #expect(draft.preview?.written == "Parakeet")
    }

    @Test func heardAloneIsTheSameWord() {
        var draft = DictionaryDraft(kind: .replacement)
        draft.heard = "GRDB"
        #expect(draft.edits(among: rows) == .success([.addWord("GRDB")]))
    }

    @Test func bothSidesMakeAReplacementWithAStruckHeardPreview() {
        var draft = DictionaryDraft(kind: .replacement)
        draft.heard = "flicker"
        draft.written = "Flickr"
        #expect(
            draft.edits(among: rows)
                == .success([.setReplacement(spoken: "flicker", written: "Flickr")]))
        #expect(draft.preview?.heard == "flicker")
        #expect(draft.preview?.written == "Flickr")
    }

    @Test func aHeardSideAnotherRowHasIsRefusedWithItsLine() {
        var draft = DictionaryDraft(kind: .replacement)
        draft.heard = "a carrot"
        draft.written = "Acarey"
        #expect(draft.edits(among: rows) == .failure(.taken("a carrot")))
        #expect(
            DictionaryDraft.Problem.taken("a carrot").message
                == "\"a carrot\" is already in the dictionary.")
    }

    @Test func editingAWordStartsWithAnySpellingAndUnchangedCannotSave() {
        let word = DictionaryRow(heard: "awaaz", written: "awaaz")
        let draft = DictionaryDraft(kind: .replacement, editing: word)
        #expect(draft.heard.isEmpty)
        #expect(draft.written == "awaaz")
        #expect(draft.edits(among: rows) == .failure(.unchanged))
    }

    @Test func editingAReplacementInPlaceKeepsItsHeardSide() {
        let row = DictionaryRow(heard: "a carrot", written: "Acare")
        var draft = DictionaryDraft(kind: .replacement, editing: row)
        draft.written = "Acare H"
        #expect(
            draft.edits(among: rows)
                == .success([.setReplacement(spoken: "a carrot", written: "Acare H")]))
    }

    @Test func aSnippetNeedsBothSides() {
        var draft = DictionaryDraft(kind: .snippet)
        draft.heard = "my email"
        #expect(draft.edits(among: []) == .failure(.incomplete))
        draft.written = "name@example.com"
        #expect(
            draft.edits(among: [])
                == .success([.setSnippet(trigger: "my email", text: "name@example.com")]))
        #expect(draft.preview?.heard == "my email")
    }

    @Test func renamingASnippetRemovesTheOldTrigger() {
        let snippet = DictionaryRow(heard: "my email", written: "name@example.com")
        var draft = DictionaryDraft(kind: .snippet, editing: snippet)
        draft.heard = "email"
        #expect(
            draft.edits(among: [snippet])
                == .success([
                    .removeSnippet(trigger: "my email"),
                    .setSnippet(trigger: "email", text: "name@example.com"),
                ]))
    }
}
