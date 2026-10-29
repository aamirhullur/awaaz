import AwaazCore
import Foundation
import SwiftUI
import Testing

@testable import Awaaz

extension OffscreenUI {
    /// The English model in a build that downloads it: onboarding's permissions step and
    /// Settings, Models while it downloads, after a failure, and once it is ready, in light and
    /// dark.
    @MainActor
    @Suite("English model snapshots")
    struct EnglishModelSnapshots {
        static func phase(named name: String) -> EnglishDownload.Phase {
            switch name {
            case "downloading": .downloading(0.42)
            case "failed": .failed("No connection. Try again when you are online.")
            default: .ready
            }
        }

        @Test(arguments: ["downloading", "failed", "ready"])
        func onboarding(phase name: String) async throws {
            try await UIWorld.run(englishDownload: Self.phase(named: name)) { world in
                let model = OnboardingModel(appState: world.appState)
                model.flow = OnboardingFlow(
                    mode: .firstLaunch, step: .permissions, isSample: true)
                // Pinned to the window's size, as OnboardingWindow's hosting view is: unpinned,
                // the view's open height grows the render past it.
                Snapshots.assertScreens(
                    world.environment(
                        OnboardingView(model: model)
                            .frame(
                                width: Brand.Window.onboardingSize.width,
                                height: Brand.Window.onboardingSize.height)),
                    size: .fixed(Brand.Window.onboardingSize), named: name)
            }
        }

        @Test(arguments: ["downloading", "failed", "ready"])
        func settings(phase name: String) async throws {
            try await UIWorld.run(englishDownload: Self.phase(named: name)) { world in
                world.defaults.set(SettingsTab.models.rawValue, forKey: SettingsKey.settingsTab)
                world.appState.page = .settings
                Snapshots.assertWindow(world, named: "models-\(name)")
            }
        }
    }
}
