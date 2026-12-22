import Foundation

// ADR 0019 D16
enum CutReason: String, Sendable {
    case cue
    case sound
    case swapped
    case saidAgain
    case openedAgain
    case cutShort
    case leftHanging

    static func reasoned(_ cuts: Set<Int>, in words: ArraySlice<String>) -> Set<Int> {
        var kept = Set<Int>()
        for run in runs(of: cuts) where find(for: run, in: words) != nil { kept.formUnion(run) }
        return kept
    }

    static func find(for run: Range<Int>, in words: ArraySlice<String>) -> CutReason? {
        let keys = words[run].map(key).filter { !$0.isEmpty }
        guard let opening = keys.first else { return .sound }
        if keys.allSatisfy(fillers.contains)
            || (keys.count <= 2 && keys.allSatisfy(sounds.contains))
        {
            return .sound
        }
        if shortQuestions.contains(keys), isFinished(run, in: words) { return nil }
        // ADR 0019 D17
        if isQuoted(run, in: words) || isSaidForWeight(run, in: words)
            || isBuiltUp(run, in: words) || isSaidTwice(run, in: words)
            || isStartOfLongerName(run, in: words)
        {
            return nil
        }
        let said = meant(keys, closing: words[run.upperBound - 1])
        if !isWholeWithItsCues(run, in: words), hasCue(said) {
            return isOnlyCues(keys) || isHalfTaken(run, in: words) ? nil : .cue
        }
        if said != keys { return nil }
        if isFinished(run, in: words) { return nil }

        var reach = words[run.upperBound..<min(words.endIndex, run.upperBound + run.count + 3)]
        if !endsSentence(words[run.upperBound - 1]), let end = reach.firstIndex(where: endsSentence)
        {
            reach = reach[...end]
        }
        let after = reach.map(opened).filter { !$0.isEmpty }
        guard let next = after.first else { return nil }
        let nextKey = key(words[run.upperBound])
        if keys.count == 1, swaps.contains(where: { $0.contains(opening) && $0.contains(nextKey) })
        {
            return .swapped
        }
        let span = keys.map(opened)
        if span[0] == next { return .saidAgain }
        if [openers, helpers].contains(where: { $0.contains(opening) && $0.contains(nextKey) }) {
            return .openedAgain
        }
        let before = words[max(words.startIndex, run.lowerBound - run.count)..<run.lowerBound]
        if before.map(opened).filter({ !$0.isEmpty }) == span { return .saidAgain }
        let shared = Set(span).intersection(after)
        if !shared.isSubset(of: small) || shared.count >= 2
            || (shared.count == 1 && span.count >= 3)
        {
            return .saidAgain
        }
        if next != span[span.count - 1], next.hasPrefix(span[span.count - 1]) { return .cutShort }
        if keys.count >= 2, hanging.contains(keys[keys.count - 1]),
            !hedges.contains(keys.suffix(2)), isBrokenOff(run, in: words)
        {
            return .leftHanging
        }
        return nil
    }

    static func runs(of cuts: Set<Int>) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        for index in cuts.sorted() {
            if let last = runs.last, last.upperBound == index {
                runs[runs.count - 1] = last.lowerBound..<(index + 1)
            } else {
                runs.append(index..<(index + 1))
            }
        }
        return runs
    }

    private static func hasCue(_ keys: [String]) -> Bool {
        if keys == ["know"] || cues.contains(keys) { return false }
        return keys.indices.contains { index in
            fillers.contains(keys[index]) || cues.contains { keys[index...].starts(with: $0) }
                || (keys[index] == "know"
                    && (index == 0 || !beforeMeantKnow.contains(keys[index - 1])))
        }
    }

    private static func meant(_ keys: [String], closing word: String) -> [String] {
        let isMeant =
            keys.suffix(3) == ["i", "mean", "it"] || keys.suffix(3) == ["i", "mean", "that"]
        return isMeant && key(word) != folded(word) ? Array(keys.dropLast(3)) : keys
    }

    // ADR 0019 D17
    private static func isWholeWithItsCues(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool
    {
        guard run.lowerBound == words.startIndex || endsSentence(words[run.lowerBound - 1]),
            !words[run].dropLast().contains(where: endsSentence), isFinished(run, in: words)
        else { return false }
        let keys = words[run].map(key)
        return !keys.indices.contains { index in
            let isSetOff =
                index == 0 || ",;:-".contains(words[run.lowerBound + index - 1].last ?? " ")
            return fillers.contains(keys[index])
                || cues.contains {
                    keys[index...].starts(with: $0) && (isSetOff || firm.contains($0))
                }
                || (keys[index] == "know"
                    && (index == 0 || !beforeMeantKnow.contains(keys[index - 1])))
        }
    }

    // ADR 0019 D17
    private static func isSaidForWeight(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let span = words[run].map(opened)
        guard
            let size = [1, 2].first(where: { size in
                size <= span.count && span.indices.allSatisfy { span[$0] == span[$0 % size] }
            })
        else { return false }
        var (first, end) = (run.lowerBound, run.upperBound)
        while first > words.startIndex, opened(words[first - 1]) == opened(words[first - 1 + size])
        {
            first -= 1
        }
        while end < words.endIndex, opened(words[end]) == opened(words[end - size]) { end += 1 }
        let unit = words[first..<(first + size)].map(opened)
        if pronouns.contains(unit[0])
            || unit.allSatisfy({ small.contains($0) || fillers.contains($0) })
        {
            return false
        }
        let length = end - first
        return length - run.count >= 2 * size || (size == 2 && length >= 5 && length % 2 == 1)
    }

    // ADR 0019 D17
    private static func isOnlyCues(_ keys: [String]) -> Bool {
        var reached: Set<Int> = [0]
        for index in keys.indices where reached.contains(index) {
            if fillers.contains(keys[index]) { reached.insert(index + 1) }
            for cue in cues where keys[index...].starts(with: cue) {
                reached.insert(index + cue.count)
            }
        }
        return reached.contains(keys.count)
    }

    // ADR 0019 D17
    private static func isQuoted(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let marks =
            words[..<run.lowerBound].joined() + String(words[run.lowerBound].prefix(1))
        func count(_ mark: Character) -> Int { marks.count { $0 == mark } }
        return !count("\"").isMultiple(of: 2) || count("\u{201C}") > count("\u{201D}")
    }

    // ADR 0019 D17
    private static func isHalfTaken(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let before = Set(
            words[max(words.startIndex, run.lowerBound - 2)..<run.lowerBound].map(opened)
        ).subtracting(small)
        let after = words[run.upperBound..<min(words.endIndex, run.upperBound + 2)].map(opened)
        return !before.isDisjoint(with: after) && before.isDisjoint(with: words[run].map(opened))
    }

    // ADR 0019 D17
    private static func isStartOfLongerName(
        _ run: Range<Int>, in words: ArraySlice<String>
    ) -> Bool {
        guard run.lowerBound > words.startIndex, !endsSentence(words[run.lowerBound - 1]),
            words[run.upperBound - 1].last == ",",
            run.upperBound + run.count < words.endIndex
        else { return false }
        let after = words[run.upperBound...(run.upperBound + run.count)]
        return (words[run] + after).allSatisfy { $0.first?.isUppercase == true }
            && words[run].map(key) == after.dropLast().map(key)
            && !firstPerson.contains(key(words[run.lowerBound]))
    }

    // ADR 0019 D17
    private static func isBuiltUp(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        guard run.count >= 3, words[run.upperBound - 1].last == "," else { return false }
        let start = words[run].prefix(2).map(key)
        let openings = words[run.upperBound...].dropLast()
        let end = openings.firstIndex(where: endsSentence) ?? openings.endIndex
        return openings.indices.count {
            $0 <= end && [key(words[$0]), key(words[$0 + 1])] == start
        } >= 2
    }

    // ADR 0019 D17
    private static func isSaidTwice(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        guard run.count == 1, run.upperBound < words.endIndex,
            key(words[run.lowerBound]) == key(words[run.upperBound])
        else { return false }
        let word = key(words[run.lowerBound])
        if ["is", "was"].contains(word) {
            let before = words[..<run.lowerBound]
            let start = before.lastIndex(where: endsSentence).map { $0 + 1 } ?? before.startIndex
            return before[start...].contains { openers.contains(key($0)) }
        }
        return ![word, stems[word] ?? word, opened(word)].contains(where: small.contains)
            && !fillers.contains(word) && word != "let's"
    }

    // ADR 0019 D17
    private static func isBrokenOff(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let last = words[run.upperBound - 1]
        if key(last) != folded(last) { return true }
        if run.count == 2, openers.contains(key(words[run.lowerBound])) { return false }
        guard run.upperBound < words.endIndex else { return false }
        let next = words[run.upperBound]
        let nextKey = key(next)
        let isNewSentence =
            next.first?.isUppercase == true
            && !firstPerson.contains(nextKey)
        return isNewSentence || pronouns.contains(nextKey) || openers.contains(nextKey)
            || starters.contains(nextKey)
            || contractions.contains {
                nextKey.hasSuffix($0) && pronouns.contains(String(nextKey.dropLast($0.count)))
            }
    }

    private static func isFinished(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        guard run.count >= 2, endsSentence(words[run.upperBound - 1]) else { return false }
        if run.count == 2 {
            guard isShortSentence(run, in: words) else { return false }
        } else if hanging.contains(key(words[run.upperBound - 1])) {
            return false
        }
        return !isRepeated(run, in: words)
    }

    private static func isShortSentence(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let last = words[run.upperBound - 1]
        let closing = key(last)
        let canClose = !small.contains(closing) || objects.contains(closing) || last.last == "?"
        let isWhole =
            shortQuestions.contains([key(words[run.lowerBound]), closing])
            || (canClose && !hanging.contains(closing))
            || (["in", "on"].contains(closing)
                && ["'m", "'re", "'s"].contains { key(words[run.lowerBound]).hasSuffix($0) })
        guard isWhole, run.upperBound < words.endIndex else { return isWhole }
        let next = words[run.upperBound]
        return next.first?.isLowercase != true && key(next) != closing
    }

    private static func isRepeated(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let after = words[run.upperBound..<min(words.endIndex, run.upperBound + run.count)]
        let (said, again) = (words[run].map(opened), after.map(opened))
        guard said.count == again.count, let last = said.last, let longer = again.last else {
            return false
        }
        return said.dropLast() == again.dropLast() && longer.hasPrefix(last)
    }

    private static func endsSentence(_ word: String) -> Bool {
        word.last.map { ".?!".contains($0) } ?? false
    }

    private static func key(_ word: String) -> String {
        let plain = folded(word)
        let edge = { (character: Character) in !character.isLetter && !character.isNumber }
        guard let first = plain.firstIndex(where: { !edge($0) }),
            let last = plain.lastIndex(where: { !edge($0) })
        else { return "" }
        return String(plain[first...last])
    }

    private static func folded(_ word: String) -> String {
        word.replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
    }

    private static func opened(_ word: String) -> String {
        var plain = key(word)
        if let end = contractions.first(where: { plain.hasSuffix($0) && plain.count > $0.count }) {
            plain.removeLast(end.count)
        }
        return stems[plain] ?? plain
    }
}

// ADR 0019 D16
extension CutReason {
    private static let cues: [[String]] = [
        "no", "nope", "nah", "not", "wait", "weight", "waite", "sorry", "sari", "actually",
        "i mean", "i meant", "rather", "instead", "make it", "make that", "make them", "scratch",
        "strike", "delete", "forget", "ignore", "never mind", "nevermind", "start over",
        "start again", "starting over", "correct", "correction", "oops", "whoops", "change",
        "let's make", "let's say", "let's do", "let's go with", "let's try", "how about",
        "what about", "move it", "push it", "switch it", "bump it", "use", "go with", "rephrase",
        "again", "let me", "excuse me", "pardon", "hold on", "hang on", "my bad", "my mistake",
        "apologies", "to be exact", "to be precise", "should i say", "that is", "well", "or",
        "but",
    ].map { $0.split(separator: " ").map(String.init) }

    // ADR 0019 D17
    private static let firm = Set(
        [
            "no", "nope", "nah", "sorry", "sari", "i mean", "i meant", "scratch", "oops", "whoops",
            "never mind", "nevermind", "correction", "my bad", "my mistake", "pardon", "excuse me",
            "hold on", "hang on", "apologies", "start over", "start again", "starting over",
        ].map { $0.split(separator: " ").map(String.init) })
    private static let firstPerson = set("i i'm i'll i've i'd")
    private static let starters = set(
        "let's maybe there's that's can could should would do does did is are was were")

    private static let fillers = set("oh um uh er err ere eh ah ur erm uhm hmm mm")
    private static let beforeMeantKnow = set("you i to they we")
    private static let sounds = set("a u um uh er ah hm mm hmm eh am al oh uhm erm")
    private static let small = set(
        """
        a an the and or but if then so of to in on at by for with from as is are was were be been \
        it its this that these those i you he she we they me him her us them my your his our their \
        do does did have has had will would can could should may might there
        """)
    private static let articles = set(
        "a an the my your his her our their this that these those some any")
    private static let pronouns = set("i we you he she they it")
    private static let prepositions = set("in on at to for from by with of into onto about")
    private static let helpers = set(
        "is are was were do does did have has had can could will would should may might must")
    private static let openers = set(
        "what which who whom whose when where why how if whether because")
    private static let hanging = set(
        """
        a an the my your our their in on at to for from by with of into onto about is are was were \
        do does did have has had can could will would should may might must i we he she they and or \
        but because if that than as so not very really just gonna wanna be been being am i'm we're \
        he's she's they're it's that's there's
        """)
    private static let hedges: Set<ArraySlice<String>> = [
        ["kind", "of"], ["sort", "of"], ["type", "of"],
    ]
    private static let objects = set("me him us them this that these those there")
    private static let shortQuestions: Set<[String]> = [
        ["why", "not"], ["where", "to"], ["what", "for"], ["how", "so"], ["who", "with"],
        ["what", "about"],
    ]
    private static let swaps = [articles, pronouns, prepositions, helpers]
    private static let contractions = ["n't", "'s", "'re", "'ve", "'ll", "'d", "'m"]
    private static let stems = [
        "has": "have", "had": "have", "is": "be", "are": "be", "was": "be", "were": "be",
        "am": "be", "does": "do", "did": "do", "an": "a", "these": "this", "those": "that",
    ]

    private static func set(_ words: String) -> Set<String> {
        Set(words.split(separator: " ").map(String.init))
    }
}
