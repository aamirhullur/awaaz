import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D290
    @MainActor
    @Suite("Menu bar snapshots")
    struct MenuBarSnapshots {
        static let statuses: [AppStatus] = [
            .idle, .listening, .writing, .paused, .recording, .attention, .error,
        ]

        @Test func statuses() {
            let strip = HStack(spacing: 14) {
                ForEach(Self.statuses, id: \.self) { status in
                    MenuBarStatusIcon(status: status, flavor: .prod)
                }
                MenuBarStatusIcon(status: .paused, flavor: .dev)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Snapshots.assertScreens(
                strip, size: .fixed(CGSize(width: 300, height: 28)), named: "menuBar-statuses")
        }
    }
}
