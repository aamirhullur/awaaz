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
    struct OpenTakesBenchmark {
        static let clock = ContinuousClock()

        @Test(arguments: [180, 3_200, 12_800]) func aTakeEndsWithTheWindowOpen(
            rows: Int
        ) async throws {
            defer { HistoryView.variant = 0 }
            try await UIWorld.run(seeded: false) { world in
                for index in 0..<rows + 200 {
                    let text = "take \(index) and the plan is to move this over and then look"
                    try world.store.save(
                        TakeRecord(
                            startedAt: UIWorld.now.addingTimeInterval(-Double(index) * 864),
                            durationMs: 9_000, rawText: text, finalText: text, mode: .dictate,
                            appName: "Editor"),
                        audioData: nil)
                }
                let model = world.appState.history
                model.reload()
                model.show(day: UIWorld.now.addingTimeInterval(-Double(rows) * 864), scroll: true)

                var next = 0.0
                for (page, variant) in [
                    (Page.takes, 0), (.takes, 1), (.takes, 2), (.takes, 3), (.today, 0),
                ] {
                    HistoryView.variant = variant
                    world.appState.page = page
                    var opened = 0.0
                    let start = Self.clock.now
                    Offscreen.host(
                        world.environment(MainWindow()),
                        size: .fixed(CGSize(width: 1340, height: 780)), appearance: .dark
                    ) { host in
                        Self.turn(host)
                        opened = Self.ms(Self.clock.now - start)
                        for short in [false, true] {
                            var model_: [Double] = []
                            var turns: [Double] = []
                            let built = HistoryView.built
                            for _ in 0..<5 {
                                next += 1
                                try? world.store.save(
                                    TakeRecord(
                                        startedAt: UIWorld.now.addingTimeInterval(next),
                                        durationMs: 900, rawText: "one more",
                                        finalText: "One more.", mode: .dictate, appName: "Editor"),
                                    audioData: nil)
                                model_.append(
                                    Self.ms(
                                        Self.clock.measure {
                                            if short {
                                                model.reloadAfterTake()
                                            } else {
                                                model.reload()
                                            }
                                        }))
                                turns.append(Self.ms(Self.clock.measure { Self.turn(host) }))
                            }
                            print(
                                "BENCH open \(page), list \(variant), \(model.rows.count) rows, \(short ? "after" : "before") | model \(Self.shown(model_)) | redraw \(Self.shown(turns)) | row closures a take \((HistoryView.built - built) / 5) | opened in \(Int(opened)) ms"
                            )
                        }

                    }
                }
            }
        }

        private static func shown(_ times: [Double]) -> String {
            let sorted = times.sorted()
            return String(
                format: "median %.1f worst %.1f ms", sorted[sorted.count / 2],
                sorted[sorted.count - 1])
        }

        private static func ms(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds)
                / 1e15
        }

        // ADR 0013 D253
        private static func turn(_ host: NSView) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            host.layoutSubtreeIfNeeded()
        }
    }
}
