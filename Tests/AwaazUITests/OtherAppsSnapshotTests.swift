import AwaazCore
import AwaazRemote
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Other apps snapshots")
    struct OtherAppsSnapshots {
        static let width: CGFloat = 700

        static func section(_ world: UIWorld) -> some View {
            world.environment(
                VStack(alignment: .leading, spacing: Brand.SettingsPane.cardGap) {
                    OtherAppsSettings()
                }
                .frame(width: width - 40)
                .padding(20)
                .frame(maxHeight: .infinity, alignment: .top))
        }

        @Test func nothingAskedYet() async throws {
            try await UIWorld.run { world in
                Snapshots.captureScreens(
                    Self.section(world), size: .fixed(CGSize(width: Self.width, height: 300)),
                    named: "otherApps-empty")
            }
        }

        @Test func requestsServedAndRefused() async throws {
            var settings = UIWorld.settings
            settings.otherAppsMay = [.hearFiles]
            try await UIWorld.run(settings: settings) { world in
                let start = Date(timeIntervalSinceReferenceDate: 783_000_000)
                let recent = world.appState.recentRequests
                recent.note(Ask(.hearFile, caller: "zsh"), refused: false, at: start)
                recent.note(
                    Ask(.hearFile, caller: "Notewell"), refused: false, at: start + 240)
                recent.note(Ask(.listMeetings, caller: "node"), refused: true, at: start + 600)
                recent.note(Ask(.readMeeting, caller: nil), refused: true, at: start + 660)
                Snapshots.captureScreens(
                    Self.section(world), size: .fixed(CGSize(width: Self.width, height: 470)),
                    named: "otherApps-requests")
            }
        }
    }
}
