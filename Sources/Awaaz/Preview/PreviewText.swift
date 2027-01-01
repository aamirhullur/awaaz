import Foundation

nonisolated struct PreviewMotions {
    let firm: Brand.Motion.WordMotion
    let arrive: Brand.Motion.WordMotion
    let settleOut: Brand.Motion.WordMotion
    let settleIn: Brand.Motion.WordMotion

    init(reduceMotion: Bool) {
        typealias Reduced = Brand.Motion.Reduced
        firm = reduceMotion ? Reduced.textFirm : Brand.Motion.textFirm
        arrive = reduceMotion ? Reduced.textArrive : Brand.Motion.textArrive
        settleOut = reduceMotion ? Reduced.textSettleOut : Brand.Motion.textSettleOut
        settleIn = reduceMotion ? Reduced.textSettleIn : Brand.Motion.textSettleIn
    }
}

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

        // ADR 0011 D426
        var holdsRightToLeft: Bool {
            text.unicodeScalars.contains {
                switch $0.value {
                case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF,
                    0x1E800...0x1EFFF:
                    true
                default: false
                }
            }
        }
    }

    private(set) var words: [Word] = []
    private(set) var leaving: [Word] = []
    private(set) var leavingEnds = Date.distantPast
    private var base: [Word]?
    private var isSettling = false

    var isEmpty: Bool {
        words.isEmpty && leaving.isEmpty
    }

    func isLeaving(at now: Date) -> Bool {
        now < leavingEnds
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
        let committedCount = Self.tokenize(committed).count
        let incoming = Self.tokenize(committed + separator + volatile)
        var firming = 0
        var arriving = 0
        words = incoming.enumerated().map { index, text in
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
        words = Array(words.prefix(target.count))
        for (index, text) in target.enumerated() {
            if words.indices.contains(index) {
                words[index].text = text
                continue
            }
            previous = max(now, leavingEnds, previous.addingTimeInterval(arrival.stagger))
            words.append(Word(text: text, isVolatile: false, appearStart: previous))
        }
    }

    // ADR 0011 D443
    func settlesAt(
        firm: Brand.Motion.WordMotion, arrive: Brand.Motion.WordMotion,
        in arrival: Brand.Motion.WordMotion
    ) -> Date {
        words.reduce(leavingEnds) { latest, word in
            let firmed = word.firmStart?.addingTimeInterval(firm.duration) ?? .distantPast
            let appeared = word.appearStart?.addingTimeInterval(arrival.duration) ?? .distantPast
            let arrived = word.arriveStart?.addingTimeInterval(arrive.duration) ?? .distantPast
            return max(latest, firmed, appeared, arrived)
        }
    }

    // ADR 0011 D280
    static func divergence(of target: [String], from base: [Word], isFinal: Bool) -> Int? {
        for (index, text) in target.enumerated() {
            let bare = text.drop(while: \.isWhitespace)
            guard base.indices.contains(index) else { return index }
            let mayGrow = !isFinal && index == target.count - 1
            let expected = base[index].bare
            guard bare == expected || mayGrow && expected.hasPrefix(bare) else { return index }
        }
        return isFinal && base.count > target.count ? target.count : nil
    }

    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var inWord = false
        for character in text.drop(while: \.isWhitespace) {
            if tokens.isEmpty || inWord && character.isWhitespace { tokens.append("") }
            tokens[tokens.count - 1].append(character)
            inWord = !character.isWhitespace
        }
        return inWord ? tokens : Array(tokens.dropLast())
    }
}
