import AppKit
import AwaazCore
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Drawn app icons")
    struct DrawnAppIconTests {
        // ADR 0013 D438
        @Test func theSnapshotWorldNeverAsksTheMacForAnAppIcon() async throws {
            var settings = UIWorld.settings
            settings.neverMute = [.init(bundleID: E2EFixture.faceTime.bundleID, name: "FaceTime")]
            settings.callRules = [E2EFixture.safari.bundleID: .always]
            try await UIWorld.run(settings: settings) { world in
                for page in [Page.today, .takes, .meetings] {
                    world.appState.page = page
                    draw(world)
                }
                for tab in [SettingsTab.microphone, .meetings] {
                    world.defaults.set(tab.rawValue, forKey: SettingsKey.settingsTab)
                    world.appState.page = .settings
                    draw(world)
                }
                let shown = Set(DrawnAppIcons.set.keys)
                #expect(world.icons.asked.isSuperset(of: shown))
                #expect(Set(AppIconLookup.icons.keys).isDisjoint(with: world.icons.asked))
            }
        }

        @Test func anAppOutsideTheDrawnSetShowsNoIcon() async throws {
            try await UIWorld.run(seeded: false) { world in
                #expect(world.icons.source.icon(for: "com.example.nowhere") == nil)
                #expect(world.icons.source.icon(for: E2EFixture.messages.bundleID) != nil)
                #expect(AppIconLookup.icons["com.example.nowhere"] == nil)
            }
        }

        private func draw(_ world: UIWorld) {
            _ = Offscreen.image(
                world.environment(MainWindow()), size: .fixed(Snapshots.WindowSize.standard.size),
                appearance: .light)
        }
    }
}
