import AwaazWriting
import Foundation

// ADR 0019 D16
enum CutReason: String, Sendable {
    case sound
    case takenBack
    case saidAgain

    static func reasoned(_ cuts: Set<Int>, in words: ArraySlice<String>) -> Set<Int> {
        var kept = Set<Int>()
        for run in runs(of: cuts) {
            let run = lengthened(run, in: words)
            let cue = cueStarts(words[run].map(key)).min() ?? 0
            let whole = cue > 0 ? widened(run, cueAt: run.lowerBound + cue, in: words) : run
            if find(for: whole, in: words) != nil { kept.formUnion(whole) }
        }
        return kept
    }

    // ADR 0019 D16
    private static func lengthened(_ run: Range<Int>, in words: ArraySlice<String>) -> Range<Int> {
        let isTakenBack = cueStarts(words[run].map(key)).min().map { $0 > 0 } ?? false
        for start in (isTakenBack ? [run.upperBound] : []) + run.suffix(2).reversed() {
            for end in (run.upperBound + 1)...min(run.upperBound + 2, start + 3)
            where end < words.endIndex && closes(words[end - 1])
                && cues.contains(words[start..<end].map(key))
            {
                return run.lowerBound..<end
            }
        }
        return run
    }

    // ADR 0019 D16
    private static func widened(
        _ run: Range<Int>, cueAt cue: Int, in words: ArraySlice<String>
    ) -> Range<Int> {
        let before = words[..<run.lowerBound]
        let start = before.lastIndex(where: endsSentence).map { $0 + 1 } ?? before.startIndex
        let again = (start..<run.lowerBound).first { index in
            isNext(words[index..<run.lowerBound].map(opened), at: run.upperBound, in: words)
        }
        if let again { return again..<run.upperBound }
        let numbered = words[start..<run.lowerBound].reversed().prefix {
            Kind($0) == .number && !closes($0)
        }
        let first = run.lowerBound - numbered.count
        let ahead = words[run.upperBound...].prefix(cue - first)
        let endsTheSame =
            !numbered.isEmpty && ahead.count == cue - first
            && ahead.last.map(opened) == opened(words[cue - 1])
        return endsTheSame && ahead.contains { Kind($0) == .number }
            ? first..<run.upperBound : run
    }

    static func find(for run: Range<Int>, in words: ArraySlice<String>) -> CutReason? {
        let keys = words[run].map(key)
        let said = keys.filter { !$0.isEmpty }
        if said.allSatisfy(fillers.contains) { return .sound }
        guard run.upperBound < words.endIndex else { return nil }
        let next = words[run.upperBound]
        if said.count <= 2, said.allSatisfy(sounds.contains) {
            return small.contains(key(next)) || Kind(next) == .number ? .sound : nil
        }
        if isQuoted(run, in: words) || isRepeatedAloud(after: run, in: words) { return nil }
        if let cue = cueStarts(keys).min() {
            if cue == 0 {
                let isDoubled =
                    keys.count == 1 && small.contains(keys[0]) && opened(keys[0]) == opened(next)
                return isDoubled ? .saidAgain : nil
            }
            let said = run.lowerBound..<(run.lowerBound + cue)
            if isTakenBack(said, before: run.upperBound, in: words) { return .takenBack }
        }
        return isSaidAgain(run, in: words) ? .saidAgain : nil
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

    private static func cueStarts(_ keys: [String]) -> Set<Int> {
        var reached: Set<Int> = [keys.count]
        for end in keys.indices.reversed().map({ $0 + 1 }) where reached.contains(end) {
            for cue in cues where keys[..<end].suffix(cue.count).elementsEqual(cue) {
                reached.insert(end - cue.count)
            }
        }
        return reached.subtracting([keys.count])
    }

    // ADR 0019 D17
    private static func isQuoted(_ run: Range<Int>, in words: ArraySlice<String>) -> Bool {
        let marks = words[..<run.lowerBound].joined() + words[run.lowerBound].prefix(1)
        func count(_ mark: Character) -> Int { marks.count { $0 == mark } }
        return !count("\"").isMultiple(of: 2) || count("\u{201C}") > count("\u{201D}")
    }

    // ADR 0019 D17
    private static func isRepeatedAloud(
        after run: Range<Int>, in words: ArraySlice<String>
    ) -> Bool {
        repeating.contains {
            words[run.upperBound...].prefix($0.count).map(key).elementsEqual($0)
        }
    }

    // ADR 0019 D16
    private static func isTakenBack(
        _ said: Range<Int>, before next: Int, in words: ArraySlice<String>
    ) -> Bool {
        let (first, last, follower) = (
            words[said.lowerBound], words[said.upperBound - 1], words[next]
        )
        let cue = words[said.upperBound..<next].map(key)
        if words[said].dropLast().contains(where: endsSentence) { return false }
        let opensSentence =
            said.lowerBound == words.startIndex || endsSentence(words[said.lowerBound - 1])
        let erases = says(cue, erasing)
        if erases, opensSentence,
            !words[next...].prefix(5).contains(where: { leaning.contains(key($0)) })
        {
            return true
        }
        let isFirm = erases || says(cue, firm)
        let hasKind = Kind(first) != nil || Kind(follower) != nil
        let isOneKind =
            hasKind
            && kind(at: said.lowerBound, in: words[..<said.upperBound]) == kind(at: next, in: words)
        if !isFirm || cue[0] == "wait", !closes(last), !isOneKind { return false }
        if cue[0] == "i", !closes(last), closes(words[next - 1]) { return false }
        if weight.contains(key(follower)) || (key(follower) == "not" && key(first) != "not") {
            return false
        }
        if endsSentence(last) {
            let end = words[next...].first(where: endsSentence) ?? words[words.endIndex - 1]
            let isAnswered = last.last == "?" && answers.contains(cue[0]) && end.last != "?"
            if isAnswered || (opensSentence && !isFirm) { return false }
        }
        if hasKind {
            return isOneKind
                && !(Kind(follower) == .number && isInsideNumber(said.lowerBound, in: words))
        }
        if leavesNumber(said, before: next, in: words) { return false }
        if isUnchanged(said, before: next, in: words) {
            return said.count > 2 && hanging.contains(key(last))
        }
        return !isTalkedAbout(said, before: next, in: words)
            && !isDenial(said, before: next, in: words)
            && takesPlace(of: said, before: next, cue: cue, isFirm: isFirm, in: words)
    }

    // ADR 0019 D16
    private static func takesPlace(
        of said: Range<Int>, before next: Int, cue: [String], isFirm: Bool,
        in words: ArraySlice<String>
    ) -> Bool {
        let (first, follower) = (words[said.lowerBound], words[next])
        if opened(first) == opened(follower) || (isFirm && isSwap(first, follower, in: swaps)) {
            return true
        }
        if said.count <= 3, isName(said.lowerBound, in: words), isName(next, in: words) {
            return true
        }
        if said.count > 1 {
            let last = next + said.count - 1
            return last < words.endIndex
                && opened(words[last]) == opened(words[said.upperBound - 1])
        }
        if isSmall(key(first)) || isSmall(key(follower)) { return false }
        return closes(follower)
            || (says(cue, swapping) && said.lowerBound > words.startIndex
                && slots.contains(key(words[said.lowerBound - 1])))
    }

    // ADR 0019 D17
    private static func isUnchanged(
        _ said: Range<Int>, before next: Int, in words: ArraySlice<String>
    ) -> Bool {
        isNext(plain(said, in: words), at: next, in: words)
    }

    private static func plain(_ said: Range<Int>, in words: ArraySlice<String>) -> [String] {
        var same = words[said].map(opened)
        while same.count > 1, let last = same.last, ["and", "but"].contains(last) {
            same.removeLast()
        }
        return same
    }

    // ADR 0019 D17
    private static func leavesNumber(
        _ said: Range<Int>, before next: Int, in words: ArraySlice<String>
    ) -> Bool {
        guard said.lowerBound > words.startIndex else { return false }
        let before = words[said.lowerBound - 1]
        return Kind(before) == .number && !closes(before)
            && words[next...].prefix(said.count).contains { Kind(opened($0)) == .number }
    }

    // ADR 0019 D17
    private static func isTalkedAbout(
        _ said: Range<Int>, before next: Int, in words: ArraySlice<String>
    ) -> Bool {
        guard said.count > 1, articles.contains(key(words[said.lowerBound])) else { return false }
        return words[next...].dropFirst().first.map(opened) == plain(said, in: words).last
    }

    // ADR 0019 D17
    private static func isDenial(
        _ said: Range<Int>, before next: Int, in words: ArraySlice<String>
    ) -> Bool {
        let cue = words[next - 1]
        guard answers.contains(key(cue)), !closes(cue) else { return false }
        let (last, follower) = (words[said.upperBound - 1], key(words[next]))
        if articles.contains(follower) || pronouns.contains(follower) {
            let ahead = words[next...].prefix(said.count)
            guard ahead.count == said.count, let end = ahead.last else { return true }
            let endsTheSame = said.count > 1 && opened(end) == opened(last)
            let startsTheSame =
                said.count > 2 && isNext(words[said].prefix(2).map(opened), at: next, in: words)
            return !(endsTheSame || startsTheSame || closes(end))
        }
        if prepositions.contains(follower), follower == key(words[said.lowerBound]), !closes(last) {
            return false
        }
        guard said.count > 1, next + 1 < words.endIndex,
            let second = Kind(words[said.lowerBound + 1])
        else { return true }
        return second != Kind(words[next + 1])
    }

    // ADR 0019 D16
    private static func kind(at index: Int, in words: ArraySlice<String>) -> Kind? {
        let isLed = slots.contains(key(words[index])) && index + 1 < words.endIndex
        return Kind(words[isLed ? index + 1 : index])
    }

    // ADR 0019 D17
    private static func isInsideNumber(_ index: Int, in words: ArraySlice<String>) -> Bool {
        guard index > words.startIndex, !closes(words[index - 1]) else { return false }
        if Kind(words[index - 1]) == .number { return true }
        return key(words[index - 1]) == "and" && index - 1 > words.startIndex
            && Kind(words[index - 2]) == .number
    }

    // ADR 0019 D16
    private static func isSaidAgain(_ cut: Range<Int>, in heard: ArraySlice<String>) -> Bool {
        var words = Array(heard)
        var run = (cut.lowerBound - heard.startIndex)..<(cut.upperBound - heard.startIndex)
        while run.count > 1, fillers.contains(key(words[run.upperBound - 1])) {
            words.remove(at: run.upperBound - 1)
            run = run.lowerBound..<(run.upperBound - 1)
        }
        let keys = words[run].map(key)
        let last = words[run.upperBound - 1]
        if words[run].dropLast().contains(where: endsSentence) { return false }
        if keys.count > 1, says(keys, inside) { return false }
        if endsSentence(last), !isBrokenSentence(keys, closing: last) { return false }
        let same = words[run].map(opened)
        if keys.count > 1, keys.last == "and",
            isNext(Array(same.dropLast()), at: run.upperBound, in: words[...])
        {
            return false
        }
        let size =
            (1...same.count).first { size in
                same.count.isMultiple(of: size)
                    && same.indices.allSatisfy { same[$0] == same[$0 % size] }
            } ?? same.count
        if isNext(Array(same.prefix(size)), at: run.upperBound, in: words[...]) {
            return isSlip(of: size, run, in: words)
        }
        return startsOver(run, keys: keys, in: words)
    }

    // ADR 0019 D17
    private static func isBrokenSentence(_ keys: [String], closing last: String) -> Bool {
        let isWhole =
            keys.count == 2 && ["in", "on"].contains(keys[1])
            && ["'m", "'re", "'s"].contains(where: keys[0].hasSuffix)
        return hanging.contains(keys[keys.count - 1]) && !isWhole
            && !shortQuestions.contains(keys) && !(keys.last == "you" && last.last == "?")
    }

    // ADR 0019 D17
    private static func isSlip(of size: Int, _ run: Range<Int>, in words: [String]) -> Bool {
        let keys = words[run].map(key)
        let unit = keys.prefix(size)
        let before = words[..<run.lowerBound]
        if unit.allSatisfy(isSmall) {
            let start = before.lastIndex(where: endsSentence).map { $0 + 1 } ?? 0
            let isAsked = before[start...].contains { openers.contains(key($0)) }
            return unit.map(opened) != ["so"]
                && !(size == 1 && ["is", "was"].contains(keys[0]) && isAsked)
        }
        let opens = isSmall(keys[0]) || openers.contains(opened(keys[0]))
        let isNamedAgain =
            articles.contains(keys[0]) && closes(words[run.upperBound - 1])
            && !(before.last.map { closes($0) || opening.contains(key($0)) } ?? true)
        return run.count == size && !isNamedAgain
            && (opens
                || (hanging.contains(keys[keys.count - 1])
                    && !closes(words[run.upperBound - 1])))
            && before.last.map(opened) != unit.last.map(opened)
            && before.suffix(size).map(opened) != unit.map(opened)
            && !closes(words[run.upperBound + size - 1])
    }

    // ADR 0019 D16
    private static func startsOver(_ run: Range<Int>, keys: [String], in words: [String]) -> Bool {
        let (first, next) = (words[run.lowerBound], words[run.upperBound])
        if keys.count == 1 {
            return isSwap(first, next, in: swaps)
                || (keys[0].count > 1 && !isSmall(keys[0]) && key(next) != keys[0]
                    && key(next).hasPrefix(keys[0]))
        }
        if keys.count <= 3, isSmall(keys[0]) || openers.contains(opened(first)),
            breaksOff(keys, before: run.upperBound, in: words)
        {
            return true
        }
        guard hanging.contains(keys[keys.count - 1]) else { return false }
        if opened(first) == opened(next) {
            return isSmall(keys[0]) || openers.contains(opened(first))
        }
        if isSwap(first, next, in: [prepositions, helpers, openers]) { return true }
        return breaking.contains(keys[keys.count - 1]) && closes(words[run.upperBound - 1])
            && (run.lowerBound == 0 || closes(words[run.lowerBound - 1]))
    }

    // ADR 0019 D16
    private static func breaksOff(_ keys: [String], before next: Int, in words: [String]) -> Bool {
        let ahead = words[next...].prefix(keys.count).map(key)
        guard ahead.count == keys.count, let part = keys.last, let whole = ahead.last else {
            return false
        }
        return ahead.dropLast() == keys.dropLast() && part.count > 1 && !small.contains(part)
            && whole != part && whole.hasPrefix(part)
    }

    private static func isNext(
        _ said: [String], at index: Int, in words: ArraySlice<String>
    ) -> Bool {
        words[index...].prefix(said.count).map(opened) == said
    }

    private static func isName(_ index: Int, in words: ArraySlice<String>) -> Bool {
        words[index].first?.isUppercase == true && index > words.startIndex
            && !endsSentence(words[index - 1]) && !firstPerson.contains(key(words[index]))
    }

    private static func isSwap(_ said: String, _ next: String, in sets: [Set<String>]) -> Bool {
        sets.contains { $0.contains(key(said)) && $0.contains(key(next)) }
    }

    private static func isSmall(_ key: String) -> Bool {
        small.contains(key) || small.contains(opened(key)) || fillers.contains(key)
            || key == "let's"
    }

    private static func says(_ keys: [String], _ phrases: Set<[String]>) -> Bool {
        keys.indices.contains { index in phrases.contains { keys[index...].starts(with: $0) } }
    }

    private static func endsSentence(_ word: String) -> Bool {
        guard let last = word.last, ".?!".contains(last) else { return false }
        return !(last == "." && shortened.contains(key(word)))
    }

    private static func closes(_ word: String) -> Bool {
        word.last.map { ",.;:?!".contains($0) } ?? false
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
    private enum Kind {
        case number
        case day
        case month

        init?(_ word: String) {
            let key = CutReason.key(word)
            guard let first = key.first else { return nil }
            let parts = key.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            var single = key[...]
            while single.last == "s" { single.removeLast() }
            if first.isNumber || parts.allSatisfy(numbers.contains) {
                self = .number
            } else if days.contains(key) || days.contains(String(single)) {
                self = .day
            } else if months.contains(key) {
                self = .month
            } else {
                return nil
            }
        }
    }

    private static let erasing = phrases(
        """
        scratch that|strike that|delete that|forget that|ignore that|never mind|nevermind|\
        let me rephrase|let me rephrase that|rephrase that|let me say that again|\
        let me start over|let's start over|start over|start again|starting over|\
        let me try again|let me try that again|let's try that again|\
        let's try that from the beginning|scratch it|delete it|correct that
        """)
    private static let firm = phrases(
        """
        no|nope|nah|sorry|sari|i mean|i meant|or rather|oops|whoops|correction|my bad|\
        my mistake|excuse me|pardon|wait
        """)
    private static let soft = phrases(
        """
        weight|waite|actually|rather|instead|make it|make that|make them|pardon me|apologies|\
        hold on|hang on|or|well|know|let's say|let's make it|let's make that|let's do|\
        let's go with|how about|what about|change that to|change it to|should i say|\
        to be exact|to be precise|let me
        """)
    private static let swapping = phrases(
        "sorry|sari|or rather|no wait|wait no|correction|oops|whoops|make that")
    private static let cues = erasing.union(firm).union(soft).union(fillers.map { [$0] })
    private static let inside = erasing.union(firm).union([["actually"]])
    private static let answers = set("no nope nah")
    private static let weight = set("seriously really honestly literally truly")
    private static let repeating = phrases("i repeat|and i repeat|i say again")
    private static let opening = set("so and but because then")

    private static let fillers = set("oh um uh er err ere eh ah ur erm uhm hmm mm")
    private static let sounds = set("a u um uh er ah hm mm hmm eh am al oh uhm erm")
    private static let small = SmallWords.all
    private static let articles = set(
        "a an the my your his her our their this that these those some any")
    private static let pronouns = set("i we you he she they it")
    private static let prepositions = set(
        """
        in on at to for from by with of into onto about behind under over near between before \
        after around
        """)
    private static let helpers = set(
        "is are was were do does did have has had can could will would should may might must")
    private static let openers = set(
        "what which who whom whose when where why how if whether because once")
    private static let swaps = [articles, pronouns, prepositions, helpers, openers]
    private static let slots = articles.union(prepositions)
    private static let breaking = set(
        "a an the my your our their his her and or but because if than")
    private static let hanging = breaking.union(helpers).union(
        set(
            """
            in on at to for from by with of into onto about i we he she they you that as so not \
            very really just gonna wanna be been being am i'm we're he's she's they're it's \
            that's there's
            """))
    private static let leaning = set(
        "it its they them he him she her that this those these there one ones")
    private static let numbers = set(
        """
        zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen \
        fifteen sixteen seventeen eighteen nineteen twenty thirty forty fifty sixty seventy \
        eighty ninety hundred thousand million billion half quarter dozen first second third \
        fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth \
        fifteenth sixteenth seventeenth eighteenth nineteenth twentieth thirtieth oh
        """)
    private static let days = set(
        """
        monday tuesday wednesday thursday friday saturday sunday today tomorrow tonight \
        yesterday noon midnight
        """)
    private static let months = set(
        """
        january february march april may june july august september october november december
        """)
    private static let shortQuestions = phrases(
        "why not|where to|what for|how so|who with|what about")
    private static let shortened = set("mr mrs ms dr prof st a.m p.m am pm vs etc e.g i.e no")
    private static let firstPerson = set("i i'm i'll i've i'd")
    private static let contractions = ["n't", "'s", "'re", "'ve", "'ll", "'d", "'m"]
    private static let stems = [
        "has": "have", "had": "have", "is": "be", "are": "be", "was": "be", "were": "be",
        "am": "be", "does": "do", "did": "do", "an": "a", "these": "this", "those": "that",
    ]

    private static func set(_ words: String) -> Set<String> {
        Set(words.split(separator: " ").map(String.init))
    }

    private static func phrases(_ list: String) -> Set<[String]> {
        Set(list.split(separator: "|").map { $0.split(separator: " ").map(String.init) })
    }
}
