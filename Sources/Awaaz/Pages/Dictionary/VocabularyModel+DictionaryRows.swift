extension VocabularyModel {
    /// Saves a Dictionary table edit through the store, one change after another.
    func apply(_ edits: [DictionaryRows.Edit]) {
        for edit in edits {
            switch edit {
            case .addWord(let word): addWord(word)
            case .removeWord(let word): removeWord(word)
            case .removeLearnedWord(let word): removeLearnedWord(word)
            case .setReplacement(let spoken, let written):
                setReplacement(spoken: spoken, written: written)
            case .removeReplacement(let spoken): removeReplacement(spoken: spoken)
            case .removeLearned(let spoken): removeLearned(spoken: spoken)
            case .setSnippet(let trigger, let text): setSnippet(trigger: trigger, text: text)
            case .removeSnippet(let trigger): removeSnippet(trigger: trigger)
            }
        }
    }
}
