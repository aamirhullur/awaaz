import AppKit
import Darwin
import SwiftUI
import Synchronization
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct PillRestBenchmark {
        @Test func oneWindowInItsOwnProcess() async throws {
            let environment = ProcessInfo.processInfo.environment
            let side = environment["PILL_SIDE"] ?? "after"
            let count = Int(environment["PILL_WORDS"] ?? "") ?? 8
            PreviewView.old = side == "before"
            PreviewView.stopsTextClock = side == "stopped"
            PreviewTail.asksEveryMoment = side == "unclamped"

            NSApplication.shared.setActivationPolicy(.prohibited)
            let model = PreviewModel()
            model.autoHides = false
            let window: NSWindow
            if side == "empty" {
                window = NSPanel(
                    contentRect: CGRect(x: 100, y: 100, width: 480, height: 200),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = NSHostingView(rootView: Color.gray)
                window.orderFrontRegardless()
            } else {
                window = PreviewPanel(model: model)
                model.phase = .listening
                model.setTranscript(committed: PillTailBenchmark.said(count), volatile: "")
                for _ in 0..<200 where !(window.isVisible && model.isPresented) {
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            try Self.measure(window, side: side, count: count)
        }

        static func measure(_ window: NSWindow, side: String, count: Int) throws {
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            var turns = 0
            let observer = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0
            ) { _, _ in turns += 1 }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            PreviewView.ticks = 0
            PreviewView.draws.store(0, ordering: .relaxed)
            let used = Self.cpu(over: 3)
            PillTailBenchmark.say(
                "rest \(side), \(count) words: main thread \(Int(used.thread)) ms a second, "
                    + "process \(Int(used.process)), text ticks \(PreviewView.ticks / 3) a second, "
                    + "text draws \(PreviewView.draws.load(ordering: .relaxed) / 3), run loop waits \(turns / 3)"
            )
            if let path = ProcessInfo.processInfo.environment["PILL_SAMPLE"] {
                let sampler = Process()
                sampler.executableURL = URL(filePath: "/usr/bin/sample")
                sampler.arguments = ["\(getpid())", "1", "-file", path]
                try sampler.run()
                RunLoop.main.run(until: Date().addingTimeInterval(4))
            }
            window.orderOut(nil)
            window.close()
        }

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
    }
}
