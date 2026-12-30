import AppKit
import Observation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D425
    @MainActor
    @Suite("Preview tail")
    struct PreviewTailTests {
        enum Speech: String, CaseIterable, Sendable, CustomTestStringConvertible {
            case english
            case shortWords
            case longWords
            case newLines
            case fromTheRight
            case turnsRightToLeft
            case turnsLeftToRight
            case mixed
            case noSpaces
            case picturesAndScripts
            case numbersThenRightToLeft
            case korean

            var testDescription: String { rawValue }
        }

        // ADR 0011 D429
        @Test func aTakeOfAnyLengthDraws() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    for count in [6000, 9000] {
                        let model = PreviewModel()
                        model.autoHides = false
                        model.phase = .listening
                        model.setTranscript(
                            committed: PreviewSpeech.said(.english, count), volatile: "")
                        model.isPresented = true
                        Offscreen.host(
                            PreviewView(model: model).padding(24),
                            size: .fixed(CGSize(width: Brand.Panel.cardWidth + 48, height: 260)),
                            appearance: .dark
                        ) { host in
                            Offscreen.draw(host)
                        }
                    }
                }
            }
        }

        // ADR 0011 D430
        @Test func aLongTakeDrawnWholeDoesNotCrash() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    let stage = BlockStage()
                    stage.text = PreviewSpeech.shown(.english, 9000)
                    Offscreen.host(
                        MisjudgedBlock(stage: stage), size: .fixed(PreviewPair.size),
                        appearance: .dark
                    ) { host in
                        Offscreen.draw(host)
                        precondition(stage.natural < 1000, "the first look is cut")
                        stage.text = PreviewSpeech.shown(.english, 9002)
                        RunLoop.main.run(until: Date())
                        host.layoutSubtreeIfNeeded()
                        Offscreen.draw(host)
                        precondition(stage.natural > 10_000, "a wrong guess draws every word")
                    }
                }
            }
        }

        // ADR 0011 D431
        @Test(arguments: Speech.allCases) func everyWordAddedBreaksWhereItWasExpected(
            _ speech: Speech
        ) {
            let stage = PreviewStage()
            Offscreen.host(
                PreviewPair(stage: stage), size: .fixed(PreviewPair.size), appearance: .dark
            ) { host in
                for count in 1...(Self.filmsAll ? 240 : 60) {
                    stage.show(PreviewSpeech.shown(speech, count), at: .now)
                    RunLoop.main.run(until: Date())
                    host.layoutSubtreeIfNeeded()
                    Offscreen.draw(host)
                    guard stage.tail.check.hasDiffered else { continue }
                    Issue.record("\(count) words broke elsewhere")
                    return
                }
            }
        }

        // ADR 0011 D430
        @Test func aBreakGuessedWrongNeverShows() throws {
            let stage = PreviewStage()
            try Offscreen.host(
                PreviewPair(stage: stage), size: .fixed(PreviewPair.size), appearance: .dark
            ) { host in
                var cuts: [Bool] = []
                for frame in PreviewSpeech.take(.english) {
                    stage.guessesWrong = cuts.count { $0 } == 2
                    stage.show(frame.text, at: frame.now)
                    let changed = try Self.changed(host, scale: 2)
                    #expect(changed.pixels == 0, "\(frame.name)")
                    cuts.append(stage.tail.dropped > 0)
                }
                #expect(cuts.count { $0 } == 3, "the third cut is the last one: \(cuts)")
                stage.show(PreviewText(), at: .now)
                stage.show(PreviewSpeech.shown(.english, 300), at: .now)
                #expect(stage.tail.dropped > 0, "the next take is cut again")
            }
        }

        // ADR 0011 D428
        @Test func theLabelHoldsTheWholeTake() throws {
            let text = PreviewSpeech.shown(.english, 600)
            var lines = PreviewLines()
            #expect(lines.tail(of: text.words, width: PreviewPair.size.width).dropped > 0)
            let block = PreviewTextBlock(
                text: text, isRunning: true, width: PreviewPair.size.width,
                height: PreviewTextBlock.maxHeight, onNaturalHeight: { _ in })
            let label = try block.inspect()
                .find { (try? $0.accessibilityLabel()) != nil }.accessibilityLabel().string()
            #expect(label == PreviewSpeech.said(.english, 600))
        }

        private static func changed(
            _ host: NSView, scale: Int
        ) throws -> (pixels: Int, inked: Bool) {
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            let image = try #require(
                Offscreen.draw(host, scale: scale)
                    .cgImage(forProposedRect: nil, context: nil, hints: nil))
            let half = image.height / 2
            func pixels(_ y: Int) throws -> Sheet.Pixels {
                let part = CGRect(x: 0, y: y, width: image.width, height: half)
                return Sheet.Pixels(try #require(image.cropping(to: part)))
            }
            let whole = try pixels(0)
            let tail = try pixels(half)
            let changed =
                whole.bytes == tail.bytes ? 0 : Sheet.difference(whole, tail).changed
            return (changed, hasInk(whole.bytes))
        }

        // ADR 0011 D427
        private static func hasInk(_ bytes: [UInt8]) -> Bool {
            var seen = [Bool](repeating: false, count: 256)
            var count = 0
            for byte in bytes where !seen[Int(byte)] {
                seen[Int(byte)] = true
                count += 1
                if count > 16 { return true }
            }
            return false
        }

        // ADR 0011 D427
        nonisolated static let filmsAll =
            ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"

        // ADR 0011 D427
        @Test(arguments: Speech.allCases, filmsAll ? [1, 2] : [2])
        func everyFrameIsTheWholeTextsLastLines(_ speech: Speech, scale: Int) throws {
            for calm in Self.filmsAll ? [false, true] : [speech == .mixed] {
                let stage = PreviewStage()
                try Offscreen.host(
                    PreviewPair(stage: stage).environment(\.displayScale, CGFloat(scale))
                        .environment(\._accessibilityReduceMotion, calm)
                        .environment(\._colorSchemeContrast, calm ? .increased : .standard),
                    size: .fixed(PreviewPair.size), appearance: calm ? .light : .dark
                ) { host in
                    var longest = 0
                    var drew: [Bool] = []
                    for frame in PreviewSpeech.take(speech) {
                        stage.show(frame.text, at: frame.now)
                        let changed = try Self.changed(host, scale: scale)
                        drew.append(changed.inked)
                        #expect(changed.pixels == 0, "\(frame.name)")
                        #expect(!stage.tail.check.hasDiffered, "\(frame.name) broke elsewhere")
                        longest = max(longest, stage.tail.dropped)
                    }
                    let inked = drew.count { $0 }
                    #expect(inked * 2 > drew.count, "\(inked) of \(drew.count) frames drew words")
                    #expect(longest > 0, "the take never grew past the lines that are kept")
                }
            }
        }
    }
}

// ADR 0011 D427
@MainActor
@Observable
private final class PreviewStage {
    private(set) var whole = PreviewStage.uncut([])
    private(set) var tail = PreviewStage.uncut([])
    private(set) var now = Date.distantPast
    @ObservationIgnored private var lines = PreviewLines()
    @ObservationIgnored private var leaving = PreviewLines()
    // ADR 0011 D430
    @ObservationIgnored var guessesWrong = false

    private static func uncut(_ words: [PreviewText.Word]) -> PreviewTail {
        PreviewTail(words: words, dropped: 0, starts: [], check: PreviewLineCheck())
    }

    func show(_ text: PreviewText, at now: Date) {
        let words = text.isLeaving(at: now) ? text.leaving : text.words
        self.now = now
        if text.leaving.isEmpty { leaving = lines }
        whole = Self.uncut(words)
        tail =
            text.isLeaving(at: now)
            ? leaving.tail(of: words, width: PreviewPair.size.width)
            : lines.tail(of: words, width: PreviewPair.size.width)
        if guessesWrong {
            tail = PreviewTail(
                words: tail.words, dropped: tail.dropped, starts: tail.starts.map { $0 + 1 },
                check: tail.check)
        }
    }
}

// ADR 0011 D430
@MainActor
@Observable
private final class BlockStage {
    var text = PreviewText()
    @ObservationIgnored var natural: CGFloat = 0
}

// ADR 0011 D430
private struct MisjudgedBlock: View {
    let stage: BlockStage

    var body: some View {
        PreviewTextBlock(
            text: stage.text, isRunning: false, width: PreviewPair.size.width - 60,
            height: PreviewTextBlock.maxHeight
        ) { stage.natural = $0 }
    }
}

private struct PreviewPair: View {
    static let size = CGSize(
        width: Brand.Panel.cardWidth - 2 * Brand.Panel.paddingHorizontal,
        height: 2 * PreviewTextBlock.maxHeight)

    let stage: PreviewStage

    var body: some View {
        VStack(spacing: 0) {
            shown(WholeWords(words: stage.whole.words, now: stage.now))
            shown(PreviewDrawnWords(tail: stage.tail, now: stage.now))
        }
    }

    private func shown(_ words: some View) -> some View {
        words.frame(height: PreviewTextBlock.maxHeight, alignment: .bottom).clipped()
    }
}

// ADR 0011 D427
private struct WholeWords: View {
    let words: [PreviewText.Word]
    let now: Date
    @Environment(\.self) private var environment
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        words.enumerated().reduce(Text(verbatim: "")) { text, item in
            let word = Text(verbatim: item.element.text)
                .customAttribute(PreviewWordIndex(index: item.offset))
            return Text("\(text)\(word)")
        }
        .font(Brand.Font.previewText)
        .lineSpacing(PreviewDrawnWords.lineSpacing)
        .foregroundStyle(Color.white)
        .textRenderer(
            PreviewWordRenderer(
                words: words, now: now,
                primary: Brand.Color.textPrimary.resolve(in: environment),
                volatile: (contrast == .increased
                    ? Brand.Color.textSecondary : Brand.Color.volatileText)
                    .resolve(in: environment),
                firm: reduceMotion ? Brand.Motion.Reduced.textFirm : Brand.Motion.textFirm,
                arrive: reduceMotion ? Brand.Motion.Reduced.textArrive : Brand.Motion.textArrive,
                settleOut: reduceMotion
                    ? Brand.Motion.Reduced.textSettleOut : Brand.Motion.textSettleOut,
                settleIn: reduceMotion
                    ? Brand.Motion.Reduced.textSettleIn : Brand.Motion.textSettleIn,
                dropped: 0, starts: [], check: PreviewLineCheck(), lineSpacing: 0,
                displayScale: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private enum PreviewSpeech {
    typealias Speech = OffscreenUI.PreviewTailTests.Speech
    typealias Frame = (name: String, text: PreviewText, now: Date)

    private static let english = [
        "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell", "marlow",
        "that", "our", "draft", "needs", "another", "careful", "review", "before", "lunch.",
        "We", "could", "TV", "AV", "well-known", "3,400", "kettle", "near", "(maybe)", "window",
    ]
    private static let fromTheRight = [
        "\u{645}\u{646}", "\u{641}\u{636}\u{644}\u{643}", "\u{627}\u{644}\u{62D}\u{62F}\u{64A}",
        "\u{627}\u{62C}\u{62A}\u{645}\u{627}\u{639}\u{60C}", "25", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}",
        "\u{5D2}\u{5DF}.", "(\u{64A}\u{648}\u{645})",
    ]
    private static let han = [
        "\u{8BF7}", "\u{628A}", "\u{82B1}", "\u{56ED}", "\u{4F1A}", "\u{8BAE}", "\u{6539}",
        "\u{3002}", "\u{5230}", "\u{5BB6}",
    ]
    private static let korean = [
        "\u{C815}\u{C6D0}", "\u{D68C}\u{C758}\u{B97C}",
        "\u{AE08}\u{C694}\u{C77C}\u{B85C}", "\u{C62E}\u{ACA8}",
        "\u{C8FC}\u{C138}\u{C694}.", "\u{ADF8}\u{B9AC}\u{ACE0}", "\u{B098}",
        "\u{C810}\u{C2EC}\u{C2DC}\u{AC04}\u{C804}\u{C5D0}\u{B294}",
    ]
    private static let scripts = [
        "\u{1F389}", "\u{915}\u{943}\u{92A}\u{92F}\u{93E}", "\u{1F44D}\u{1F3FD}", "ok",
        "\u{E01}\u{E23}\u{E38}\u{E13}\u{E32}", "caf\u{E9}", "\u{4F1A}\u{8BAE}",
        "\u{1F469}\u{200D}\u{1F52C}",
    ]

    static func shown(_ speech: Speech, _ count: Int) -> PreviewText {
        var text = PreviewText()
        text.show(
            committed: said(speech, count), volatile: "", at: .distantPast,
            firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive)
        return text
    }

    static func said(_ speech: Speech, _ count: Int) -> String {
        (0..<count).map { word(speech, $0) }.joined()
    }

    private static func word(_ speech: Speech, _ index: Int) -> String {
        func one(of list: [String]) -> String { list[(index * 7 + index / 11) % list.count] }
        let gap = index == 0 ? "" : " "
        switch speech {
        case .english: return gap + one(of: english)
        case .shortWords: return gap + one(of: ["a", "I", "o", "i", "x"])
        case .longWords:
            return gap
                + (index % 9 == 4 ? String(repeating: "abcdeffi", count: 20) : one(of: english))
        case .newLines:
            return (index % 13 == 12 ? "\n" : index % 29 == 28 ? "\n\n- " : gap) + one(of: english)
        case .fromTheRight: return gap + one(of: fromTheRight)
        case .turnsRightToLeft: return gap + one(of: index < 12 ? english : fromTheRight)
        case .turnsLeftToRight: return gap + one(of: index < 12 ? fromTheRight : english)
        case .mixed: return gap + one(of: index % 5 < 3 ? english : fromTheRight)
        case .noSpaces:
            return gap + (0..<60).map { han[($0 * 7 + $0 / 11 + index) % han.count] }.joined()
        case .picturesAndScripts: return gap + one(of: scripts)
        case .korean: return gap + one(of: korean)
        case .numbersThenRightToLeft:
            return gap
                + ((200..<500).contains(index) ? one(of: fromTheRight) : "\(index * 377 % 10000)")
        }
    }

    // ADR 0011 D427
    static func take(_ speech: Speech) -> [Frame] {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let step =
            switch speech {
            case .noSpaces: 2
            case .shortWords: 90
            case .longWords: 16
            default: 28
            }
        var text = PreviewText()
        var frames: [Frame] = []
        var now = start
        func film(_ name: String, _ all: [Double] = [0, 0.05, 0.13, 0.6], few: [Double] = [0.05]) {
            for delay in OffscreenUI.PreviewTailTests.filmsAll ? all : few {
                frames.append(
                    (
                        "\(name) at \(Int(delay * 1000)) ms", text, now.addingTimeInterval(delay)
                    ))
            }
            now = now.addingTimeInterval(1)
        }
        func show(_ committed: String, _ volatile: String) {
            text.show(
                committed: committed, volatile: volatile, at: now, firm: Brand.Motion.textFirm,
                arrive: Brand.Motion.textArrive)
        }
        for grown in 1...9 {
            show(said(speech, grown * step), (0..<3).map { word(speech, 500 + $0) }.joined())
            film("\(grown * step) words")
        }
        let all = said(speech, 9 * step)
        show("Well then " + all, "")
        film("two words put first")
        show(all.replacingOccurrences(of: "e", with: "ee"), "so on")
        film("words changed throughout")
        show(said(speech, 5 * step), "")
        film("most of the end taken back")
        show(all, "and more words")
        film("the end said again")
        text.firmAll(at: now, firm: Brand.Motion.textFirm)
        film("released")
        let written = said(speech, 8 * step) + " Written, not said."
        for isFinal in [false, true] {
            text.write(
                written, isFinal: isFinal, at: now, out: Brand.Motion.textSettleOut,
                in: Brand.Motion.textSettleIn)
            film(
                isFinal ? "written" : "being written", [0, 0.05, 0.13, 0.35, 0.6, 0.9, 2, 9],
                few: [0.13, 9])
        }
        return frames
    }
}
