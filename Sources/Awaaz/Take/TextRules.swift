import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation
import os

// ADR 0008 D141
nonisolated struct TextRules: Sendable {
    let vocabulary: Vocabulary
    let replacements: [Replacement]

    init(vocabulary: Vocabulary, reach: Set<String>) {
        self.vocabulary = vocabulary
        let learned = vocabulary.learnedReplacements.filter { reach.contains($0.spoken) }
        replacements = vocabulary.typedReplacements + learned
    }

    // ADR 0009 D38
    static func reach(_ records: [ReplacementRecord]) -> Set<String> {
        Set(records.filter { $0.origin == .learned && $0.feedsMatcher }.map(\.replacement.spoken))
    }

    // ADR 0008 D132
    func dictionary(
        for locale: Locale, screen: ScreenWords = ScreenWords(), expandsSnippets: Bool
    ) -> DictionaryMatcher? {
        guard DictionaryMatcher.applies(to: locale) else { return nil }
        let holding =
            vocabulary.replacements.map(\.spoken)
            + (expandsSnippets ? vocabulary.snippets.map(\.trigger) : [])
        return DictionaryMatcher(
            words: vocabulary.words, replacements: replacements, holding: holding, screen: screen)
    }

    // ADR 0008 D123
    func shaper(expandsSnippets: Bool) -> Shaper {
        Shaper(
            replacements: vocabulary.replacements,
            snippets: expandsSnippets ? vocabulary.snippets : [])
    }

    // ADR 0008 D12
    func take(
        _ transcript: String, mode: TakeMode, locale: Locale, dictionary: DictionaryMatcher?
    ) -> ShapedText {
        shaper(expandsSnippets: true).shapedWithProvenance(
            transcript, mode: mode, locale: locale, dictionary: dictionary)
    }

    // ADR 0019 D12
    func take(cleaned: ShapedText, mode: TakeMode, dictionary: DictionaryMatcher?) -> ShapedText {
        shaper(expandsSnippets: true).shapedWithProvenance(
            cleaned: cleaned, mode: mode, dictionary: dictionary)
    }

    // ADR 0008 D123
    func remote(_ transcript: String, locale: Locale) -> String {
        shaper(expandsSnippets: false).shapedWithProvenance(
            transcript, mode: .dictate, locale: locale,
            dictionary: dictionary(for: locale, expandsSnippets: false)
        ).text
    }

    // ADR 0017 D25
    func lineDictionary(
        locale: Locale, screen: ScreenWords, reusing built: LineDictionary?
    ) -> LineDictionary {
        // ADR 0008 D132
        let holding = vocabulary.replacements.map(\.spoken)
        if let built, built.locale == locale, built.screen == screen,
            built.vocabulary == vocabulary, built.replacements == replacements
        {
            return built
        }
        let applies = DictionaryMatcher.applies(to: locale)
        return LineDictionary(
            locale: locale, screen: screen, vocabulary: vocabulary, replacements: replacements,
            given: Set(screen.known.map { $0.lowercased() }),
            plain: applies
                ? DictionaryMatcher(
                    words: vocabulary.words, replacements: replacements, holding: holding) : nil,
            withScreen: applies && !screen.isEmpty
                ? DictionaryMatcher(
                    words: vocabulary.words, replacements: replacements, holding: holding,
                    screen: screen)
                : nil)
    }

    // ADR 0017 D8
    func line(_ heard: String, dictionary: LineDictionary, meeting: UUID) -> String {
        var corrected = dictionary.plain?.correct(heard) ?? heard
        if let withScreen = dictionary.withScreen {
            // ADR 0017 D25
            let screened = withScreen.correct(heard) { heard, screen in
                !dictionary.given.contains(screen.lowercased())
                    && EverydayWords.contains(heard.lowercased())
            }
            let changed = Self.changedWords(corrected, screened)
            if changed > 0 {
                Logger.app.notice(
                    "meeting \(meeting, privacy: .public) screen words changed \(changed, privacy: .public) words"
                )
            }
            corrected = screened
        }
        return shaper(expandsSnippets: false).shapedLine(corrected, dictionary: nil).text
    }

    static func changedWords(_ before: String, _ after: String) -> Int {
        let words = { (text: String) in text.split(whereSeparator: \.isWhitespace) }
        let (old, new) = (words(before), words(after))
        return old.count == new.count
            ? zip(old, new).filter { $0 != $1 }.count : max(old.count, new.count)
    }
}
