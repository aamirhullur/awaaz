import Foundation
import Testing

@testable import AwaazCuts

// ADR 0019 D3
struct RegexSplitting {
    private let pattern =
        #/'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+/#
        .matchingSemantics(.unicodeScalar)

    func pieces(of text: Substring) -> [Substring] {
        text.matches(of: pattern).map { text[$0.range] }
    }

    func encode(_ word: String, spaced: Bool, with tokenizer: CutTokenizer) -> [Int32] {
        var rest = Substring((spaced ? " " : "") + word.precomposedStringWithCanonicalMapping)
        var ids: [Int32] = []
        func encodeText(_ text: Substring) {
            for piece in pieces(of: text) { tokenizer.encodePiece(piece, into: &ids) }
        }
        while !rest.isEmpty {
            var best: (range: Range<Substring.Index>, id: Int32)?
            for (content, id) in tokenizer.addedTokens {
                guard let range = rest.range(of: content) else { continue }
                if best.map({ range.lowerBound < $0.range.lowerBound }) ?? true {
                    best = (range, id)
                }
            }
            guard let match = best else {
                encodeText(rest)
                break
            }
            encodeText(rest[..<match.range.lowerBound])
            ids.append(match.id)
            rest = rest[match.range.upperBound...]
        }
        return ids
    }
}

struct OddTexts: RandomNumberGenerator {
    private var state: UInt64
    private let parts: [String]

    init(seed: UInt64, added: [String]) {
        state = seed
        parts =
            Self.common + Self.odd + added.filter { !$0.contains("unused") }
            + ["[unused0]", "[unused12]"]
    }

    private static let common = [
        "a", "Z", "plan", "the", "s", "t", "re", "ve", "ll", "d", "m", "7", "2026", "'", ".", ",",
        "-", "?", " ",
    ]

    private static let odd = [
        "'s", "'t", "'re", "'ve", "'m", "'ll", "'d", "'S", "\u{2019}s", "''", "\"", "...",
        "caf\u{E9}", "cafe\u{301}", "\u{F1}", "\u{DF}", "\u{130}", "\u{1C5}", "\u{2B0}",
        "\u{301}", "\u{338}", "\u{327}\u{301}", "\u{20E3}", "\u{FE0F}", "\u{200D}", "\u{200B}",
        "\u{AD}", "\u{FEFF}", "\u{0}", "\u{1C}", "\u{7F}",
        "\u{43F}\u{43B}\u{430}\u{43D}", "\u{3C0}\u{3BB}", "\u{6771}\u{4EAC}", "\u{306F}\u{3099}",
        "\u{1112}\u{1161}\u{11AB}", "\u{D55C}", "\u{5E9}\u{5B8}\u{5DC}", "\u{633}\u{644}\u{627}",
        "\u{915}\u{94D}\u{937}\u{93F}", "\u{E01}\u{E33}", "\u{212A}", "\u{212B}", "\u{10400}",
        "\u{663}", "\u{969}", "\u{BD}", "\u{2167}", "\u{B2}", "\u{1D7D8}",
        "\u{1F600}", "\u{1F44D}\u{1F3FD}", "\u{1F469}\u{200D}\u{1F4BB}", "\u{1F1EF}\u{1F1F5}",
        "1\u{FE0F}\u{20E3}", "\u{20AC}", "\u{A9}", "\u{E000}", "\u{378}",
        "  ", "   ", "\t", "\n", "\r", "\r\n", "\r\n\r\n", "\u{B}", "\u{85}", "\u{A0}",
        "\u{2003}", "\u{2028}", "\u{202F}", "\u{3000}", "\u{1680}",
        "[", "]", "<", ">", "|", "|||", "<|", "[MASK", "MASK]", "[[MASK]]", "[mask]",
        "[MASK]\u{301}", "\u{226E}|padding|>", "\u{FF3B}MASK]", "[M\u{200B}ASK]",
    ]

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func text() -> String {
        var text = ""
        for _ in 0..<Int.random(in: 1...8, using: &self) {
            let index = Int(next() % UInt64(parts.count))
            text += parts[index]
        }
        return text
    }
}

// ADR 0019 D3
@Suite struct CutSplittingTests {
    private let regex = RegexSplitting()

    private func ranges(_ pieces: [Substring]) -> [Range<String.Index>] {
        pieces.map { $0.startIndex..<$0.endIndex }
    }

    @Test func randomTextsGetTheIDsTheRegexGave() throws {
        let tokenizer = try Fixture.tokenizer()
        var texts = OddTexts(seed: 19, added: tokenizer.addedTokens.map(\.content))
        var withAdded = 0
        for _ in 0..<10_000 {
            let text = texts.text()
            #expect(
                ranges(CutTokenizer.pieces(of: text[...])) == ranges(regex.pieces(of: text[...])),
                "\(text.debugDescription)")
            for spaced in [true, false] {
                let expected = regex.encode(text, spaced: spaced, with: tokenizer)
                #expect(
                    tokenizer.encode(text, spaced: spaced) == expected, "\(text.debugDescription)")
                if tokenizer.addedTokens.contains(where: { expected.contains($0.id) }) {
                    withAdded += 1
                }
            }
        }
        #expect(withAdded > 500)
    }

    @Test func everyAssignedCharacterIsSplitAsTheRegexSplitsIt() {
        let scalars = (0...UInt32(0x10FFFF)).compactMap { Unicode.Scalar($0) }.filter {
            let category = $0.properties.generalCategory
            return category != .unassigned && category != .privateUse
        }
        var text = ""
        func check() {
            #expect(
                ranges(CutTokenizer.pieces(of: text[...])) == ranges(regex.pieces(of: text[...])))
        }
        var seen = 0
        for scalar in scalars {
            seen += 1
            text += "a\(scalar) 1\(scalar) .\(scalar) \(scalar)"
            if seen.isMultiple(of: 500) {
                check()
                text = ""
            }
        }
        check()
        #expect(seen > 100_000)
    }

    @Test(
        arguments: [
            ("", []), ("'", ["'"]), (" ", [" "]), ("   ", ["   "]), ("  a", [" ", " a"]),
            ("\t\ta", ["\t", "\t", "a"]), ("\ta", ["\t", "a"]), (" 's", [" '", "s"]),
            ("it's", ["it", "'s"]), ("'start", ["'s", "tart"]), ("'rex", ["'re", "x"]),
            ("'r", ["'", "r"]), ("a1.b", ["a", "1", ".", "b"]), ("\r\n", ["\r\n"]),
        ] as [(String, [String])])
    func edgesSplitAsTheRegexSplitsThem(text: String, expected: [String]) {
        #expect(CutTokenizer.pieces(of: text[...]).map(String.init) == expected)
        #expect(regex.pieces(of: text[...]).map(String.init) == expected)
    }
}
