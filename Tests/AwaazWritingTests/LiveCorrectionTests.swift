import AwaazCore
import Testing

@testable import AwaazWriting

// ADR 0008 D159
@Suite struct LiveCorrectionTests {
    static let words = [
        "Q7 Desk", "Aetme", "cvix", "Claude", "ChatQRX", "FLAYT.md", "Tidefield", "worktree",
        "Kelvin", "Claude Code", "Beamdock", "Qorra", "Arvia", "fivetrox", "Zelandre",
        "Brin, Tolva", "Mirovane-Kest", "tavel moor", "Ondr\u{E9}l",
    ]
    static let matchers = [
        DictionaryMatcher(words: words),
        DictionaryMatcher(
            words: words,
            replacements: [
                Replacement(spoken: "send it off now", written: "Sendoff"),
                Replacement(spoken: "ayvon", written: "Evonne"),
            ],
            screen: ScreenWords(
                text: "ask Quillan about Dovrek, then Quillan and Dovrek wrote to Quillan")),
        DictionaryMatcher(words: []),
    ]

    @Test("a take heard word by word reads as the whole text corrected", arguments: 0..<18)
    func growsAsTheWhole(seed: Int) {
        let matcher = Self.matchers[seed % 6 == 5 ? 2 : seed % 2]
        var take = GrowingTake(seed: UInt64(seed))
        var live = LiveCorrection(matcher: matcher)
        for _ in 0..<70 {
            let text = take.next()
            let whole = matcher.correct(text)
            #expect(Array(live.correct(text).utf8) == Array(whole.utf8), "heard: \(text)")
        }
    }

    @Test func aTextThatHasNothingInCommonStartsOver() {
        let matcher = Self.matchers[0]
        var live = LiveCorrection(matcher: matcher)
        let long = String(repeating: "we asked Etme for a work tree today. ", count: 6)
        for text in [long, "", "see vix", long + long, "Beamdck " + long, long] {
            #expect(live.correct(text) == matcher.correct(text))
        }
    }

    @Test func wordsLongSaidAreSettled() {
        var live = LiveCorrection(matcher: Self.matchers[0])
        var text = ""
        for _ in 0..<40 {
            text += "we asked Etme for a tide field "
            _ = live.correct(text)
            #expect(text.utf8.count - (live.cuts.last?.start ?? 0) < 120)
        }
    }
}

struct GrowingTake {
    static let said = [
        "the", "plan", "for", "next", "week", "is", "to", "send", "it", "off", "now", "and", "we",
        "can", "see", "vix", "work", "tree", "tide", "field", "claude", "code", "etme", "Etme's",
        "Aetme", "aetme's", "beamdck", "beam", "dock", "chat", "QRX", "chat-qrx", "K7", "Q7",
        "desk", "5trox", "5", "trox", "1250", "3.5", "42", "2nd", "10:30", "R", "V", "A", "R V A",
        "R.V.A.", "RVA", "RVA-2", "RVA-based", "I", "flit.md", "flat.md", "float.md", "see/vix",
        "Brin,", "Tolva", "mirovane", "kest", "tavel", "moor", "Tavel", "ayvon", "Ondrel",
        "Ondre\u{301}l", "Ondr\u{E9}l", "caf\u{E9}", "na\u{EF}ve", "Zelandra", "zeelander",
        "kwillan",
        "Quillen", "dovrik", "Dovreck", "don't", "let's", "people's", "'round", "rock 'n'",
        "Kelvin", "kelven", "corra", "(quora)", "\"Claude", "code\"", "\u{1F600}", "a.b.c.d",
        "well-known", "e-t-m-e", "\u{4F60}\u{597D}",
    ]
    static let marks = [
        " ", " ", " ", " ", " ", " ", ", ", ". ", "? ", "\n", "  ", "-", ".", " - ",
    ]

    private var state: UInt64
    private var parts: [String] = []

    init(seed: UInt64) {
        state = seed &* 7_919 &+ 17
    }

    private mutating func pick(_ count: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(count))
    }

    mutating func next() -> String {
        for _ in 0...pick(3) {
            parts.append(Self.said[pick(Self.said.count)] + Self.marks[pick(Self.marks.count)])
        }
        switch pick(12) {
        case 0:
            let place = max(0, parts.count - 1 - pick(30))
            parts[place] = Self.said[pick(Self.said.count)] + Self.marks[pick(Self.marks.count)]
        case 1: parts.removeLast(min(parts.count, pick(12)))
        case 2: return String(parts.joined().dropLast(pick(4)))
        default: break
        }
        return parts.joined()
    }
}
