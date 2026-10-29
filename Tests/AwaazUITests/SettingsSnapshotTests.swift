import AwaazCore
import Foundation
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// The Settings page, every tab, in the main window at the size it opens at and the smallest
    /// it allows, in light and dark.
    @MainActor
    @Suite("Settings snapshots")
    struct SettingsSnapshots {
        @Test(arguments: SettingsTab.allCases)
        func settings(tab: SettingsTab) async throws {
            try await UIWorld.run { world in
                world.defaults.set(tab.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: tab.rawValue)
            }
        }

        /// General with the Dock icon off: Show in menu bar is held on and says why.
        @Test func generalMenuBarHeld() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInDock = false
                world.defaults.set(SettingsTab.general.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "general-menuBarHeld")
            }
        }

        /// General with the menu bar icon off: Show in Dock is held on and says why.
        @Test func generalDockHeld() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInMenuBar = false
                world.defaults.set(SettingsTab.general.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "general-dockHeld")
            }
        }

        /// Microphone with apps that never mute: a system app, a browser with its note, and an
        /// app no longer on this Mac. Apple's own apps, so every Mac draws the same icons.
        @Test func microphoneNeverMute() async throws {
            var settings = UIWorld.settings
            settings.neverMute = [
                .init(bundleID: "com.apple.FaceTime", name: "FaceTime"),
                .init(bundleID: "com.apple.Safari", name: "Safari"),
                .init(bundleID: "com.example.removed", name: "Old Call App"),
            ]
            try await UIWorld.run(settings: settings) { world in
                world.defaults.set(SettingsTab.microphone.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "microphone-neverMute")
            }
        }
    }
}
