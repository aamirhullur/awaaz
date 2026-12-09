import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    // ADR 0013 D290
    @MainActor
    @Suite("Menu bar snapshots")
    struct MenuBarSnapshots {
        static let statuses: [AppStatus] = [
            .idle, .listening, .writing, .paused, .attention, .error,
        ]

        @Test func statuses() {
            let strip = HStack(spacing: 14) {
                ForEach(Self.statuses, id: \.self) { status in
                    Image(nsImage: status.menuBarImage).renderingMode(.template)
                }
                HStack(spacing: 2) {
                    Image(nsImage: AppStatus.paused.menuBarImage).renderingMode(.template)
                    Text("DEV")
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Snapshots.captureScreens(
                strip, size: .fixed(CGSize(width: 300, height: 28)), named: "menuBar-statuses")
        }
    }
}
