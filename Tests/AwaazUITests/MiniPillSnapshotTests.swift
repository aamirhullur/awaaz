import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0011 D357
    @MainActor
    @Suite("Mini pill snapshots")
    struct MiniPillSnapshots {
        @Test func recording() async throws {
            try await UIWorld.run { world in
                await world.appState.meetings.open(world.store)
                await world.appState.record(UIWorld.callApp)
                try #require(world.appState.meetings.recording != nil)
                defer { world.appState.meetings.endAtQuit() }
                let width =
                    Brand.Sidebar.width - Brand.Sidebar.padding.leading
                    - Brand.Sidebar.padding.trailing
                Snapshots.captureScreens(
                    world.environment(MiniPill()).padding(12),
                    size: .fixed(CGSize(width: width + 24, height: 80)), named: "miniPill-recording"
                )
            }
        }
    }
}
