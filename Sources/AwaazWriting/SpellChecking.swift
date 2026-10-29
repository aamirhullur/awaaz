import AppKit

/// Checks the spelling of one English word, for telling a typo from a mishearing.
public protocol SpellChecking: Sendable {
    /// The spellings suggested for `word` when it is misspelled in English, best first, or nil
    /// when it is spelled right.
    func guesses(forMisspelled word: String) -> [String]?
    /// Whether `word` is an English word the checker knows.
    func knows(_ word: String) -> Bool
}

extension SpellChecking {
    public func knows(_ word: String) -> Bool {
        guesses(forMisspelled: word) == nil
    }
}

/// The system spell checker, in English whatever the person's checking language is. It uses the
/// shared NSSpellChecker, which answers from any thread.
public struct SystemSpellChecker: SpellChecking {
    /// Creates the checker.
    public init() {}

    public func guesses(forMisspelled word: String) -> [String]? {
        let checker = NSSpellChecker.shared
        let misspelled = checker.checkSpelling(
            of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0,
            wordCount: nil)
        guard misspelled.location != NSNotFound else { return nil }
        return checker.guesses(
            forWordRange: NSRange(location: 0, length: word.utf16.count), in: word,
            language: "en", inSpellDocumentWithTag: 0) ?? []
    }
}
