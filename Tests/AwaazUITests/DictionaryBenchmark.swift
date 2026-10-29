import AppKit
import AwaazCore
import AwaazStore
import Darwin
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// What the Dictionary page costs with a long list, offscreen: opening it, scrolling it top
    /// to bottom and back, and typing a search. Prints its numbers; run it with
    /// `AWAAZ_BENCH=1 swift test --filter DictionaryBenchmark` before and after a change. It
    /// asserts nothing about cost, which is read and compared by hand.
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct DictionaryBenchmark {
        static let size = Brand.Window.mainDefaultSize
        static let entries = 600

        @Test func aLongDictionary() async throws {
            try await UIWorld.run(seeded: false) { world in
                try Self.seed(Self.entries, into: world.store)
                let model = world.appState.vocabulary
                model.reload()
                world.appState.page = .dictionary

                let opened = Self.instructions()
                Offscreen.host(
                    world.environment(MainWindow()), size: .fixed(Self.size), appearance: .dark
                ) { host in
                    print("BENCH open: \(Self.millions(Self.instructions() - opened))")
                    guard let scroll = Self.scrollView(in: host) else {
                        Issue.record("no scroll view in the Dictionary page")
                        return
                    }
                    let height = scroll.documentView?.frame.height ?? 0
                    let step = scroll.contentView.bounds.height / 2
                    let scrolled = Self.cost {
                        for y in stride(from: 0, to: height, by: step) {
                            Self.scroll(scroll, to: y, host)
                        }
                        for y in stride(from: height, through: 0, by: -step) {
                            Self.scroll(scroll, to: y, host)
                        }
                    }
                    print(
                        "BENCH scroll \(Int(height)) pt down and up: \(Self.millions(scrolled))")

                    let search = Self.cost {
                        for query in ["w", "wo", "wor", "word", "word 1", "word 12", ""] {
                            model.query = query
                            Self.turn(host)
                        }
                    }
                    print("BENCH type a search: \(Self.millions(search))")
                }
            }
        }

        private static func scroll(_ view: NSScrollView, to y: CGFloat, _ host: NSView) {
            view.contentView.scroll(to: NSPoint(x: 0, y: y))
            view.reflectScrolledClipView(view.contentView)
            turn(host)
        }

        /// One layout pass and one turn of the run loop, so SwiftUI's updates run.
        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
        }

        /// The page's scroll view: the tallest document in the window.
        private static func scrollView(in view: NSView) -> NSScrollView? {
            var found: [NSScrollView] = []
            func walk(_ view: NSView) {
                if let scroll = view as? NSScrollView { found.append(scroll) }
                view.subviews.forEach(walk)
            }
            walk(view)
            return found.max {
                ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
            }
        }

        /// The instructions `body` cost this process: unlike time, a busy Mac does not change it.
        private static func cost(_ body: () -> Void) -> UInt64 {
            let start = instructions()
            body()
            return instructions() - start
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

        /// `count` Replacements rows: of every three, a typed rule, a learned one and a word,
        /// added a minute apart, some of the rules fired.
        private static func seed(_ count: Int, into store: TakeStore) throws {
            for index in 0..<count {
                let at = UIWorld.now.addingTimeInterval(-Double(index) * 60)
                switch index % 3 {
                case 0:
                    try store.setReplacement(
                        Replacement(spoken: "word \(index)", written: "Word \(index)"), at: at)
                case 1:
                    try store.learnReplacement(
                        Replacement(spoken: "herd \(index)", written: "Heard \(index)"),
                        appName: "Notes", at: at)
                default:
                    try store.addWord("Name\(index)")
                }
                if index % 6 == 0 {
                    try store.recordFirings(spoken: ["word \(index)"], at: at)
                }
            }
        }
    }
}
