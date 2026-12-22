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
        if hasCue(meant(keys, closing: words[run.upperBound - 1])) { return .cue }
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
        if keys.count >= 2, hanging.contains(keys[keys.count - 1]), !hedges.contains(keys.suffix(2))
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
        let isClosed = word.last.map { !$0.isLetter && !$0.isNumber } ?? false
        return isClosed && keys.suffix(3) == ["i", "mean", "it"] ? Array(keys.dropLast(3)) : keys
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
        let plain = word.replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
        let edge = { (character: Character) in !character.isLetter && !character.isNumber }
        guard let first = plain.firstIndex(where: { !edge($0) }),
            let last = plain.lastIndex(where: { !edge($0) })
        else { return "" }
        return String(plain[first...last])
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
