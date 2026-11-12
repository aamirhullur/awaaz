import AwaazCore
import AwaazStore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// Smart landing's surfaces: the pill as a take lands with nothing focused, while it is
    /// carried with its ring full, after a click missed, standing aside, and once a carry ends; and the take's line in Takes.
    @MainActor
    @Suite("Landing snapshots")
    struct LandingSnapshots {
        static let text = "Can awaaz paste into the box when I forget to click it"

        @Test(arguments: [
            ("pointed", PreviewPhase.landed(.pointed)),
            ("remembered", .landed(.remembered(app: "Tern Pad"))),
            ("dropped", .landed(.dropped(app: "Messages"))),
            ("carrying", .carrying),
            ("carryMissed", .carryMissed),
            ("leftOnClipboard", .leftOnClipboard),
        ])
        func pill(name: String, phase: PreviewPhase) async throws {
            try await pill(name: name, phase: phase, aside: false)
        }

        /// A carried take's card standing aside for the box under it: faded, Done with it.
        @Test func carryingStandingAside() async throws {
            try await pill(name: "carryingAside", phase: .carrying, aside: true)
        }

        private func pill(name: String, phase: PreviewPhase, aside: Bool) async throws {
            try await UIWorld.run { _ in
                let model = PreviewModel()
                model.autoHides = false
                model.phase = .listening
                model.setTranscript(committed: Self.text, volatile: "")
                model.phase = phase
                model.standsAside = aside
                // Ahead of now, so the carry's ring is held full whenever the render runs.
                model.carryStartedAt = .distantFuture
                model.isPresented = true
                // The words arrive with a stagger; the render waits until every one has.
                try await Task.sleep(for: .seconds(2))
                Snapshots.assertScreens(
                    PreviewView(model: model).padding(24),
                    size: .width(Brand.Panel.cardWidth + 48), named: "pill-\(name)",
                    testName: "pill(name:phase:)")
            }
        }

        @Test(arguments: [
            ("pointed", Landing.pointed), ("remembered", .remembered(app: "Tern Pad")),
            ("dropped", .dropped(app: "Messages")),
        ])
        func takesLine(name: String, landing: Landing) async throws {
            try await UIWorld.run { world in
                let record = TakeRecord(
                    startedAt: Date(timeIntervalSinceReferenceDate: 783_000_000), durationMs: 4200,
                    rawText: Self.text,
                    finalText: Self.text, mode: .dictate, appBundleID: "com.example.ternpad",
                    appName: "Tern Pad", receipt: Receipt(appName: "Tern Pad", text: Self.text),
                    landing: landing)
                let detail = HistoryDetailView(
                    row: HistoryRow(record), model: world.appState.history,
                    playback: AudioPlayback())
                Snapshots.assertScreens(
                    world.environment(detail.padding(20)), size: .width(620),
                    named: "takes-\(name)")
            }
        }
    }
}
