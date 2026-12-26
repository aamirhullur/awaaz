import AppKit
import AwaazCore
import AwaazStore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D298
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
    struct LongTakeBenchmark {
        static let clock = ContinuousClock()

        @Test(arguments: [40, 300, 750, 1500]) func openingOneTake(words: Int) async throws {
            for changed in [true, false] {
                try await UIWorld.run(seeded: false) { world in
                    let said = (0..<words).map { Self.word($0) }
                    let written = said.enumerated().map { index, word in
                        changed && index % 20 == 10 ? "Brandix" : word
                    }
                    for index in 0..<12 {
                        let isLong = index % 2 == 1
                        try world.store.save(
                            TakeRecord(
                                startedAt: UIWorld.now.addingTimeInterval(-Double(index) * 600),
                                durationMs: 9_000,
                                rawText: isLong ? said.joined(separator: " ") : "a short one",
                                finalText: isLong ? written.joined(separator: " ") : "A short one.",
                                mode: .dictate, appName: "Editor"),
                            audioData: nil)
                    }
                    world.appState.history.reload()
                    world.appState.page = .takes
                    let model = world.appState.history
                    Offscreen.host(
                        world.environment(MainWindow()),
                        size: .fixed(CGSize(width: 1340, height: 780)), appearance: .dark
                    ) { host in
                        Self.turn(host)
                        var short: [Double] = []
                        var long: [Double] = []
                        var again: [Double] = []
                        for (index, id) in model.rows.map(\.id).enumerated() {
                            let took = Self.ms {
                                model.select(id, scroll: true)
                                Self.turn(host)
                            }
                            if index % 2 == 0 {
                                short.append(took)
                            } else {
                                long.append(took)
                                again.append(
                                    Self.ms {
                                        model.reload()
                                        Self.turn(host)
                                    })
                            }
                        }
                        let row = model.rows[1]
                        let diff = (0..<3).map { _ in
                            Self.ms { _ = HistoryHeard(row: row) }
                        }
                        print(
                            "BENCH open a take, \(words) words, \(changed ? "1 in 20 changed" : "unchanged") | "
                                + "long \(Self.shown(long)) | short \(Self.shown(short)) | "
                                + "reload with it open \(Self.shown(again)) | "
                                + "one HistoryHeard \(Self.shown(diff))")
                    }
                }
            }
        }

        @Test(arguments: [180, 3_200, 12_800]) func aTakeEndsAfterGoingBack(rows: Int) async throws
        {
            try await UIWorld.run(seeded: false) { world in
                for index in 0..<rows + 200 {
                    let text = (0..<40).map { Self.word($0 + index) }.joined(separator: " ")
                    try world.store.save(
                        TakeRecord(
                            startedAt: UIWorld.now.addingTimeInterval(-Double(index) * 864),
                            durationMs: 9_000, rawText: text, finalText: text, mode: .dictate,
                            appName: "Editor"),
                        audioData: nil)
                }
                let model = world.appState.history
                model.reload()
                model.show(
                    day: UIWorld.now.addingTimeInterval(-Double(rows) * 864), scroll: true)
                for page in [Page.takes, .today] {
                    world.appState.page = page
                    Offscreen.host(
                        world.environment(MainWindow()),
                        size: .fixed(CGSize(width: 1340, height: 780)), appearance: .dark
                    ) { host in
                        Self.turn(host)
                        var times: [Double] = []
                        for index in 0..<5 {
                            try? world.store.save(
                                TakeRecord(
                                    startedAt: UIWorld.now.addingTimeInterval(Double(index)),
                                    durationMs: 900, rawText: "one more", finalText: "One more.",
                                    mode: .dictate, appName: "Editor"),
                                audioData: nil)
                            times.append(
                                Self.ms {
                                    model.reload()
                                    Self.turn(host)
                                })
                        }
                        print(
                            "BENCH a take ends, window on \(page), \(model.rows.count) rows | \(Self.shown(times))"
                        )
                    }
                }
            }
        }

        private static func word(_ index: Int) -> String {
            let words = [
                "the", "plan", "is", "to", "move", "this", "over", "and", "then", "we", "can",
                "look", "at", "what", "it", "does", "when", "people", "ask",
            ]
            return words[(index * index + index / 7) % words.count]
        }

        private static func shown(_ times: [Double]) -> String {
            let sorted = times.sorted()
            return String(
                format: "median %.1f max %.1f ms", sorted[sorted.count / 2],
                sorted[sorted.count - 1])
        }

        private static func ms(_ body: () -> Void) -> Double {
            let took = clock.measure(body).components
            return Double(took.seconds) * 1e3 + Double(took.attoseconds) / 1e15
        }

        // ADR 0013 D253
        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
        }
    }
}
