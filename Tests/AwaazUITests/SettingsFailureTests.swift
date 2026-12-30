import AwaazCore
import AwaazSpeech
import AwaazTestSupport
import Foundation
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Settings failures")
    struct SettingsFailures {
        private static let french = Locale(identifier: "fr_FR")
        private static let german = Locale(identifier: "de_DE")

        static func failTheInstall(_ world: UIWorld) async {
            world.appState.permissions.speechModels = .init(
                install: { locale throws(RecognitionError) in
                    throw .installFailed(locale, "offline")
                },
                status: { _ in .notInstalled }, supportedLocales: { UIWorld.locales })
            await world.appState.permissions.installSpeechAssets()
        }

        private final class Asked {
            var languages: [String] = []
        }

        @Test func aFailedSpeechModelInstallSaysSoAndOffersARetry() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                await Self.failTheInstall(world)
                let section = try world.environment(SettingsModelsSection()).inspect()
                #expect(throws: Never.self) {
                    try section.find(textWhere: { text, _ in text.contains("did not finish") })
                }
                let install = try section.find(
                    viewWithAccessibilityIdentifier: "settings.models.install")
                #expect(try install.button().labelView().text().string() == "Retry")
            }
        }

        @Test func anotherLanguageDoesNotShowTheFailure() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                await Self.failTheInstall(world)
                #expect(world.appState.permissions.lastError != nil)
                world.appState.settings.locale = Self.german
                #expect(world.appState.permissions.lastError == nil)
            }
        }

        @Test func retryInstallsAgain() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                await Self.failTheInstall(world)
                let permissions = world.appState.permissions
                let asked = Asked()
                permissions.speechModels = .init(
                    install: { locale throws(RecognitionError) in
                        asked.languages.append(locale.identifier)
                    },
                    status: { _ in .installed }, supportedLocales: { UIWorld.locales })
                try world.environment(SettingsModelsSection()).inspect()
                    .find(viewWithAccessibilityIdentifier: "settings.models.install")
                    .button().tap()
                #expect(await eventually { permissions.speech == .installed })
                #expect(asked.languages == ["fr_FR"])
                #expect(permissions.lastError == nil)
            }
        }

        @Test func aModelInstalledAnotherWayClearsTheFailure() async throws {
            try await UIWorld.run { world in
                await Self.failTheInstall(world)
                let permissions = world.appState.permissions
                #expect(permissions.lastError != nil)
                permissions.speechModels.status = { _ in .installed }
                await permissions.refresh()
                #expect(permissions.lastError == nil)
            }
        }

        @Test func aLateFailureOfTheLastLanguageIsNotShownForTheNewOne() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                let permissions = world.appState.permissions
                permissions.speechModels = .init(
                    install: { [weak app = world.appState] locale throws(RecognitionError) in
                        app?.settings.locale = Self.german
                        throw .installFailed(locale, "offline")
                    },
                    status: { _ in .notInstalled }, supportedLocales: { UIWorld.locales })
                await permissions.installSpeechAssets()
                #expect(permissions.locale == Self.german)
                #expect(permissions.lastError == nil)
            }
        }

        // ADR 0011 D186
        @Test func anotherLanguageStartsItsOwnDownloadInThePermissionsWindow() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                let permissions = world.appState.permissions
                permissions.show(
                    microphone: .granted, accessibility: .granted, speech: .notInstalled,
                    supportedLocales: UIWorld.locales, globeKey: .doNothing)
                let asked = Asked()
                permissions.speechModels = .init(
                    install: { locale throws(RecognitionError) in
                        asked.languages.append(locale.identifier)
                        throw .installFailed(locale, "offline")
                    },
                    status: { _ in .notInstalled }, supportedLocales: { UIWorld.locales })
                let model = OnboardingModel(appState: world.appState)
                model.flow = OnboardingFlow(mode: .firstLaunch, step: .permissions)
                await model.refresh()
                #expect(await eventually { Self.offersDownload(model) })
                world.appState.settings.locale = Self.german
                await model.refresh()
                #expect(
                    await eventually {
                        asked.languages == ["fr_FR", "de_DE"] && Self.offersDownload(model)
                    })
            }
        }

        // ADR 0011 D186
        @Test func aFailedLanguageChosenAgainStillOffersItsDownload() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                let permissions = world.appState.permissions
                permissions.show(
                    microphone: .granted, accessibility: .granted, speech: .notInstalled,
                    supportedLocales: UIWorld.locales, globeKey: .doNothing)
                permissions.speechModels = .init(
                    install: { locale throws(RecognitionError) in
                        throw .installFailed(locale, "offline")
                    },
                    status: { $0 == Self.german ? .installed : .notInstalled },
                    supportedLocales: { UIWorld.locales })
                let model = OnboardingModel(appState: world.appState)
                model.flow = OnboardingFlow(mode: .firstLaunch, step: .permissions)
                await model.refresh()
                #expect(await eventually { Self.offersDownload(model) })
                world.appState.settings.locale = Self.german
                await permissions.refresh()
                await model.refresh()
                #expect(permissions.speech == .installed)
                world.appState.settings.locale = Self.french
                await permissions.refresh()
                await model.refresh()
                #expect(Self.offersDownload(model))
            }
        }

        // ADR 0011 D219
        @Test func aRankedMicrophoneIsNamedWithoutOpeningItsTab() async throws {
            var settings = UIWorld.settings
            settings.microphonePriority = ["airpods-uid"]
            try await UIWorld.run(settings: settings) { world in
                world.appState.microphoneChanges = {
                    AsyncStream { devices in
                        devices.yield(UIWorld.microphones)
                        devices.yield([])
                        devices.finish()
                    }
                }
                world.appState.watchMicrophoneNames()
                #expect(
                    await eventually {
                        world.appState.settings.microphoneNames == ["airpods-uid": "AirPods Pro"]
                    })
            }
        }

        private static func offersDownload(_ model: OnboardingModel) -> Bool {
            if case .action("Download", _, _) = model.speechRow { return true }
            return false
        }
    }
}
