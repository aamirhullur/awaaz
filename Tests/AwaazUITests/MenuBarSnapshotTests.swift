import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// The menu bar icon in every status side by side, then Awaaz Dev's idle icon with DEV, in
    /// light and dark: the template images drawn in the label's colour, as the menu bar tints
    /// them.
    @MainActor
    @Suite("Menu bar snapshots")
    struct MenuBarSnapshots {
        static let statuses: [AppStatus] = [
            .idle, .listening, .writing, .paused, .attention, .error,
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
                strip, size: .fixed(CGSize(width: 260, height: 28)), named: "menuBar-statuses")
        }
    }
}
