import AppKit
import Testing

@testable import Awaaz

@Suite struct LastTakeSummaryTests {
    // ADR 0013 D232
    static func firstLine(_ text: String, _ characters: Int) -> String {
        LastTakeSummary.firstLine(of: text, room: CGFloat(characters)) { CGFloat($0.count) }
    }

    @Test func theHeaderNamesTheTimeAndTheApp() {
        let summary = LastTakeSummary(time: "09:38", app: "Mail", text: "Thanks.")
        #expect(summary.header == "Last take, 09:38 in Mail")
    }

    @Test(arguments: [nil, ""])
    func anUnknownAppLeavesItOut(app: String?) {
        #expect(
            LastTakeSummary(time: "9:38 AM", app: app, text: "Hi.").header == "Last take, 9:38 AM")
    }

    @Test func aShortTakeShowsWhole() {
        let text = "Can you send the invoice to Priya by Friday?"
        #expect(Self.firstLine(text, 60) == text)
    }

    @Test func aLineThatJustFitsIsNotCut() {
        let text = String(repeating: "a", count: 60)
        #expect(Self.firstLine(text, 60) == text)
    }

    @Test func aLongTakeIsCutAtAWordWithThreePeriods() {
        let text =
            "Can you send the invoice to Priya by Friday and copy me on it? Thanks, and see you then."
        let line = Self.firstLine(text, 60)
        #expect(line == "Can you send the invoice to Priya by Friday and copy me...")
        #expect(line.count <= 60)
    }

    @Test func theCutIsAsWideAsTheMenuAllows() {
        let text = "Okay, so I am testing using my AirPods right now. Um, check the output."
        let line = Self.firstLine(text, 42)
        #expect(line == "Okay, so I am testing using my AirPods...")
        #expect(line.count <= 42)
    }

    @Test func punctuationBeforeTheCutIsDropped() {
        let text = "Can we do Thursday instead? I have the doctor on Wednesday."
        #expect(
            Self.firstLine(text, 30)
                == "Can we do Thursday instead...")
    }

    @Test func aFirstWordTooWideIsCutByCharacter() {
        let text = "Antidisestablishmentarianism again"
        let line = Self.firstLine(text, 12)
        #expect(line == "Antidises...")
        #expect(line.count <= 12)
    }

    @Test func onlyTheFirstLineWithWordsIsShown() {
        let text = "\n  Dear Priya,  \nThe invoice is attached."
        #expect(Self.firstLine(text, 60) == "Dear Priya,")
    }

    @Test func theMenuMeasureCutsALongLine() {
        let text = String(repeating: "word ", count: 40)
        let line = LastTakeSummary.firstLine(of: text)
        #expect(line.hasSuffix("..."))
        #expect(LastTakeSummary.menuWidth(line) <= Brand.MenuBar.takeLineWidth)
        #expect(line.count < text.count)
    }

    @Test func aRowGivesItsTimeAppAndText() {
        let row = HistoryRowTests.row(finalText: "Pushing the fix now.", appName: "Slack")
        let summary = LastTakeSummary(row)
        #expect(summary.header == "Last take, \(row.time) in Slack")
        #expect(summary.firstLine == "Pushing the fix now.")
    }

    // ADR 0010 D108
    @Test(arguments: MadeText.allCases)
    func theLineIsTheOneTheWholeSearchGives(kind: MadeText) {
        for seed in 0..<40 {
            let text = kind.text(seed: seed, pieces: 1 + seed * 2)
            #expect(
                LastTakeSummary.firstLine(of: text)
                    == WholeSearch.firstLine(
                        of: text, room: Brand.MenuBar.takeLineWidth,
                        width: LastTakeSummary.menuWidth),
                "\(kind) \(seed)")
            for room in [0, 1, 4, 12, 30, 60] {
                #expect(
                    Self.firstLine(text, room)
                        == WholeSearch.firstLine(of: text, room: CGFloat(room)) {
                            CGFloat($0.count)
                        }, "\(kind) \(seed) in \(room)")
            }
        }
    }

    @Test(arguments: oddTexts)
    func oddTextGivesTheLineTheWholeSearchGives(text: String) {
        #expect(
            LastTakeSummary.firstLine(of: text)
                == WholeSearch.firstLine(
                    of: text, room: Brand.MenuBar.takeLineWidth, width: LastTakeSummary.menuWidth))
    }

    @Test(arguments: longTexts)
    func aLongTakeIsMeasuredOnlyAtItsStart(text: String) {
        var measured: [Int] = []
        let line = LastTakeSummary.firstLine(of: text) {
            measured.append($0.count)
            return LastTakeSummary.menuWidth($0)
        }
        #expect(line.hasSuffix("..."))
        #expect(measured.count < 150)
        #expect(measured.allSatisfy { $0 < 250 })
    }

    nonisolated private static func many(_ text: String, _ count: Int) -> String {
        String(repeating: text, count: count)
    }

    nonisolated private static let oddTexts: [String] = {
        let dashes = many("-", 500)
        let spaces = many(" ", 500)
        let blanks = many("\u{200B}", 300)
        return [
            "", " ", "\n", " \n\t\n ", "a", "...", "\r\nHi", " \u{301}a b", dashes,
            "say hello\(dashes) world", "hello\(dashes)x world", "a\n\(dashes)",
            "a\(spaces)b", "\(spaces)a", "a\(spaces)", "\(spaces)\n\(spaces)a b\n",
            "\(blanks)a b",
        ]
    }()

    nonisolated private static let longTexts: [String] = [
        many("careful words ", 3000), many("a", 6000), many("\u{8349}", 6000),
        "\n\n\(many("b ", 6000))",
    ]
}

// ADR 0010 D108
enum WholeSearch {
    static func firstLine(
        of text: String, room: CGFloat, width: (String) -> CGFloat
    ) -> String {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard width(line) > room else { return line }
        var words = line.split(separator: " ").map(String.init)
        while words.count > 1 {
            words.removeLast()
            let cut = trimmed(words.joined(separator: " ")) + "..."
            if width(cut) <= room { return cut }
        }
        var cut = words.first ?? ""
        while !cut.isEmpty {
            cut.removeLast()
            if width(trimmed(cut) + "...") <= room { return trimmed(cut) + "..." }
        }
        return "..."
    }

    private static func trimmed(_ cut: String) -> String {
        var cut = cut
        while let last = cut.last, last.isWhitespace || last.isPunctuation {
            cut.removeLast()
        }
        return cut
    }
}

enum MadeText: CaseIterable {
    case english, punctuated, marks, emoji, hebrew, arabic, arabicUnspaced, mixed, chinese
    case japanese, hindi, thai, tabs, spaces, zeroWidth, oneWord, lines

    func text(seed: Int, pieces: Int) -> String {
        var seeded = Seeded(state: UInt64(seed))
        var text = ""
        for _ in 0..<pieces {
            text += self.pieces.randomElement(using: &seeded) ?? ""
            text += gaps.randomElement(using: &seeded) ?? ""
        }
        return text
    }

    private var pieces: [String] {
        switch self {
        case .english, .tabs, .spaces, .lines:
            ["I", "will", "move", "the", "garden", "review", "to", "Friday.", "Well,", "(maybe)"]
        case .punctuated:
            ["-", "...", "?!", "(", ")", "yes,", "\"so\"", "&", "--", "Tea", "P.", "$5"]
        case .marks:
            ["e\u{301}", "\u{301}", "a\u{308}\u{323}", "n\u{303}o", "o\u{20DD}", "Z\u{335}"]
        case .emoji:
            [
                "\u{1F600}", "\u{1F469}\u{200D}\u{1F4BB}", "\u{1F1EB}\u{1F1F7}", "\u{1F1EB}",
                "\u{1F44D}\u{1F3FD}", "\u{2764}\u{FE0F}", "ok", "1\u{FE0F}\u{20E3}",
            ]
        case .hebrew:
            [
                "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "\u{5D2}\u{5DF},", "\u{5D0}\u{5B8}",
                "(\u{5DB}\u{5DF})",
            ]
        case .arabic, .arabicUnspaced:
            [
                "\u{645}\u{631}\u{62D}\u{628}\u{627}", "\u{644}\u{627}", "\u{643}",
                "\u{627}\u{644}\u{644}\u{647}", "\u{633}\u{644}\u{627}\u{645}\u{60C}",
                "\u{628}\u{64E}\u{64A}\u{652}\u{62A}", "\u{635}\u{644}\u{649}",
            ]
        case .mixed:
            [
                "plan", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "\u{645}\u{631}\u{62D}\u{628}\u{627}",
                "42,",
                "\u{8349}\u{539F}", "\u{202E}back\u{202C}", "\u{1F600}", "e\u{301}t\u{E9}",
            ]
        case .chinese:
            ["\u{8349}", "\u{539F}", "\u{4F1A}", "\u{8BAE}", "\u{FF0C}", "\u{3002}", "\u{3000}"]
        case .japanese:
            ["\u{304B}", "\u{3099}", "\u{30AB}", "\u{FF76}", "\u{FF9E}", "\u{4F1A}", "\u{3001}"]
        case .hindi:
            [
                "\u{915}\u{94D}\u{937}", "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947}", "\u{93F}",
                "\u{930}\u{94D}",
            ]
        case .thai: ["\u{E2A}\u{E27}\u{E31}\u{E2A}", "\u{E14}\u{E35}", "\u{E19}\u{E49}\u{E33}"]
        case .zeroWidth:
            ["\u{200B}", "\u{200D}", "\u{FEFF}", "\u{AD}", "\u{2060}", "\u{200F}", "at", "seven"]
        case .oneWord:
            ["https://", "example", ".com/", "f", "i", "ffi", "AV", "-", "_", "?q=", "%20", "T."]
        }
    }

    private var gaps: [String] {
        switch self {
        case .arabicUnspaced, .chinese, .japanese, .thai, .oneWord: [""]
        case .hindi, .zeroWidth, .marks, .emoji: ["", "", " "]
        case .tabs: [" ", "\t", "\t\t", " \t "]
        case .spaces: [" ", "  ", "          ", "\u{A0}", "\u{2003}"]
        case .lines: [" ", " ", " ", " ", " ", " ", "\n", " \n\n ", "\r\n", "\u{2028}"]
        case .english, .punctuated, .hebrew, .arabic, .mixed: [" "]
        }
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
