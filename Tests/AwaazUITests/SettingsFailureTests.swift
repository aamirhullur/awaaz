import AwaazCore
import AwaazSpeech
import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Settings failures")
    struct SettingsFailures {
        private static let french = Locale(identifier: "fr_FR")

        static func failTheInstall(_ world: UIWorld) async {
            world.appState.permissions.speechModels = .init(
                install: { locale throws(RecognitionError) in
                    throw .installFailed(locale, "offline")
                },
                status: { _ in .notInstalled }, supportedLocales: { UIWorld.locales })
            await world.appState.permissions.installSpeechAssets()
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

        @Test func anotherLanguageClearsTheFailure() async throws {
            var settings = UIWorld.settings
            settings.locale = Self.french
            try await UIWorld.run(settings: settings) { world in
                await Self.failTheInstall(world)
                #expect(world.appState.permissions.lastError != nil)
                world.appState.settings.locale = Locale(identifier: "de_DE")
                #expect(world.appState.permissions.lastError == nil)
            }
        }
    }
}
