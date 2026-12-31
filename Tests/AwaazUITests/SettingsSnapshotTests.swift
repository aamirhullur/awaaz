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

        // ADR 0011 D388
        @Test func meetingsCallRules() async throws {
            var settings = UIWorld.settings
            settings.callRules = [
                "com.apple.FaceTime": .always, "meet": .never, "com.example.gone": .ask,
            ]
            try await UIWorld.run(settings: settings) { world in
                world.defaults.set(SettingsTab.meetings.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "meetings-callRules")
            }
        }

        @Test func modelsInstallFailed() async throws {
            var settings = UIWorld.settings
            settings.locale = Locale(identifier: "fr_FR")
            try await UIWorld.run(settings: settings) { world in
                await SettingsFailures.failTheInstall(world)
                world.defaults.set(SettingsTab.models.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "models-installFailed")
            }
        }

        // ADR 0011 D219
        @Test func microphoneUnplugged() async throws {
            var settings = UIWorld.settings
            settings.microphonePriority = ["usb-uid", "BuiltInMicrophoneDevice", "older-uid"]
            settings.microphoneNames = ["usb-uid": "Studio USB Microphone"]
            try await UIWorld.run(settings: settings) { world in
                world.defaults.set(SettingsTab.microphone.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "microphone-unplugged")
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
