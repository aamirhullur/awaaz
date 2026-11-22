import AwaazCore
import AwaazStore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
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
                // ADR 0013 D284
                model.carryStartedAt = .distantFuture
                model.isPresented = true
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
