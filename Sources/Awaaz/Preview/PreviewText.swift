import Foundation

/// The words in the preview panel and when each one's color or opacity began to change, so the
/// view draws textFirm and textSettle from a clock. One list of words, one attributed text, so
/// wrapping never depends on the animation.
nonisolated struct PreviewText: Equatable {
    /// One word with the whitespace before it, so joining the words restores the text.
    struct Word: Equatable {
        var text: String
        /// The recogniser may still change it; drawn in volatileText.
        var isVolatile: Bool
        /// When it began to firm from volatileText to textPrimary; nil when it never changes.
        var firmStart: Date?
        /// When it began to fade in as the recogniser added it (textArrive); nil when it was
        /// simply there.
        var arriveStart: Date?
        /// When it began to fade in; nil when it was simply there.
        var appearStart: Date?
        /// When it began to fade out; only words in `leaving` have one.
        var leaveStart: Date?

        /// The word without its leading whitespace, what diffs compare.
        var bare: Substring {
            text.drop(while: \.isWhitespace)
        }
    }

    /// The words the block settles on.
    private(set) var words: [Word] = []
    /// The words drawn instead of `words` until `leavingEnds`: the transcript fading out.
    private(set) var leaving: [Word] = []
    /// When the last leaving word has gone.
    private(set) var leavingEnds = Date.distantPast
    /// The transcript the writer's text is compared against, once writing began.
    private var base: [Word]?
    /// Whether the writer's text diverged from the transcript and the settle began.
    private var isSettling = false

    /// Whether there is nothing to draw.
    var isEmpty: Bool {
        words.isEmpty && leaving.isEmpty
    }

    /// The words to lay out at `now`.
    func visible(at now: Date) -> [Word] {
        now < leavingEnds ? leaving : words
    }

    /// Everything back to empty for the next take.
    mutating func reset() {
        self = PreviewText()
    }

    /// Shows the recogniser's text. Words that stay keep their state; a word that moves from
    /// volatile to committed firms, one after another from the left. Words past the end fade in,
    /// one after another from the left; a word that changes in place, as a volatile tail grows,
    /// keeps its fade rather than starting it again.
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

    /// Release: every word still volatile firms, one after another from the left.
    mutating func firmAll(at now: Date, firm: Brand.Motion.WordMotion) {
        var firming = 0
        for index in words.indices where words[index].isVolatile {
            words[index].isVolatile = false
            words[index].firmStart = now.addingTimeInterval(Double(firming) * firm.stagger)
            firming += 1
        }
    }

    /// Shows the writer's text so far. While it only repeats the transcript nothing moves; from
    /// the first word that differs, the transcript leaves word by word and the written words
    /// arrive word by word as they land. `isFinal` marks the whole text, so a last word that is
    /// only a prefix of the transcript's, or a transcript longer than the text, counts as
    /// different.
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

    /// Brings `words` to `target`: words already there take the target's text, the rest arrive
    /// one after another once the leaving words have gone.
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

    /// Replaces whatever is shown with `text` through the same settle, as the writer timeout
    /// does with the shaped transcript.
    mutating func replace(
        with text: String, at now: Date, out: Brand.Motion.WordMotion,
        in arrival: Brand.Motion.WordMotion
    ) {
        base = visible(at: now).map { word in
            var word = word
            word.leaveStart = nil
            return word
        }
        isSettling = false
        write(text, isFinal: true, at: now, out: out, in: arrival)
    }

    /// The last moment any word is still changing, so the view knows how long to animate.
    func settlesAt(firm: Brand.Motion.WordMotion, in arrival: Brand.Motion.WordMotion) -> Date {
        words.reduce(leavingEnds) { latest, word in
            let firmed = word.firmStart?.addingTimeInterval(firm.duration) ?? .distantPast
            let appeared = word.appearStart?.addingTimeInterval(arrival.duration) ?? .distantPast
            return max(latest, firmed, appeared)
        }
    }

    /// The index of the first word of `target` that is not the transcript's word at the same
    /// place, or nil while the target only repeats the transcript. Unless final, the target's last
    /// word may be a prefix of the transcript's, since a token can end mid-word.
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

    /// Splits text into words, each carrying the whitespace before it; whitespace before the
    /// first word is dropped.
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inWord = false
        for character in text.drop(while: \.isWhitespace) {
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
