import AwaazCore
import AwaazSpeech
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite struct PermissionsModelTests {
    private static func permissions(
        speech: SpeechAssetStatus?, locale: String, unified: Bool
    ) -> PermissionsModel {
        let permissions = PermissionsModel()
        permissions.show(
            microphone: .granted, accessibility: .granted, speech: speech, supportedLocales: [],
            globeKey: .doNothing)
        permissions.locale = Locale(identifier: locale)
        permissions.hearsWithApple = RoutedRecognizer.hearsWithApple(
            permissions.locale, unified: unified)
        return permissions
    }

    // ADR 0010 D93
    @Test("Apple's model is needed only for a language Apple's recognizer hears")
    func speechModelOnlyWhenUsed() {
        #expect(Self.permissions(speech: .notInstalled, locale: "en_US", unified: true).allGranted)
        #expect(
            !Self.permissions(speech: .notInstalled, locale: "en_US", unified: false).allGranted)
        #expect(!Self.permissions(speech: .notInstalled, locale: "es_ES", unified: true).allGranted)
        #expect(Self.permissions(speech: .installed, locale: "es_ES", unified: true).allGranted)
    }

    @Test("Something changed shows no speech row for a model no take uses")
    func noRowForAnUnusedModel() {
        let flow = OnboardingFlow(mode: .somethingChanged)
        var grants = OnboardingGrants(
            microphone: true, accessibility: true, hotkey: .fnGlobe, globeKey: .doNothing,
            speech: .notInstalled, hearsWithApple: false)
        #expect(!flow.showsSpeechRow(grants))
        grants.hearsWithApple = true
        #expect(flow.showsSpeechRow(grants))
    }
}
