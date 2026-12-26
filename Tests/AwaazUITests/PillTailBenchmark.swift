import AppKit
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct PillTailBenchmark {
        static let sizes = [8, 120, 150, 750, 1500, 9000]
        static let size = Offscreen.Size.fixed(
            CGSize(width: Brand.Panel.cardWidth + 48, height: 260))
        static let width = Brand.Panel.cardWidth - 2 * Brand.Panel.paddingHorizontal

        static func said(_ count: Int) -> String {
            let list = [
                "please", "move", "the", "garden", "meeting", "to", "friday", "and", "tell",
                "marlow", "that", "our", "draft", "needs", "another", "careful", "review",
                "before", "lunch.", "We", "could", "also", "paint", "a", "small", "kettle",
                "near", "window",
            ]
            return (0..<count).map { list[($0 * 7 + $0 / 28) % list.count] }
                .joined(separator: " ")
        }

        static func pills(_ body: (String, Int) async throws -> Void) async rethrows {
            for count in sizes {
                for old in [true, false] where !(old && count > 2000) {
                    PreviewView.old = old
                    try await body(old ? "before" : "after", count)
                }
            }
            PreviewView.old = false
            PreviewView.misjudges = true
            for count in [150, 1500, 9000] {
                try await body("fallback", count)
            }
            PreviewView.misjudges = false
        }

        static func ms(_ body: () -> Void) -> Double {
            let start = CACurrentMediaTime()
            body()
            return (CACurrentMediaTime() - start) * 1000
        }

        static func say(_ line: String) {
            FileHandle.standardOutput.write(Data("BENCH \(line)\n".utf8))
        }

        static func say(_ name: String, _ values: [Double]) {
            let sorted = values.sorted()
            let numbers = String(
                format: ": median %.2f ms, worst %.2f ms, n %d", sorted[sorted.count / 2],
                sorted[sorted.count - 1], sorted.count)
            say(name + numbers)
        }

        static func draw(_ host: NSView) {
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }

        static func model(_ count: Int) -> PreviewModel {
            let model = PreviewModel()
            model.autoHides = false
            model.phase = .listening
            model.setTranscript(committed: said(count), volatile: "")
            model.isPresented = true
            return model
        }

        @Test func a_newWords() async throws {
            await Self.pills { side, count in
                let model = Self.model(count)
                Offscreen.host(
                    PreviewView(model: model).padding(24), size: Self.size, appearance: .dark
                ) { host in
                    var set: [Double] = []
                    var times: [Double] = []
                    for step in 1...12 {
                        let next = Self.said(count + step * 2)
                        let setting = Self.ms { model.setTranscript(committed: next, volatile: "") }
                        set.append(setting)
                        times.append(setting + Self.ms { Self.draw(host) })
                    }
                    Self.say("update, \(count) words, \(side)", times)
                    Self.say("update, \(count) words, \(side), of it setting the text", set)
                }
            }
        }

        @Test func b_release() async throws {
            await Self.pills { side, count in
                var times: [[Double]] = [[], [], []]
                let shaped = "Now " + Self.said(count)
                let written = "So now " + Self.said(count) + "."
                for _ in 0..<3 {
                    let model = Self.model(count)
                    Offscreen.host(
                        PreviewView(model: model).padding(24), size: Self.size, appearance: .dark
                    ) { host in
                        times[0].append(
                            Self.ms {
                                model.phase = .finalizing
                                Self.draw(host)
                            })
                        times[1].append(
                            Self.ms {
                                model.setTranscript(committed: shaped, volatile: "")
                                Self.draw(host)
                            })
                        times[2].append(
                            Self.ms {
                                model.write(written, isFinal: true)
                                model.phase = .writing
                                Self.draw(host)
                            })
                    }
                }
                for (name, values) in zip(["key up", "shaped, all words move", "written"], times) {
                    Self.say("release \(name), \(count) words, \(side)", values)
                }
            }
        }

        @Test func c_findingLines() {
            for count in Self.sizes {
                func words(_ count: Int) -> [PreviewText.Word] {
                    PreviewText.tokenize(Self.said(count)).map {
                        PreviewText.Word(text: $0, isVolatile: false)
                    }
                }
                let all = words(count)
                var lines = PreviewLines()
                var fresh: [Double] = []
                for _ in 0..<9 {
                    lines = PreviewLines()
                    fresh.append(Self.ms { _ = lines.tail(of: all, width: Self.width) })
                }
                Self.say("find lines, \(count) words, from nothing", fresh)
                var more: [Double] = []
                for step in 1...9 {
                    let next = words(count + 2 * step)
                    more.append(Self.ms { _ = lines.tail(of: next, width: Self.width) })
                }
                Self.say("find lines, \(count) words, two more words", more)
            }
        }

        @Test func d_onScreen() async throws {
            try await Self.pills { side, count in
                let model = PreviewModel()
                model.autoHides = false
                let panel = PreviewPanel(model: model)
                let ticks = TailTicks()
                let ticker = NSHostingView(rootView: TailTicker(ticks: ticks))
                ticker.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
                panel.contentView?.addSubview(ticker)
                model.phase = .listening
                model.setTranscript(committed: Self.said(count), volatile: "")
                for _ in 0..<200 where !(panel.isVisible && model.isPresented) {
                    try await Task.sleep(for: .milliseconds(10))
                }
                Self.spin(0.8)
                Self.watch("screen still, \(count) words, \(side)", ticks, seconds: 1.2)
                var pushed = 0
                Self.watch("screen talking, \(count) words, \(side)", ticks, seconds: 2) {
                    while Double(pushed) * 0.08 < $0 {
                        pushed += 1
                        model.push([0.2 + 0.6 * Double(pushed % 5) / 5])
                        guard pushed.isMultiple(of: 5) else { continue }
                        model.setTranscript(
                            committed: Self.said(count + pushed / 5), volatile: "")
                    }
                }
                var released = false
                Self.watch("screen released, \(count) words, \(side)", ticks, seconds: 1) { _ in
                    guard !released else { return }
                    released = true
                    model.phase = .finalizing
                    model.write("So now " + Self.said(count) + ".", isFinal: true)
                    model.phase = .writing
                }
                panel.orderOut(nil)
                panel.close()
            }
        }

        @Test func e_theOldPillCrashes() async {
            await #expect(processExitsWith: .failure) {
                await MainActor.run { OffscreenUI.PillTailBenchmark.drawLong(old: true) }
            }
            Self.say("6000 words, before: the process ended in failure")
            await #expect(processExitsWith: .success) {
                await MainActor.run { OffscreenUI.PillTailBenchmark.drawLong(old: false) }
            }
            Self.say("6000 words, after: checked")
        }

        static func drawLong(old: Bool) {
            PreviewView.old = old
            Offscreen.host(
                PreviewView(model: model(6000)).padding(24), size: size, appearance: .dark
            ) { host in draw(host) }
        }

        private static func watch(
            _ name: String, _ ticks: TailTicks, seconds: Double,
            _ step: (Double) -> Void = { _ in }
        ) {
            let start = CACurrentMediaTime()
            let ticked = ticks.count
            let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))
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
            let used = (Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) - cpu) / 1e6
            let numbers = String(
                format: ": %.1f frames/s, %.2f ms main thread a frame, %.0f%% busy, hold %.1f ms",
                Double(frames) / wall, used / Double(max(1, frames)), used / wall / 10,
                held.max() ?? 0)
            say(name + numbers)
        }

        private static func spin(_ seconds: Double) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
    }
}

private final class TailTicks {
    var count = 0
}

private struct TailTicker: View {
    let ticks: TailTicks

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
