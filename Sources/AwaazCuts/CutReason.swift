import AwaazWriting
import Foundation

// ADR 0019 D16
enum CutReason: Sendable {
    case sound
    case takenBack
    case saidAgain

    static func reasoned(_ cuts: Set<Int>, in words: ArraySlice<String>) -> Set<Int> {
        Reading(words: words).reasoned(cuts)
    }

    static func find(for run: Range<Int>, in words: ArraySlice<String>) -> CutReason? {
        Reading(words: words).find(for: run)
    }

    static func runs(of cuts: Set<Int>) -> [Range<Int>] {
        Array(IndexSet(cuts).rangeView)
    }
}

private struct Reading {
    let words: ArraySlice<String>

    func reasoned(_ cuts: Set<Int>) -> Set<Int> {
        var kept = Set<Int>()
        for run in CutReason.runs(of: cuts) {
            let run = lengthened(run)
            let cue = cueStart(words[run].map(key)) ?? 0
            let whole = cue > 0 ? widened(run, cueAt: run.lowerBound + cue) : run
            if find(for: whole) != nil { kept.formUnion(whole) }
        }
        return kept
    }

    // ADR 0019 D16
    private func lengthened(_ run: Range<Int>) -> Range<Int> {
        let isTakenBack = cueStart(words[run].map(key)) ?? 0 > 0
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
    private func widened(_ run: Range<Int>, cueAt cue: Int) -> Range<Int> {
        let before = words[..<run.lowerBound]
        let start = before.lastIndex(where: endsSentence).map { $0 + 1 } ?? before.startIndex
        let again = (start..<run.lowerBound).first { index in
            isNext(words[index..<run.lowerBound].map(opened), at: run.upperBound)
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

    func find(for run: Range<Int>) -> CutReason? {
        let keys = words[run].map(key)
        let said = keys.filter { !$0.isEmpty }
        if said.allSatisfy(fillers.contains) { return .sound }
        guard run.upperBound < words.endIndex else { return nil }
        let next = words[run.upperBound]
        if said.count <= 2, said.allSatisfy(sounds.contains) {
            return small.contains(key(next)) || Kind(next) == .number ? .sound : nil
        }
        if isQuoted(run) || isRepeatedAloud(after: run) { return nil }
        if let cue = cueStart(keys) {
            if cue == 0 {
                let isDoubled =
                    keys.count == 1 && small.contains(keys[0])
                    && opened(keys[0]) == opened(next)
                return isDoubled ? .saidAgain : nil
            }
            let said = run.lowerBound..<(run.lowerBound + cue)
            if isTakenBack(said, before: run.upperBound) { return .takenBack }
        }
        return isSaidAgain(run) ? .saidAgain : nil
    }

    private func cueStart(_ keys: [String]) -> Int? {
        var reached: Set<Int> = [keys.count]
        for end in keys.indices.reversed().map({ $0 + 1 }) where reached.contains(end) {
            for cue in cues where keys[..<end].suffix(cue.count).elementsEqual(cue) {
                reached.insert(end - cue.count)
            }
        }
        return reached.min().flatMap { $0 < keys.count ? $0 : nil }
    }

    // ADR 0019 D17
    private func isQuoted(_ run: Range<Int>) -> Bool {
        let marks = words[..<run.lowerBound].joined() + words[run.lowerBound].prefix(1)
        func count(_ mark: Character) -> Int { marks.count { $0 == mark } }
        return !count("\"").isMultiple(of: 2) || count("\u{201C}") > count("\u{201D}")
    }

    // ADR 0019 D17
    private func isRepeatedAloud(after run: Range<Int>) -> Bool {
        repeating.contains {
            words[run.upperBound...].prefix($0.count).map(key).elementsEqual($0)
        }
    }

    // ADR 0019 D16
    private func isTakenBack(_ said: Range<Int>, before next: Int) -> Bool {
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
            && kind(at: said.lowerBound, before: said.upperBound)
                == kind(at: next, before: words.endIndex)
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
                && !(Kind(follower) == .number && isInsideNumber(said.lowerBound))
        }
        if leavesNumber(said, before: next) { return false }
        if isUnchanged(said, before: next) {
            return said.count > 2 && hanging.contains(key(last))
        }
        return !isTalkedAbout(said, before: next)
            && !isDenial(said, before: next)
            && takesPlace(of: said, before: next, cue: cue, isFirm: isFirm)
    }

    // ADR 0019 D16
    private func takesPlace(
        of said: Range<Int>, before next: Int, cue: [String], isFirm: Bool
    ) -> Bool {
        let (first, follower) = (words[said.lowerBound], words[next])
        if opened(first) == opened(follower) || (isFirm && isSwap(first, follower, in: swaps)) {
            return true
        }
        if said.count <= 3, isName(said.lowerBound), isName(next) { return true }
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
    private func isUnchanged(_ said: Range<Int>, before next: Int) -> Bool {
        isNext(plain(said), at: next)
    }

    private func plain(_ said: Range<Int>) -> [String] {
        var same = words[said].map(opened)
        while same.count > 1, let last = same.last, ["and", "but"].contains(last) {
            same.removeLast()
        }
        return same
    }

    // ADR 0019 D17
    private func leavesNumber(_ said: Range<Int>, before next: Int) -> Bool {
        guard said.lowerBound > words.startIndex else { return false }
        let before = words[said.lowerBound - 1]
        return Kind(before) == .number && !closes(before)
            && words[next...].prefix(said.count).contains { Kind(opened($0)) == .number }
    }

    // ADR 0019 D17
    private func isTalkedAbout(_ said: Range<Int>, before next: Int) -> Bool {
        guard said.count > 1, articles.contains(key(words[said.lowerBound])) else {
            return false
        }
        return words[next...].dropFirst().first.map(opened) == plain(said).last
    }

    // ADR 0019 D17
    private func isDenial(_ said: Range<Int>, before next: Int) -> Bool {
        let cue = words[next - 1]
        guard answers.contains(key(cue)), !closes(cue) else { return false }
        let (last, follower) = (words[said.upperBound - 1], key(words[next]))
        if articles.contains(follower) || pronouns.contains(follower) {
            let ahead = words[next...].prefix(said.count)
            guard ahead.count == said.count, let end = ahead.last else { return true }
            let endsTheSame = said.count > 1 && opened(end) == opened(last)
            let startsTheSame =
                said.count > 2 && isNext(words[said].prefix(2).map(opened), at: next)
            return !(endsTheSame || startsTheSame || closes(end))
        }
        if prepositions.contains(follower), follower == key(words[said.lowerBound]),
            !closes(last)
        {
            return false
        }
        guard said.count > 1, next + 1 < words.endIndex,
            let second = Kind(words[said.lowerBound + 1])
        else { return true }
        return second != Kind(words[next + 1])
    }

    // ADR 0019 D16
    private func kind(at index: Int, before end: Int) -> Kind? {
        let isLed = slots.contains(key(words[index])) && index + 1 < end
        return Kind(words[isLed ? index + 1 : index])
    }

    // ADR 0019 D17
    private func isInsideNumber(_ index: Int) -> Bool {
        guard index > words.startIndex, !closes(words[index - 1]) else { return false }
        if Kind(words[index - 1]) == .number { return true }
        return key(words[index - 1]) == "and" && index - 1 > words.startIndex
            && Kind(words[index - 2]) == .number
    }

    // ADR 0019 D16
    private func isSaidAgain(_ cut: Range<Int>) -> Bool {
        var words = Array(self.words)
        var run =
            (cut.lowerBound - self.words.startIndex)..<(cut.upperBound - self.words.startIndex)
        while run.count > 1, fillers.contains(key(words[run.upperBound - 1])) {
            words.remove(at: run.upperBound - 1)
            run = run.lowerBound..<(run.upperBound - 1)
        }
        return Reading(words: words[...]).isSaidAgainUnfilled(run)
    }

    // ADR 0019 D16
    private func isSaidAgainUnfilled(_ run: Range<Int>) -> Bool {
        let keys = words[run].map(key)
        let last = words[run.upperBound - 1]
        if words[run].dropLast().contains(where: endsSentence) { return false }
        if keys.count > 1, says(keys, inside) { return false }
        if endsSentence(last), !isBrokenSentence(keys, closing: last) { return false }
        let same = words[run].map(opened)
        if keys.count > 1, keys.last == "and",
            isNext(Array(same.dropLast()), at: run.upperBound)
        {
            return false
        }
        let size =
            (1...same.count).first { size in
                same.count.isMultiple(of: size)
                    && same.indices.allSatisfy { same[$0] == same[$0 % size] }
            } ?? same.count
        if isNext(Array(same.prefix(size)), at: run.upperBound) {
            return isSlip(of: size, run)
        }
        return startsOver(run, keys: keys)
    }

    // ADR 0019 D17
    private func isBrokenSentence(_ keys: [String], closing last: String) -> Bool {
        let isWhole =
            keys.count == 2 && ["in", "on"].contains(keys[1])
            && ["'m", "'re", "'s"].contains(where: keys[0].hasSuffix)
        return hanging.contains(keys[keys.count - 1]) && !isWhole
            && !shortQuestions.contains(keys) && !(keys.last == "you" && last.last == "?")
    }

    // ADR 0019 D17
    private func isSlip(of size: Int, _ run: Range<Int>) -> Bool {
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
    private func startsOver(_ run: Range<Int>, keys: [String]) -> Bool {
        let (first, next) = (words[run.lowerBound], words[run.upperBound])
        if keys.count == 1 {
            return isSwap(first, next, in: swaps)
                || (keys[0].count > 1 && !isSmall(keys[0]) && key(next) != keys[0]
                    && key(next).hasPrefix(keys[0]))
        }
        if keys.count <= 3, isSmall(keys[0]) || openers.contains(opened(first)),
            breaksOff(keys, before: run.upperBound)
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
    private func breaksOff(_ keys: [String], before next: Int) -> Bool {
        let ahead = words[next...].prefix(keys.count).map(key)
        guard ahead.count == keys.count, let part = keys.last, let whole = ahead.last else {
            return false
        }
        return ahead.dropLast() == keys.dropLast() && part.count > 1 && !small.contains(part)
            && whole != part && whole.hasPrefix(part)
    }

    private func isNext(_ said: [String], at index: Int) -> Bool {
        words[index...].prefix(said.count).map(opened) == said
    }

    private func isName(_ index: Int) -> Bool {
        words[index].first?.isUppercase == true && index > words.startIndex
            && !endsSentence(words[index - 1]) && !firstPerson.contains(key(words[index]))
    }
}

private func isSwap(_ said: String, _ next: String, in sets: [Set<String>]) -> Bool {
    sets.contains { $0.contains(key(said)) && $0.contains(key(next)) }
}

private func isSmall(_ key: String) -> Bool {
    small.contains(key) || small.contains(opened(key)) || fillers.contains(key)
        || key == "let's"
}

private func says(_ keys: [String], _ phrases: Set<[String]>) -> Bool {
    keys.indices.contains { index in phrases.contains { keys[index...].starts(with: $0) } }
}

private func endsSentence(_ word: String) -> Bool {
    guard let last = word.last, ".?!".contains(last) else { return false }
    return !(last == "." && shortened.contains(key(word)))
}

private func closes(_ word: String) -> Bool {
    word.last.map { ",.;:?!".contains($0) } ?? false
}

private func key(_ word: String) -> String {
    let plain = word.replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
    let edge = { (character: Character) in !character.isLetter && !character.isNumber }
    guard let first = plain.firstIndex(where: { !edge($0) }),
        let last = plain.lastIndex(where: { !edge($0) })
    else { return "" }
    return String(plain[first...last])
}

private func opened(_ word: String) -> String {
    var plain = key(word)
    if let end = contractions.first(where: { plain.hasSuffix($0) && plain.count > $0.count }) {
        plain.removeLast(end.count)
    }
    return stems[plain] ?? plain
}

// ADR 0019 D16
private enum Kind {
    case number
    case day
    case month

    init?(_ word: String) {
        let plain = key(word)
        guard let first = plain.first else { return nil }
        let parts = plain.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        var single = plain[...]
        while single.last == "s" { single.removeLast() }
        if first.isNumber || parts.allSatisfy(numbers.contains) {
            self = .number
        } else if days.contains(plain) || days.contains(String(single)) {
            self = .day
        } else if months.contains(plain) {
            self = .month
        } else {
            return nil
        }
    }
}

private let erasing = phrases(
    """
    scratch that|strike that|delete that|forget that|ignore that|never mind|nevermind|\
    let me rephrase|let me rephrase that|rephrase that|let me say that again|\
    let me start over|let's start over|start over|start again|starting over|\
    let me try again|let me try that again|let's try that again|\
    let's try that from the beginning|scratch it|delete it|correct that
    """)
private let firm = phrases(
    """
    no|nope|nah|sorry|sari|i mean|i meant|or rather|oops|whoops|correction|my bad|\
    my mistake|excuse me|pardon|wait
    """)
private let soft = phrases(
    """
    weight|waite|actually|rather|instead|make it|make that|make them|pardon me|apologies|\
    hold on|hang on|or|well|know|let's say|let's make it|let's make that|let's do|\
    let's go with|how about|what about|change that to|change it to|should i say|\
    to be exact|to be precise|let me
    """)
private let swapping = phrases(
    "sorry|sari|or rather|no wait|wait no|correction|oops|whoops|make that")
private let cues = erasing.union(firm).union(soft).union(fillers.map { [$0] })
private let inside = erasing.union(firm).union([["actually"]])
private let answers = set("no nope nah")
private let weight = set("seriously really honestly literally truly")
private let repeating = phrases("i repeat|and i repeat|i say again")
private let opening = set("so and but because then")

private let fillers = set("oh um uh er err ere eh ah ur erm uhm hmm mm")
private let sounds = set("a u um uh er ah hm mm hmm eh am al oh uhm erm")
private let small = SmallWords.all
private let articles = set(
    "a an the my your his her our their this that these those some any")
private let pronouns = set("i we you he she they it")
private let prepositions = set(
    """
    in on at to for from by with of into onto about behind under over near between before \
    after around
    """)
private let helpers = set(
    "is are was were do does did have has had can could will would should may might must")
private let openers = set(
    "what which who whom whose when where why how if whether because once")
private let swaps = [articles, pronouns, prepositions, helpers, openers]
private let slots = articles.union(prepositions)
private let breaking = set(
    "a an the my your our their his her and or but because if than")
private let hanging = breaking.union(helpers).union(
    set(
        """
        in on at to for from by with of into onto about i we he she they you that as so not \
        very really just gonna wanna be been being am i'm we're he's she's they're it's \
        that's there's
        """))
private let leaning = set(
    "it its they them he him she her that this those these there one ones")
private let numbers = set(
    """
    zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen \
    fifteen sixteen seventeen eighteen nineteen twenty thirty forty fifty sixty seventy \
    eighty ninety hundred thousand million billion half quarter dozen first second third \
    fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth \
    fifteenth sixteenth seventeenth eighteenth nineteenth twentieth thirtieth oh
    """)
private let days = set(
    """
    monday tuesday wednesday thursday friday saturday sunday today tomorrow tonight \
    yesterday noon midnight
    """)
private let months = set(
    """
    january february march april may june july august september october november december
    """)
private let shortQuestions = phrases(
    "why not|where to|what for|how so|who with|what about")
private let shortened = set("mr mrs ms dr prof st a.m p.m am pm vs etc e.g i.e no")
private let firstPerson = set("i i'm i'll i've i'd")
private let contractions = ["n't", "'s", "'re", "'ve", "'ll", "'d", "'m"]
private let stems = [
    "has": "have", "had": "have", "is": "be", "are": "be", "was": "be", "were": "be",
    "am": "be", "does": "do", "did": "do", "an": "a", "these": "this", "those": "that",
]

private func set(_ words: String) -> Set<String> {
    Set(words.split(separator: " ").map(String.init))
}

private func phrases(_ list: String) -> Set<[String]> {
    Set(list.split(separator: "|").map { $0.split(separator: " ").map(String.init) })
}
