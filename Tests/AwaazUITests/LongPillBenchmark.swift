import AppKit
import Foundation
import Observation
import SwiftUI
import Testing

@testable import Awaaz

@Observable
private final class BenchWords {
    var words: [PreviewText.Word]
    init(_ words: [PreviewText.Word]) { self.words = words }
}

private struct BenchBlock: View {
    enum Build: String, CaseIterable {
        case nested
        case balanced
        case flat
        case tail
    }

    let model: BenchWords
    let build: Build

    var body: some View {
        let words = build == .tail ? Array(model.words.suffix(90)) : model.words
        text(words)
            .font(Brand.Font.previewText)
            .textRenderer(
                PreviewWordRenderer(
                    words: words, now: .now,
                    primary: Color.white.resolve(in: EnvironmentValues()),
                    volatile: Color.gray.resolve(in: EnvironmentValues()),
                    firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive,
                    settleOut: Brand.Motion.textSettleOut, settleIn: Brand.Motion.textSettleIn)
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 100, alignment: .bottom)
            .clipped()
    }

    private func text(_ words: [PreviewText.Word]) -> Text {
        let pieces = words.enumerated().map { index, word in
            Text(verbatim: word.text).customAttribute(PreviewWordIndex(index: index))
        }
        switch build {
        case .nested, .tail:
            return pieces.reduce(Text(verbatim: "")) { Text("\($0)\($1)") }
        case .balanced:
            return Self.joined(pieces[...])
        case .flat:
            var all = LocalizedStringKey.StringInterpolation(
                literalCapacity: 0, interpolationCount: pieces.count)
            for piece in pieces { all.appendInterpolation(piece) }
            return Text(LocalizedStringKey(stringInterpolation: all))
        }
    }

    private static func joined(_ pieces: ArraySlice<Text>) -> Text {
        guard pieces.count > 1 else { return pieces.first ?? Text(verbatim: "") }
        let middle = pieces.startIndex + pieces.count / 2
        return Text("\(joined(pieces[..<middle]))\(joined(pieces[middle...]))")
    }
}

extension OffscreenUI {
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct LongPillBenchmark {
        typealias Bench = TakePipelineBenchmark
        static let size = Offscreen.Size.fixed(
            CGSize(width: Brand.Panel.cardWidth + 48, height: 260))

        static func words(_ count: Int) -> [PreviewText.Word] {
            PreviewText.tokenize(Bench.transcript(count)).map {
                PreviewText.Word(text: $0, isVolatile: false)
            }
        }

        static func draw(_ host: NSView) {
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }

        static func note(_ line: String) {
            print("BENCH \(line)")
            fflush(stdout)
        }

        static func second(_ name: String, _ host: NSView) {
            let cpu = Bench.cpu()
            let started = Bench.clock.now
            var turns = 0
            while Bench.clock.now - started < .seconds(1) {
                RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                turns += 1
            }
            note("\(name): \(Int(Bench.cpu() - cpu)) ms CPU a second, \(turns) turns")
        }

        @Test func aSecondOnScreen() {
            Offscreen.host(Color.black, size: Self.size, appearance: .dark) { host in
                Self.second("second, empty view", host)
            }
            for count in [8, 150, 750, 1500] {
                var text = PreviewText()
                text.show(
                    committed: Bench.transcript(count), volatile: "", at: .distantPast,
                    firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive)
                for runs in [false, true] {
                    Offscreen.host(
                        PreviewTextBlock(
                            text: text, isRunning: runs, height: 100, onNaturalHeight: { _ in }),
                        size: Self.size, appearance: .dark
                    ) { host in
                        Self.second(
                            "second, \(count) words, clock \(runs ? "running" : "paused")", host)
                    }
                }
            }
        }

        @Test func waysToBuildTheText() {
            for count in [90, 150, 750, 1500] {
                for build in BenchBlock.Build.allCases {
                    let model = BenchWords(Self.words(count))
                    Offscreen.host(
                        BenchBlock(model: model, build: build), size: Self.size, appearance: .dark
                    ) { host in
                        var times: [Duration] = []
                        for step in 1...8 {
                            let next = Self.words(count + step * 2)
                            times.append(
                                Bench.clock.measure {
                                    model.words = next
                                    Self.draw(host)
                                })
                        }
                        Bench.say("build \(build.rawValue), \(count) words", times)
                    }
                }
            }
        }

        @Test func theReleaseRedrawsThePill() async throws {
            try await UIWorld.run(seeded: false) { _ in
                for count in [8, 150, 750, 1500] {
                    let model = PreviewModel()
                    model.autoHides = false
                    model.phase = .listening
                    model.setTranscript(committed: Bench.transcript(count), volatile: "")
                    model.isPresented = true
                    Offscreen.host(
                        PreviewView(model: model).padding(24), size: Self.size, appearance: .dark
                    ) { host in
                        let steps: [(String, () -> Void)] = [
                            ("finalizing", { model.phase = .finalizing }),
                            (
                                "shaping",
                                {
                                    model.setTranscript(
                                        committed: "Now " + Bench.transcript(count), volatile: "")
                                }
                            ),
                            (
                                "writing",
                                {
                                    model.write(Bench.transcript(count) + ".", isFinal: true)
                                    model.phase = .writing
                                }
                            ),
                        ]
                        for (name, change) in steps {
                            let time = Bench.clock.measure {
                                change()
                                Self.draw(host)
                            }
                            Bench.say("release pill \(name), \(count) words", [time])
                        }
                    }
                }
            }
        }

        @Test func whereALongPillBreaks() async throws {
            for build in [BenchBlock.Build.balanced, .flat, .tail] {
                for count in [3000, 6000] {
                    let model = BenchWords(Self.words(count))
                    Offscreen.host(
                        BenchBlock(model: model, build: build), size: Self.size, appearance: .dark
                    ) { host in Self.draw(host) }
                    Self.note("survives, \(build.rawValue), \(count) words")
                }
            }
            try await UIWorld.run(seeded: false) { _ in
                for count in stride(from: 1600, through: 3000, by: 100) {
                    let model = PreviewModel()
                    model.autoHides = false
                    model.phase = .listening
                    model.setTranscript(committed: Bench.transcript(count), volatile: "")
                    model.isPresented = true
                    Self.note("pill trying \(count) words")
                    Offscreen.host(
                        PreviewView(model: model).padding(24), size: Self.size, appearance: .dark
                    ) { host in Self.draw(host) }
                    Self.note("pill survives \(count) words")
                }
            }
        }
    }
}
