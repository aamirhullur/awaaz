import AwaazCore
import Foundation
import Testing

@testable import Awaaz

extension OffscreenUI {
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

        // ADR 0010 D96
        @Test func generalMenuBarHeld() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInDock = false
                world.defaults.set(SettingsTab.general.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "general-menuBarHeld")
            }
        }

        // ADR 0010 D97
        @Test func generalDockHeld() async throws {
            try await UIWorld.run { world in
                world.appState.presence.showsInMenuBar = false
                world.defaults.set(SettingsTab.general.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "general-dockHeld")
            }
        }

        // ADR 0013 D296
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
