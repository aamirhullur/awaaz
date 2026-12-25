import AppKit
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct PillRestBenchmark {
        typealias Bench = PillTailBenchmark

        static func cpu(over seconds: Double) -> (thread: Double, process: Double) {
            func process() -> Double {
                Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6
            }
            func thread() -> Double {
                Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
            }
            let start = (thread(), process())
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            return ((thread() - start.0) / seconds, (process() - start.1) / seconds)
        }

        static func say(_ name: String, _ used: [(thread: Double, process: Double)]) {
            func list(_ values: [Double]) -> String {
                values.map { String(format: "%.0f", $0) }.joined(separator: " ")
            }
            Bench.say(
                "rest \(name): main thread ms a second \(list(used.map(\.thread))), "
                    + "whole process \(list(used.map(\.process)))")
        }

        @Test func a_wholePill() async throws {
            for count in [8, 150, 1500] {
                var used: [Bool: [(thread: Double, process: Double)]] = [:]
                for _ in 0..<3 {
                    for old in [true, false] {
                        PreviewView.old = old
                        let model = PreviewModel()
                        model.autoHides = false
                        let panel = PreviewPanel(model: model)
                        model.phase = .listening
                        model.setTranscript(committed: Bench.said(count), volatile: "")
                        for _ in 0..<200 where !(panel.isVisible && model.isPresented) {
                            try await Task.sleep(for: .milliseconds(10))
                        }
                        _ = Self.cpu(over: 1)
                        used[old, default: []].append(Self.cpu(over: 2))
                        panel.orderOut(nil)
                        panel.close()
                    }
                }
                PreviewView.old = false
                Self.say("pill, \(count) words, before", used[true] ?? [])
                Self.say("pill, \(count) words, after", used[false] ?? [])
            }
        }

        @Test func b_textAlone() {
            for count in [8, 150, 1500] {
                var text = PreviewText()
                text.show(
                    committed: Bench.said(count), volatile: "", at: .distantPast,
                    firm: Brand.Motion.textFirm, arrive: Brand.Motion.textArrive)
                var used: [String: [(thread: Double, process: Double)]] = [:]
                for _ in 0..<3 {
                    for (name, view) in Self.blocks(text) {
                        let window = NSPanel(
                            contentRect: CGRect(x: 100, y: 100, width: Bench.width, height: 100),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                            defer: false)
                        window.isReleasedWhenClosed = false
                        window.contentView = NSHostingView(rootView: view)
                        window.orderFrontRegardless()
                        _ = Self.cpu(over: 0.5)
                        used[name, default: []].append(Self.cpu(over: 1.5))
                        window.close()
                    }
                }
                for name in used.keys.sorted() {
                    Self.say("text alone, \(count) words, \(name)", used[name] ?? [])
                }
            }
        }

        static func blocks(_ text: PreviewText) -> [(String, AnyView)] {
            let height = PreviewTextBlock.maxHeight
            return [
                (
                    "before",
                    AnyView(
                        OldTextBlock(
                            text: text, isRunning: true, height: height, onNaturalHeight: { _ in }))
                ),
                (
                    "after",
                    AnyView(
                        PreviewTextBlock(
                            text: text, isRunning: true, width: Bench.width, height: height,
                            onNaturalHeight: { _ in }))
                ),
                (
                    "after, clock stopped",
                    AnyView(
                        PreviewTextBlock(
                            text: text, isRunning: false, width: Bench.width, height: height,
                            onNaturalHeight: { _ in }))
                ),
            ]
        }
    }
}
