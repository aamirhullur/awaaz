import AVFoundation
import AppKit
import ApplicationServices
import AwaazCore
import AwaazSpeech
import Observation
import os

@Observable
final class PermissionsModel {
    private(set) var microphone: PermissionStatus = .unknown
    private(set) var accessibility: PermissionStatus = .unknown
    private(set) var speech: SpeechAssetStatus?
    private(set) var supportedLocales: [Locale] = []
    // ADR 0011 D186
    private var speechFailures: [Locale: String] = [:]
    var lastError: String? { speechFailures[locale] }
    // ADR 0010 D71
    private(set) var accessibilityPrompted = false
    private(set) var globeKey: GlobeKeyUsage?
    var locale: Locale = .current
    var hotkey: Settings.Hotkey = .fnGlobe
    // ADR 0002 D9
    var hearsWithApple = true

    struct SpeechModels {
        var install: (Locale) async throws(RecognitionError) -> Void = SpeechAssets.install(locale:)
        var status: (Locale) async -> SpeechAssetStatus = SpeechAssets.status(locale:)
        var supportedLocales: () async -> [Locale] = SpeechAssets.supportedLocales
    }

    @ObservationIgnored var speechModels = SpeechModels()

    private let logger = Logger.app

    var languageName: String {
        let code = locale.language.languageCode?.identifier ?? locale.identifier
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    // ADR 0004 D12
    var showsGlobeKey: Bool {
        Self.showsGlobeKey(hotkey: hotkey)
    }

    var allGranted: Bool {
        microphone == .granted && accessibility == .granted
            && Self.isSpeechDone(speech: speech, hearsWithApple: hearsWithApple)
            && Self.isGlobeKeyDone(hotkey: hotkey, globeKey: globeKey)
    }

    static func isSpeechDone(speech: SpeechAssetStatus?, hearsWithApple: Bool) -> Bool {
        !hearsWithApple || speech == .installed
    }

    static func showsGlobeKey(hotkey: Settings.Hotkey) -> Bool {
        hotkey.usesFn
    }

    static func isGlobeKeyDone(hotkey: Settings.Hotkey, globeKey: GlobeKeyUsage?) -> Bool {
        !showsGlobeKey(hotkey: hotkey) || globeKey == .doNothing
    }

    // ADR 0013 D71
    func show(
        microphone: PermissionStatus, accessibility: PermissionStatus, speech: SpeechAssetStatus?,
        supportedLocales: [Locale], globeKey: GlobeKeyUsage?
    ) {
        self.microphone = microphone
        self.accessibility = accessibility
        self.speech = speech
        self.supportedLocales = supportedLocales
        self.globeKey = globeKey
    }

    func refresh() async {
        microphone = PermissionStatus(AVCaptureDevice.authorizationStatus(for: .audio))
        // ADR 0010 D72
        accessibility = AXIsProcessTrusted() ? .granted : .notDetermined
        globeKey = GlobeKeyUsage.current()
        await refreshSpeech()
    }

    func requestMicrophone() async {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        logger.info("microphone request answered granted=\(granted)")
        microphone = PermissionStatus(AVCaptureDevice.authorizationStatus(for: .audio))
    }

    // ADR 0010 D73
    func requestAccessibility() {
        // ADR 0010 D74
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        accessibilityPrompted = true
        accessibility = trusted ? .granted : .notDetermined
    }

    func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    func installSpeechAssets() async {
        let wanted = locale
        speechFailures[wanted] = nil
        speech = .downloading
        do {
            try await speechModels.install(wanted)
        } catch {
            logger.error("speech asset install failed: \(error)")
            speechFailures[wanted] = error.description
        }
        await refreshSpeech()
    }

    private func refreshSpeech() async {
        supportedLocales = await speechModels.supportedLocales()
        let asked = locale
        speech = await speechModels.status(asked)
        if speech == .installed { speechFailures[asked] = nil }
    }

    private func open(_ url: String) {
        guard let url = URL(string: url) else { return }
        NSWorkspace.shared.open(url)
    }
}
