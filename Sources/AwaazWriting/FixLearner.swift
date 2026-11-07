import AwaazCore
import Foundation

/// One edit the person made to the text a take pasted, as the field watcher saw it.
public struct ObservedFix: Sendable {
    /// The pasted region's text before the edit.
    public var before: String
    /// The region's text once the person was done.
    public var after: String
    /// What the take pasted and where each part of it came from.
    public var shaped: ShapedText
    public var takeID: UUID
    /// The language the take was heard in.
    public var locale: Locale
    /// Whether the take's text came from the live recognizer's fallback engine.
    public var fromFallback: Bool
    /// Whether a writing mode or a rewrite wrote the take's text.
    public var fromWritingMode: Bool
    /// When the edit was judged done.
    public var at: Date

    /// Creates an observed fix.
    public init(
        before: String, after: String, shaped: ShapedText, takeID: UUID, locale: Locale,
        fromFallback: Bool = false, fromWritingMode: Bool = false, at: Date = .now
    ) {
        self.before = before
        self.after = after
        self.shaped = shaped
        self.takeID = takeID
        self.locale = locale
        self.fromFallback = fromFallback
        self.fromWritingMode = fromWritingMode
        self.at = at
    }
}

/// What learning weighs a fix against: the dictionary as it is, and the evidence so far.
public struct FixKnowledge: Sendable {
    /// The replacements the person typed, which learning never overwrites.
    public var typed: [Replacement]
    /// The replacements learned from fixes.
    public var learned: [Replacement]
    /// The dictionary words.
    public var words: [String]
    public var snippets: [Snippet]
    public var neverLearn: [NeverLearnPair]
    /// The fixes kept for later, of any heard words.
    public var pending: [PendingFix]
    /// The stored takes' transcripts as heard, which a candidate rule is replayed over.
    public var transcripts: [HeardTranscript]

    /// Creates what learning knows; everything defaults to empty.
    public init(
        typed: [Replacement] = [], learned: [Replacement] = [], words: [String] = [],
        snippets: [Snippet] = [], neverLearn: [NeverLearnPair] = [], pending: [PendingFix] = [],
        transcripts: [HeardTranscript] = []
    ) {
        self.typed = typed
        self.learned = learned
        self.words = words
        self.snippets = snippets
        self.neverLearn = neverLearn
        self.pending = pending
        self.transcripts = transcripts
    }
}

/// Decides whether the person's edit to pasted text corrected a mishearing, and so teaches a
/// replacement from the heard words to what they typed. When in doubt it learns nothing: a wrong rule rewrites the person's
/// text in every app from then on, while a missed one only costs another fix.
///
/// It is pure: the field watcher supplies the text before and after, the take its provenance,
/// and the store the dictionary and the evidence; the spell checker is the one outside party.
public struct FixLearner: Sendable {
    /// The most words either side of one change may have: a mishearing spans a word or a short
    /// phrase ("a carrot" for "Acare"), never a clause.
    public static let mostWords = 3
    /// The most separate changes one edit may make: past that the person was rewriting.
    public static let mostChanges = 3
    /// The most of the region's words that may change, as a share of its words before the edit.
    /// A single-word paste changes all of itself, so it never teaches: too little context to
    /// tell a fix from a rewrite.
    public static let mostChanged = 0.4
    /// How far apart two spellings may be and still sound alike when their phonetic keys
    /// differ: letter edits per letter of the longer one. One in three lets name variants
    /// through, Atlas and Athlas, and little else.
    public static let closeSpelling = 0.34
    /// How long a fix counts as evidence, and how far back untouched exposures are counted.
    public static let evidenceWindow: TimeInterval = 30 * 24 * 60 * 60
    /// The share of exposures, fixed and untouched, that must have been fixed before fixes in
    /// two or more takes teach a rule: two fixes and one take left as heard is not enough.
    public static let fixShare = 0.8
    /// The most past takes outside the evidence a new rule may change. Heard words already in
    /// more takes than this are more likely words the person says than a mishearing.
    public static let blastRadiusLimit = 10
    /// The takes a fix of common heard words must be made in before it teaches. Such a fix is
    /// learned with an unchanged heard word beside it, "squash march" for "squash merge", never
    /// as the common words alone, which the person says and means far more often than not.
    public static let repeatedFixes = 3
    /// The most past takes outside the evidence a rule from common heard words may change.
    public static let repeatedBlastRadiusLimit = 2

    private let spellChecker: any SpellChecking

    /// Creates a learner that checks typos with `spellChecker`.
    public init(spellChecker: any SpellChecking = SystemSpellChecker()) {
        self.spellChecker = spellChecker
    }

    /// What to make of each change in `fix`: one candidate per change, or one rejection for the
    /// whole edit when it is not a fix at all.
    public func decide(_ fix: ObservedFix, knowing knowledge: FixKnowledge) -> [FixCandidate] {
        let before = Self.normalized(fix.before)
        let after = Self.normalized(fix.after)
        func rejected(_ rejection: FixRejection) -> [FixCandidate] {
            [FixCandidate(pasted: fix.before, typed: fix.after, decision: .reject(rejection))]
        }
        guard DictionaryMatcher.applies(to: fix.locale) else { return rejected(.notEnglish) }
        guard !fix.fromFallback else { return rejected(.fallbackEngine) }
        guard !fix.fromWritingMode else { return rejected(.writingMode) }
        let beforeWords = FixAlignment.words(in: before)
        let afterWords = FixAlignment.words(in: after)
        let shapedWords = FixAlignment.words(in: Self.normalized(fix.shaped.text))
        guard beforeWords.map(\.text) == shapedWords.map(\.text) else {
            return rejected(.provenanceMismatch)
        }
        guard let hunks = FixAlignment.hunks(beforeWords.map(\.text), afterWords.map(\.text))
        else { return rejected(.tooMuchChanged(percent: 100)) }
        guard !hunks.isEmpty else { return rejected(.unchanged) }
        guard hunks.count <= Self.mostChanges else { return rejected(.tooManyChanges(hunks.count)) }
        let changed = hunks.reduce(0) { $0 + max($1.before.count, $1.after.count) }
        let share = Double(changed) / Double(max(beforeWords.count, 1))
        guard share <= Self.mostChanged else {
            return rejected(.tooMuchChanged(percent: min(100, Int((share * 100).rounded()))))
        }
        return hunks.map { hunk in
            let pasted = Self.text(of: beforeWords[hunk.before], in: before)
            let typed = Self.text(of: afterWords[hunk.after], in: after)
            let change = Change(
                before: beforeWords[hunk.before].map(\.text),
                after: afterWords[hunk.after].map(\.text), typed: typed,
                shaped: Self.range(of: shapedWords[hunk.before]),
                neighbours: Self.neighbours(
                    of: hunk, among: hunks, before: shapedWords, after: afterWords,
                    shaped: fix.shaped.text, final: after))
            let heard = change.shaped.flatMap(fix.shaped.heardRange(of:)).map {
                Self.stripped(fix.shaped.heardText(in: $0))
            }
            return FixCandidate(
                pasted: pasted, typed: typed,
                decision: decide(change, in: fix, knowing: knowledge), range: change.shaped,
                heard: heard)
        }
    }

    // MARK: One change

    /// One run of changed words.
    private struct Change {
        /// The words before and after.
        let before: [String]
        let after: [String]
        /// What the person typed, from its first word to its last.
        let typed: String
        /// Where the words before sit in the shaped text; nil when there are none.
        let shaped: Range<Int>?
        /// The change with an unchanged word beside it, the one before first.
        let neighbours: [Neighbour]
    }

    /// The change and an unchanged word beside it, with only a space between them.
    private struct Neighbour {
        /// Where the word and the words before sit in the shaped text.
        let shaped: Range<Int>
        /// The word and what the person typed, as they stand in the field.
        let written: String
    }

    /// The unchanged words right beside `hunk` that are not part of another change, each with
    /// the change, the one before first.
    private static func neighbours(
        of hunk: FixAlignment.Hunk, among hunks: [FixAlignment.Hunk],
        before: [FixAlignment.Word], after: [FixAlignment.Word], shaped: String, final: String
    ) -> [Neighbour] {
        guard !hunk.before.isEmpty, !hunk.after.isEmpty else { return [] }
        let sides = [
            (hunk.before.lowerBound - 1, hunk.after.lowerBound - 1),
            (hunk.before.upperBound, hunk.after.upperBound),
        ]
        return sides.compactMap { word, typed -> Neighbour? in
            guard before.indices.contains(word), after.indices.contains(typed),
                !hunks.contains(where: { $0.before.contains(word) })
            else { return nil }
            let shapedWords = before[
                min(
                    word, hunk.before.lowerBound)...max(
                        word, hunk.before.upperBound - 1)]
            let typedWords = after[
                min(
                    typed, hunk.after.lowerBound)...max(
                        typed, hunk.after.upperBound - 1)]
            guard let shapedRange = range(of: shapedWords), let typedRange = range(of: typedWords)
            else { return nil }
            // A word across punctuation belongs to another phrase.
            let between =
                word < hunk.before.lowerBound
                ? before[word].range.upperBound..<before[hunk.before.lowerBound].range.lowerBound
                : before[hunk.before.upperBound - 1].range
                    .upperBound..<before[word].range
                    .lowerBound
            guard ShapedText(heard: shaped).text(in: between).allSatisfy(\.isWhitespace)
            else { return nil }
            return Neighbour(
                shaped: shapedRange, written: ShapedText(heard: final).text(in: typedRange))
        }
    }

    private func decide(
        _ change: Change, in fix: ObservedFix, knowing knowledge: FixKnowledge
    ) -> FixDecision {
        guard !change.before.isEmpty, !change.after.isEmpty, let shapedRange = change.shaped
        else { return .reject(.notASubstitution) }
        guard change.before.count <= Self.mostWords, change.after.count <= Self.mostWords else {
            return .reject(.tooManyWords)
        }
        guard !FixAlignment.sameWords(change.before, change.after) else {
            return .reject(.formattingOnly)
        }
        let caseOnly = FixAlignment.caseOnly(change.before, change.after)

        // Provenance: only words pasted as heard teach, with the heard words as the heard side.
        let spans = fix.shaped.spans(overlapping: shapedRange)
        if spans.contains(where: { if case .snippet = $0.origin { true } else { false } }) {
            return .reject(.snippet)
        }
        for span in spans {
            let misfire: FixMisfire? =
                switch span.origin {
                case .replacement(let replacement): .replacement(replacement)
                case .matcher(let term): .matcher(term: term)
                case .heard, .command, .snippet: nil
                }
            if let misfire {
                return caseOnly ? .reject(.ruleCaseOnly) : .misfire(misfire, typed: change.typed)
            }
        }
        guard let heardRange = fix.shaped.heardRange(of: shapedRange) else {
            return .reject(.notHeardTogether)
        }
        let heard = Self.stripped(fix.shaped.heardText(in: heardRange))
        let written = Self.stripped(change.typed)
        let heardWords = FixAlignment.words(in: heard).map(\.text)
        let writtenWords = FixAlignment.words(in: written).map(\.text)

        guard (heard + written).allSatisfy(Self.isLatinOrNotLetter) else {
            return .reject(.otherScript)
        }
        if (heard + written).contains(where: \.isNumber) {
            // Digits have no sound to compare, but a word added on never learn, or a typo, is
            // as stray as a common one.
            guard Self.worthAWord(writtenWords) else { return .reject(.digits) }
            if Self.isNeverLearned(heard: heard, written: written, knowing: knowledge) {
                return .reject(.neverLearn)
            }
            if isTypo(writtenWords, heard: heardWords, knowing: knowledge) {
                return .reject(.typo)
            }
            return .reject(.addWrittenAsWord(written, because: .digits))
        }
        let heardIsCommon = heardWords.allSatisfy { CommonWords.contains($0.lowercased()) }
        var oneFixEnough = !heardIsCommon
        if caseOnly {
            // A case-only change is a rule only for a written form that is not ordinary
            // English, or that has capitals inside a word: "Claude MD", not "Mark".
            guard Self.worthAWord(writtenWords) else { return .reject(.caseOnlyCommon) }
        } else {
            // Adding the written word is the answer once. When it already is a dictionary word,
            // the matcher has had its chance and never rewrites common words ("Evan" for
            // "ayvon"), so the fix counts toward a rule as other common heard words do. The
            // word must sound like what was heard, at most one sound apart ("Abyss" for awaaz),
            // and not be a typo: a dictionary word is kept wherever the engine writes it, so a
            // stray one ("abaz", 2026-11-04) kept every "Abaz" heard for awaaz.
            if heardIsCommon, Self.worthAWord(writtenWords),
                !Self.isDictionaryWord(written, knowing: knowledge),
                Self.soundAlike(heard, written) == true || Self.oneSoundApart(heard, written),
                !isTypo(writtenWords, heard: heardWords, knowing: knowledge),
                !Self.isNeverLearned(heard: heard, written: written, knowing: knowledge)
            {
                return .reject(.addWrittenAsWord(written, because: .commonHeard))
            }
            // Words run together or split differently each time, and common heard words, teach
            // only when the same fix is made again and again.
            let resplits = Self.resplitsEverydayWords(
                writtenWords, heard: heardWords, pasted: change.before)
            let repeated = heardIsCommon || resplits
            switch Self.soundAlike(heard, written) {
            case nil: return .reject(.noSound)
            // Fixes made again and again may be one sound apart: "march" for "merge".
            case false where !(repeated && Self.oneSoundApart(heard, written)):
                return .reject(.soundsDifferent)
            default: break
            }
            if isTypo(writtenWords, heard: heardWords, knowing: knowledge) {
                return .reject(.typo)
            }
            // A heard word that is real English, if not a common one, may have been meant:
            // "codec" is the word for an audio format as often as a mishearing of "Codex". Only
            // a heard word the spell checker does not know ("Avas", "Zersell") learns at once.
            if heardWords.allSatisfy(spellChecker.knows) { oneFixEnough = false }
            if repeated {
                // They teach only with a heard word beside them, and only once fixed again and
                // again: "read" for "reed" would rewrite every "read", and "more jet" for
                // "merge it" is a mishearing only after "squash".
                guard let phrase = Self.phrase(of: change, in: fix.shaped) else {
                    return .reject(resplits ? .everydayWritten : .commonHeard)
                }
                return weigh(
                    heard: Replacement.key(phrase.heard), written: phrase.written,
                    oneFixEnough: false,
                    repeated: Replacement(spoken: Replacement.key(heard), written: written),
                    in: fix, knowing: knowledge)
            }
        }
        return weigh(
            heard: Replacement.key(heard), written: written,
            oneFixEnough: oneFixEnough, repeated: nil, in: fix, knowing: knowledge)
    }

    /// The change with the first unchanged neighbour heard together with it, as heard and as
    /// written: "squash march" and "squash merge". A capital the rule brings back, as at a
    /// sentence start, is lowered on the written side, so the rule follows the words' case.
    private static func phrase(
        of change: Change, in shaped: ShapedText
    ) -> (heard: String, written: String)? {
        for neighbour in change.neighbours {
            guard let range = shaped.heardRange(of: neighbour.shaped) else { continue }
            let heard = stripped(shaped.heardText(in: range))
            var written = stripped(neighbour.written)
            if heard.first?.isUppercase == true, let first = written.first, first.isUppercase {
                written = first.lowercased() + written.dropFirst()
            }
            return (heard, written)
        }
        return nil
    }

    /// The conflicts, the blast radius and the evidence, for a candidate that passed every gate
    /// about its words. `oneFixEnough` says one fix is enough when nothing conflicts. `repeated`
    /// is the change alone when the candidate is common heard words with a word beside them,
    /// which need more fixes, a smaller radius, and their share against every take with the
    /// common words in it, in any phrase: "read" left as heard most of the time is never learned.
    private func weigh(
        heard: String, written: String, oneFixEnough: Bool, repeated: Replacement?,
        in fix: ObservedFix,
        knowing knowledge: FixKnowledge
    ) -> FixDecision {
        // A phrase is checked as the change alone too: the pair on never learn is the change.
        if Self.isNeverLearned(heard: heard, written: written, knowing: knowledge)
            || repeated.map({
                Self.isNeverLearned(heard: $0.spoken, written: $0.written, knowing: knowledge)
            }) == true
        {
            return .reject(.neverLearn)
        }
        if let typed = knowledge.typed.first(where: { Replacement.key($0.spoken) == heard }) {
            return .reject(.typedRule(typed))
        }
        let learned = knowledge.learned.filter { Replacement.key($0.spoken) == heard }
        if learned.contains(where: { $0.written == written }) { return .reject(.alreadyLearned) }
        let writtenKey = Replacement.key(written)
        if (knowledge.typed + knowledge.learned).contains(where: {
            Replacement.key($0.spoken) == writtenKey
        }) {
            return .reject(.writtenIsHeardSide)
        }
        if knowledge.snippets.contains(where: { Replacement.key($0.trigger) == heard }) {
            return .reject(.snippetTrigger)
        }

        let since = fix.at.addingTimeInterval(-Self.evidenceWindow)
        let earlier = knowledge.pending.filter {
            $0.heard == heard && $0.at >= since && $0.takeID != fix.takeID
        }
        let conflicting =
            earlier.contains { $0.written != written } || !learned.isEmpty
        let fixTakes = Set(earlier.filter { $0.written == written }.map(\.takeID) + [fix.takeID])
        let rule = Shaper(
            replacements: [Replacement(spoken: heard, written: written)], snippets: [])
        let changes = knowledge.transcripts.filter {
            !fixTakes.contains($0.takeID) && rule.expand($0.text) != $0.text
        }
        guard
            changes.count
                <= (repeated == nil ? Self.blastRadiusLimit : Self.repeatedBlastRadiusLimit)
        else {
            return .reject(.blastRadius(changes.count))
        }
        if oneFixEnough, !conflicting {
            return .learn(heard: heard, written: written, kind: .oneFix)
        }
        guard fixTakes.count >= (repeated == nil ? 2 : Self.repeatedFixes) else {
            return .pending(
                heard: heard, written: written,
                reason: conflicting
                    ? .conflictingSpelling
                    : repeated == nil ? .needsSecondFix : .needsRepeatedFix)
        }
        var exposed = changes
        if let repeated {
            let alone = Shaper(replacements: [repeated], snippets: [])
            exposed = knowledge.transcripts.filter {
                !fixTakes.contains($0.takeID) && alone.expand($0.text) != $0.text
            }
        }
        let untouched = exposed.filter { $0.startedAt >= since }.count
        let fixes = Double(fixTakes.count)
        guard fixes / (fixes + Double(untouched)) >= Self.fixShare else {
            return .pending(heard: heard, written: written, reason: .fixRatio)
        }
        return .learn(
            heard: heard, written: written, kind: repeated == nil ? .secondFix : .repeatedFix)
    }

    // MARK: Gates

    /// Whether the written side looks like a typo the person made while fixing. The spell
    /// checker flags a word, then suggests the heard word, or a common word one letter away, for
    /// a word without a capital (a lowercase name such as "awaaz" draws far suggestions, "awaits",
    /// which are no sign of a typo); a capitalised word it does not know is most often a name, which is what a fix
    /// teaches, so it is a typo only when a suggestion is a dictionary word or the same word with
    /// two neighbouring letters swapped, as "Aetem" is for "Aetme".
    private func isTypo(
        _ written: [String], heard: [String], knowing knowledge: FixKnowledge
    ) -> Bool {
        let heard = Set(heard.map { $0.lowercased() })
        let known = Set(
            (knowledge.words + (knowledge.typed + knowledge.learned).map(\.written)).map {
                $0.lowercased()
            })
        for word in written where word.contains(where: \.isLetter) {
            guard let guesses = spellChecker.guesses(forMisspelled: word) else { continue }
            let lowered = word.lowercased()
            let capitalised = word.first?.isUppercase == true
            for guess in guesses.map({ $0.lowercased() }) where guess != lowered {
                if known.contains(guess) || Self.isTransposition(lowered, guess) { return true }
                if !capitalised,
                    heard.contains(guess)
                        || (CommonWords.contains(guess)
                            && DictionaryMatcher.editDistance(lowered, guess) == 1)
                {
                    return true
                }
            }
        }
        return false
    }

    /// Whether `a` and `b` sound alike: the same non-empty phonetic key, or spellings close
    /// enough, as name variants are. Nil when either has no sound to compare.
    static func soundAlike(_ a: String, _ b: String) -> Bool? {
        let lettersA = a.lowercased().filter(\.isLetter)
        let lettersB = b.lowercased().filter(\.isLetter)
        let keyA = PhoneticKey.of(lettersA)
        let keyB = PhoneticKey.of(lettersB)
        guard !keyA.isEmpty, !keyB.isEmpty else { return nil }
        if keyA == keyB || PhoneticKey.accentFolded(keyA) == PhoneticKey.accentFolded(keyB) {
            return true
        }
        let edits = DictionaryMatcher.editDistance(lettersA, lettersB)
        return Double(edits) / Double(max(lettersA.count, lettersB.count)) <= closeSpelling
    }

    /// Whether the phonetic keys of `a` and `b` differ by one sound, and the longer has three or
    /// more: MRX for "march" and MRJ for "merge", MRJT for "more jet".
    static func oneSoundApart(_ a: String, _ b: String) -> Bool {
        let keyA = PhoneticKey.accentFolded(PhoneticKey.of(a.lowercased().filter(\.isLetter)))
        let keyB = PhoneticKey.accentFolded(PhoneticKey.of(b.lowercased().filter(\.isLetter)))
        return max(keyA.count, keyB.count) >= 3 && DictionaryMatcher.editDistance(keyA, keyB) <= 1
    }

    /// Whether the written words are worth a dictionary word: one of them is not common English,
    /// or has a capital inside it.
    static func worthAWord(_ words: [String]) -> Bool {
        words.contains { word in
            word.contains(where: \.isLetter)
                && (!CommonWords.contains(word.lowercased())
                    || word.dropFirst().contains(where: \.isUppercase))
        }
    }

    /// Whether the person put the pair from `heard` to `written` on never learn.
    static func isNeverLearned(
        heard: String, written: String, knowing knowledge: FixKnowledge
    ) -> Bool {
        knowledge.neverLearn.contains { $0.matches(heard: heard, written: written) }
    }

    /// Whether `written` already is a dictionary word, apart from case.
    static func isDictionaryWord(_ written: String, knowing knowledge: FixKnowledge) -> Bool {
        let key = written.lowercased()
        return knowledge.words.contains { $0.lowercased() == key }
    }

    /// Whether a written side of two or more words holds an everyday word that was not heard:
    /// the engine ran words together or split them, as "unproductionalizing" for "and
    /// productionalizing", and what it writes for that run of sounds differs every time, so no
    /// rule fixes it. A capital of the word's own makes it part of a name, "Claude Code"; one it
    /// only took over from the pasted word, at a sentence start, does not.
    static func resplitsEverydayWords(
        _ written: [String], heard: [String], pasted: [String]
    ) -> Bool {
        guard written.count > 1 else { return false }
        let heard = Set(heard.map { $0.lowercased() })
        let pastedCapital = pasted.first?.first?.isUppercase == true
        return written.enumerated().contains { index, word in
            let lowered = word.lowercased()
            guard CommonWords.contains(lowered), !heard.contains(lowered) else { return false }
            guard word.first?.isUppercase == true else { return true }
            return index == 0 && pastedCapital && word.dropFirst() == lowered.dropFirst()
        }
    }

    /// Whether `b` is `a` with two neighbouring letters swapped.
    private static func isTransposition(_ a: String, _ b: String) -> Bool {
        let a = Array(a)
        let b = Array(b)
        guard a.count == b.count, a != b else { return false }
        let differ = a.indices.filter { a[$0] != b[$0] }
        return differ.count == 2 && differ[1] == differ[0] + 1 && a[differ[0]] == b[differ[1]]
            && a[differ[1]] == b[differ[0]]
    }

    private static func isLatinOrNotLetter(_ character: Character) -> Bool {
        guard character.isLetter else { return true }
        return character.unicodeScalars.allSatisfy { scalar in
            scalar.value < 0x250 || (0x1E00...0x1EFF).contains(scalar.value)
                || !scalar.properties.isAlphabetic
        }
    }

    // MARK: Text

    /// `text` with the characters a browser field swaps in put back, each for one of the same
    /// length so offsets still hold: curly apostrophes, non-breaking spaces, and the object
    /// marks that stand in for mentions and emoji.
    static func normalized(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\u{2018}", "\u{2019}", "\u{02BC}", "\u{2032}": scalars.append("'")
            case "\u{00A0}", "\u{2007}", "\u{202F}", "\u{FFFC}": scalars.append(" ")
            default: scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// `text` without a possessive "'s" on its last word, so "Etme's" teaches "Etme". A plural
    /// "s" stays: only an apostrophe tells it from a word that ends in "s", as "Postgres" does,
    /// and a plural only changes how the rule is keyed, not whether it is right.
    private static func stripped(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasSuffix("'s"), trimmed.count > 3 else { return trimmed }
        return String(trimmed.dropLast(2))
    }

    /// The text from the first of `words` to the last, as it stands in `text`.
    private static func text(of words: ArraySlice<FixAlignment.Word>, in text: String) -> String {
        guard let range = range(of: words) else { return "" }
        return ShapedText(heard: text).text(in: range)
    }

    /// The range from the first of `words` to the last; nil when there are none.
    private static func range(of words: ArraySlice<FixAlignment.Word>) -> Range<Int>? {
        guard let first = words.first, let last = words.last else { return nil }
        return first.range.lowerBound..<last.range.upperBound
    }
}
