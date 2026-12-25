import AppKit
import AwaazMeetings
import AwaazSpeakers
import AwaazWriting
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct LiveDrawingBenchmark {
        static let takes = [25, 750, 1500]
        static let calls = [900, 2700, 7200]
        static let tail = 96

        @Test func a_theCallOffThePanel() {
            for count in Self.calls {
                var excerpt = MeetingLive.manyExcerpt(count)
                excerpt.mark(at: 30)
                let live = LiveVoices()
                var adds: [Double] = []
                var shown: [Double] = []
                var labels: [Double] = []
                var names: [Double] = []
                for step in 0..<40 {
                    let line = MeetingLive.lines(from: count + step, count: 1)
                    adds.append(Self.ms { excerpt.add(line, stored: [Int64(count + step)]) })
                    shown.append(Self.ms { _ = excerpt.shown })
                    labels.append(Self.ms { _ = excerpt.label(by: live) })
                    names.append(
                        Self.ms {
                            _ = excerpt.flagged
                            _ = ShortNames(excerpt.rows.compactMap(\.name))
                        })
                }
                Self.say(
                    "call \(count) lines, ms median/worst: add \(Self.spread(adds)), "
                        + "shown speakers \(Self.spread(shown)), label \(Self.spread(labels)), "
                        + "flags and names \(Self.spread(names))")
            }
        }

        @Test func b_theOpenPanel() {
            for count in Self.calls {
                let model = CallLines(MeetingLive.manyExcerpt(count))
                let opened = Self.instructions()
                let clock = ContinuousClock.now
                Offscreen.host(
                    CallPanel(model: model), size: .width(Brand.Meeting.width + 24),
                    appearance: .dark
                ) { host in
                    Self.say(
                        "panel \(count) lines, open: \(Self.ms(since: clock)) ms, "
                            + Self.millions(Self.instructions() - opened))
                    var first: [Double] = []
                    var each: [Double] = []
                    for index in 0..<30 {
                        let before = Self.instructions()
                        first.append(
                            Self.ms {
                                model.excerpt.add(MeetingLive.lines(from: count + index, count: 1))
                                host.layoutSubtreeIfNeeded()
                            })
                        for _ in 0..<12 { Self.turn(host) }
                        each.append(Double(Self.instructions() - before) / 1e6)
                    }
                    Self.say(
                        "panel \(count) lines, a new line: first layout ms \(Self.spread(first)), "
                            + "whole landing M instructions \(Self.spread(each))")
                    for _ in 0..<100 { Self.turn(host) }
                    let idle = Self.instructions()
                    for _ in 0..<200 { Self.turn(host) }
                    Self.say(
                        "panel \(count) lines, 200 idle turns: "
                            + Self.millions(Self.instructions() - idle))
                }
            }
        }

        @Test func c_oneLiveUpdate() {
            let matcher = DictionaryMatcher(words: (0..<200).map(Self.term))
            for count in Self.takes {
                let model = PreviewModel()
                model.autoHides = false
                model.phase = .listening
                var sets: [Double] = []
                var corrects: [Double] = []
                for step in 0..<20 {
                    let text = Self.words(count + step)
                    corrects.append(Self.ms { _ = matcher.correct(text) })
                    sets.append(Self.ms { model.setTranscript(committed: text, volatile: " so") })
                }
                Self.say(
                    "update \(count) words, main actor ms: dictionary \(Self.spread(corrects)), "
                        + "preview text \(Self.spread(sets))")
            }
        }

        @Test func d_aTailDrawsTheSame() throws {
            let all = Self.words(1500).split(separator: " ").map(String.init)
            let size = Offscreen.Size.fixed(
                CGSize(width: Self.textWidth, height: PreviewTextBlock.maxHeight))
            func image(_ words: ArraySlice<String>) throws -> Sheet.Pixels {
                let block = PreviewTextBlock(
                    text: Self.settled(words.joined(separator: " ")), isRunning: false,
                    height: PreviewTextBlock.maxHeight, onNaturalHeight: { _ in })
                return Sheet.Pixels(
                    try #require(
                        Offscreen.image(block, size: size, appearance: .light)
                            .cgImage(forProposedRect: nil, context: nil, hints: nil)))
            }
            let whole = try image(all[...])
            let again = Sheet.difference(whole, try image(all[...])).changed
            let cuts = try (0..<30).map { cut in
                (
                    words: Self.tail + cut,
                    result: Sheet.difference(whole, try image(all.suffix(Self.tail + cut)))
                )
            }.sorted { $0.result.changed < $1.result.changed }
            for cut in cuts.prefix(4) {
                Self.say(
                    "tail of 1500 words, last \(cut.words): \(cut.result.changed) px differ, "
                        + "box \(cut.result.box.map { "\($0)" } ?? "none")")
            }
            Self.say("the whole text drawn twice: \(again) px differ")
        }

        @Test func e_theCardOnScreen() async throws {
            for count in Self.takes {
                for shown in count > Self.tail ? [count, Self.tail] : [count] {
                    let words = Self.words(count).split(separator: " ").suffix(shown)
                    try await Self.card(
                        "card \(count) words\(shown < count ? ", last \(shown) only" : "")",
                        text: words.joined(separator: " "))
                }
            }
        }

        @Test func d2_theTextAloneOnScreen() {
            Self.alone("nothing but the ticker", Color.clear)
            for count in Self.takes {
                let text = Self.settled(Self.words(count))
                Self.alone("text \(count) words, running", Self.block(text, running: true))
                Self.alone("text \(count) words, paused", Self.block(text, running: false))
                Self.alone(
                    "text \(count) words, running, nested evenly", EvenBlock(words: text.words))
            }
            let text = Self.settled(Self.words(4500))
            Self.alone("text 4500 words, running, nested evenly", EvenBlock(words: text.words))
        }

        @Test func z_howLongATakeTheCardSurvives() async throws {
            for count in stride(from: 2000, through: 5000, by: 250) {
                Self.say("card \(count) words: about to draw")
                let start = CACurrentMediaTime()
                try await Self.card("", text: Self.words(count), measured: false)
                Self.say(
                    "card \(count) words: drew, \(Int((CACurrentMediaTime() - start) * 1000)) ms")
            }
        }

        private static func block(_ text: PreviewText, running: Bool) -> some View {
            PreviewTextBlock(
                text: text, isRunning: running, height: PreviewTextBlock.maxHeight,
                onNaturalHeight: { _ in })
        }

        private static func alone(_ name: String, _ view: some View) {
            let ticks = Ticks()
            let window = NSPanel(
                contentRect: CGRect(x: 100, y: 100, width: textWidth, height: 120),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: VStack(spacing: 0) {
                    view
                    Ticker(ticks: ticks)
                })
            window.orderFrontRegardless()
            measure(name, ticks: ticks, window: window, seconds: 1)
            window.close()
        }

        private static func card(
            _ name: String, text: String, measured: Bool = true
        ) async throws {
            let model = PreviewModel()
            model.autoHides = false
            let panel = PreviewPanel(model: model)
            let ticks = Ticks()
            let ticker = NSHostingView(rootView: Ticker(ticks: ticks))
            ticker.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
            panel.contentView?.addSubview(ticker)
            model.phase = .listening
            model.setTranscript(committed: text, volatile: "")
            for _ in 0..<200 where !(panel.isVisible && model.isPresented) {
                try await Task.sleep(for: .milliseconds(10))
            }
            guard measured else {
                spin(0.3)
                panel.orderOut(nil)
                panel.close()
                return
            }
            spin(1)
            measure(name + ", still", ticks: ticks, window: panel, seconds: 1.5)
            var said = text
            var pushed = 0
            measure(name + ", talking", ticks: ticks, window: panel, seconds: 2) { elapsed in
                while Double(pushed) * 0.08 < elapsed {
                    pushed += 1
                    model.push([0.2 + 0.6 * Double(pushed % 5) / 5])
                    guard pushed.isMultiple(of: 5) else { continue }
                    said += " word\(pushed)"
                    model.setTranscript(committed: said, volatile: "")
                }
            }
            panel.orderOut(nil)
            panel.close()
        }

        private static func measure(
            _ name: String, ticks: Ticks, window: NSWindow, seconds: Double,
            _ step: (Double) -> Void = { _ in }
        ) {
            spin(0.3)
            let start = CACurrentMediaTime()
            let ticked = ticks.count
            let cpu = threadSeconds()
            var held: [Double] = []
            while CACurrentMediaTime() - start < seconds {
                held.append(
                    ms {
                        step(CACurrentMediaTime() - start)
                        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.001))
                    })
            }
            let wall = CACurrentMediaTime() - start
            let frames = ticks.count - ticked
            let busy = (threadSeconds() - cpu) / wall * 100
            say(
                "\(name): \(String(format: "%.1f", Double(frames) / wall)) frames/s, "
                    + "main thread \(String(format: "%.1f", busy))% busy, "
                    + "\(String(format: "%.2f", busy / 100 * wall * 1000 / Double(max(frames, 1)))) ms of main thread a frame, "
                    + "longest hold \(String(format: "%.1f", held.max() ?? 0)) ms, "
                    + "ordered in \(window.isVisible)")
        }

        private static func spin(_ seconds: Double) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        private static func turn(_ host: NSView) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }

        private static let textWidth = Brand.Panel.cardWidth - 2 * Brand.Panel.paddingHorizontal

        private static func settled(_ words: String) -> PreviewText {
            var text = PreviewText()
            text.show(
                committed: words, volatile: "", at: .distantPast, firm: Brand.Motion.textFirm,
                arrive: Brand.Motion.textArrive)
            return text
        }

        private static func words(_ count: Int) -> String {
            let said = MeetingLive.said.flatMap { $0.split(separator: " ") }
            return (0..<count).map { String(said[($0 * 7 + $0 / said.count) % said.count]) }
                .joined(separator: " ")
        }

        private static func term(_ index: Int) -> String {
            let parts = ["bor", "tal", "mek", "vin", "sud", "rop", "gla", "fen"]
            return (parts[index % 8] + parts[index / 8 % 8] + parts[index / 64 % 8]).capitalized
        }

        private static func ms(_ body: () -> Void) -> Double {
            let start = CACurrentMediaTime()
            body()
            return (CACurrentMediaTime() - start) * 1000
        }

        private static func ms(since start: ContinuousClock.Instant) -> String {
            String(format: "%.0f", (ContinuousClock.now - start) / .milliseconds(1))
        }

        private static func spread(_ values: [Double]) -> String {
            let sorted = values.sorted()
            return String(format: "%.3f/%.3f", sorted[sorted.count / 2], sorted.last ?? 0)
        }

        private static func threadSeconds() -> Double {
            Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9
        }

        private static func instructions() -> UInt64 {
            var info = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            return result == 0 ? info.ri_instructions : 0
        }

        private static func millions(_ instructions: UInt64) -> String {
            String(format: "%.0f M instructions", Double(instructions) / 1e6)
        }

        private static func say(_ line: String) {
            FileHandle.standardOutput.write(Data("BENCH \(line)\n".utf8))
        }
    }
}

private final class Ticks {
    var count = 0
}

private struct Ticker: View {
    let ticks: Ticks

    var body: some View {
        TimelineView(.animation) { context in
            let _ = ticks.count += 1
            Color.white.opacity(
                context.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
            )
            .frame(width: 2, height: 2)
        }
    }
}

private struct EvenBlock: View {
    let words: [PreviewText.Word]
    @Environment(\.self) private var environment

    var body: some View {
        TimelineView(.animation) { timeline in
            Self.joined(words.indices, of: words)
                .font(Brand.Font.previewText)
                .foregroundStyle(Color.white)
                .textRenderer(
                    PreviewWordRenderer(
                        words: words, now: timeline.date,
                        primary: Brand.Color.textPrimary.resolve(in: environment),
                        volatile: Brand.Color.volatileText.resolve(in: environment),
                        firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive,
                        settleOut: Brand.Motion.textSettleOut, settleIn: Brand.Motion.textSettleIn)
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: PreviewTextBlock.maxHeight, alignment: .bottom)
        .clipped()
    }

    private static func joined(_ range: Range<Int>, of words: [PreviewText.Word]) -> Text {
        guard range.count > 1 else {
            return range.first.map {
                Text(verbatim: words[$0].text).customAttribute(PreviewWordIndex(index: $0))
            } ?? Text(verbatim: "")
        }
        let middle = range.lowerBound + range.count / 2
        let left = joined(range.lowerBound..<middle, of: words)
        let right = joined(middle..<range.upperBound, of: words)
        return Text("\(left)\(right)")
    }
}

@Observable
private final class CallLines {
    var excerpt: MeetingExcerpt

    init(_ excerpt: MeetingExcerpt) {
        self.excerpt = excerpt
    }
}

private struct CallPanel: View {
    let model: CallLines

    var body: some View {
        MeetingPanelContent(
            appName: "Parley", appIcon: nil, minute: 90, isPaused: false, excerpt: model.excerpt
        )
        .meetingSurface(radius: Brand.Meeting.radius)
        .padding(12)
    }
}
