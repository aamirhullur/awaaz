import AwaazCore
import Foundation

// ADR 0011 D276
nonisolated struct PreviewText: Equatable {
    // ADR 0011 D277
    struct Word: Equatable {
        var text: String
        var isVolatile: Bool
        var firmStart: Date?
        var arriveStart: Date?
        var appearStart: Date?
        var leaveStart: Date?

        var bare: Substring {
            text.drop(while: \.isWhitespace)
        }
    }

    private(set) var words: [Word] = []
    private(set) var leaving: [Word] = []
    private(set) var leavingEnds = Date.distantPast
    private var base: [Word]?
    private var isSettling = false
    // ADR 0011 D444
    private var firm = Firm()

    private struct Firm: Equatable {
        var text = ""
        var words = 0
        var end = 0
    }

    var isEmpty: Bool {
        words.isEmpty && leaving.isEmpty
    }

    func visible(at now: Date) -> [Word] {
        now < leavingEnds ? leaving : words
    }

    mutating func reset() {
        self = PreviewText()
    }

    // ADR 0011 D278
    mutating func show(
        committed: String, volatile: String, at now: Date, firm: Brand.Motion.WordMotion,
        arrive: Brand.Motion.WordMotion
    ) {
        let separator =
            committed.isEmpty || volatile.isEmpty || committed.last?.isWhitespace == true
                || volatile.first?.isWhitespace == true
            ? "" : " "
        let kept = self.kept(for: committed)
        let fresh = committed.utf8.index(committed.startIndex, offsetBy: kept.end)
        let firmTokens = Self.tokenize(committed[fresh...], opens: kept.words == 0)
        let committedCount = kept.words + firmTokens.count
        let incoming =
            volatile.isEmpty
            ? firmTokens
            : Self.tokenize(
                (String(committed[fresh...]) + separator + volatile)[...], opens: kept.words == 0)
        var firming = 0
        var arriving = 0
        let changed = incoming.enumerated().map { place, text in
            let index = kept.words + place
            let isVolatile = index >= committedCount
            guard words.indices.contains(index) else {
                let start = now.addingTimeInterval(Double(arriving) * arrive.stagger)
                arriving += 1
                return Word(text: text, isVolatile: isVolatile, arriveStart: start)
            }
            guard words[index].bare == text.drop(while: \.isWhitespace) else {
                return Word(
                    text: text, isVolatile: isVolatile, arriveStart: words[index].arriveStart)
            }
            var word = words[index]
            word.text = text
            if word.isVolatile, !isVolatile {
                word.firmStart = now.addingTimeInterval(Double(firming) * firm.stagger)
                firming += 1
            }
            word.isVolatile = isVolatile
            return word
        }
        words.replaceSubrange(kept.words..., with: changed)
        let lead = kept.words == 0 ? committed.prefix(while: \.isWhitespace).utf8.count : 0
        self.firm = Firm(
            text: committed, words: committedCount,
            end: firmTokens.reduce(kept.end + lead) { $0 + $1.utf8.count })
    }

    // ADR 0011 D444
    private func kept(for committed: String) -> (words: Int, end: Int) {
        let shared = committed.sharedStart(with: firm.text)
        var kept = (words: firm.words, end: firm.end)
        var spare = 1
        while kept.words > 0, kept.end >= shared || spare > 0 {
            if kept.end < shared { spare -= 1 }
            kept.words -= 1
            kept.end -= words[kept.words].text.utf8.count
        }
        return kept.words > 0 ? kept : (0, 0)
    }

    mutating func firmAll(at now: Date, firm: Brand.Motion.WordMotion) {
        var firming = 0
        for index in words.indices where words[index].isVolatile {
            words[index].isVolatile = false
            words[index].firmStart = now.addingTimeInterval(Double(firming) * firm.stagger)
            firming += 1
        }
    }

    // ADR 0011 D279
    mutating func write(
        _ text: String, isFinal: Bool, at now: Date, out: Brand.Motion.WordMotion,
        in arrival: Brand.Motion.WordMotion
    ) {
        firm = Firm()
        let base = self.base ?? words
        self.base = base
        let target = Self.tokenize(text)
        if !isSettling {
            guard let diverges = Self.divergence(of: target, from: base, isFinal: isFinal) else {
                return
            }
            isSettling = true
            leaving = base.enumerated().map { index, word in
                var word = word
                if index >= diverges {
                    word.leaveStart = now.addingTimeInterval(
                        Double(index - diverges) * out.stagger)
                }
                return word
            }
            let departing = base.count - diverges
            leavingEnds =
                departing > 0
                ? now.addingTimeInterval(Double(departing - 1) * out.stagger + out.duration)
                : now
            words = Array(base.prefix(diverges))
        }
        append(target, at: now, in: arrival)
    }

    private mutating func append(
        _ target: [String], at now: Date, in arrival: Brand.Motion.WordMotion
    ) {
        var previous = words.last?.appearStart ?? .distantPast
        for (index, text) in target.enumerated() {
            if words.indices.contains(index) {
                words[index].text = text
                continue
            }
            let start = max(now, leavingEnds, previous.addingTimeInterval(arrival.stagger))
            words.append(Word(text: text, isVolatile: false, appearStart: start))
            previous = start
        }
        if words.count > target.count {
            words.removeLast(words.count - target.count)
        }
    }

    func settlesAt(firm: Brand.Motion.WordMotion, in arrival: Brand.Motion.WordMotion) -> Date {
        words.reduce(leavingEnds) { latest, word in
            let firmed = word.firmStart?.addingTimeInterval(firm.duration) ?? .distantPast
            let appeared = word.appearStart?.addingTimeInterval(arrival.duration) ?? .distantPast
            return max(latest, firmed, appeared)
        }
    }

    // ADR 0011 D280
    static func divergence(of target: [String], from base: [Word], isFinal: Bool) -> Int? {
        for (index, text) in target.enumerated() {
            let bare = text.drop(while: \.isWhitespace)
            guard base.indices.contains(index) else { return index }
            let expected = base[index].bare
            if bare == expected { continue }
            let isLast = index == target.count - 1
            if !isFinal, isLast, expected.hasPrefix(bare) { continue }
            return index
        }
        return isFinal && base.count > target.count ? target.count : nil
    }

    static func tokenize(_ text: String) -> [String] {
        tokenize(text[...], opens: true)
    }

    private static func tokenize(_ text: Substring, opens: Bool) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inWord = false
        for character in opens ? text.drop(while: \.isWhitespace) : text {
            if character.isWhitespace {
                if inWord {
                    tokens.append(current)
                    current = ""
                    inWord = false
                }
                current.append(character)
            } else {
                inWord = true
                current.append(character)
            }
        }
        if inWord {
            tokens.append(current)
        }
        return tokens
    }
}
