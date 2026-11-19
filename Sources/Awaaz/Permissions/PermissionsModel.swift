import AVFoundation
import AppKit
import ApplicationServices
import AwaazCore
import AwaazSpeech
import Observation
import os

/// Reads and requests the three grants the app needs, and reads the Globe key setting the Fn
/// hotkey needs. Refreshed whenever the window becomes key.
@Observable
final class PermissionsModel {
    private(set) var microphone: PermissionStatus = .unknown
    private(set) var accessibility: PermissionStatus = .unknown
    /// The speech model's state for `locale`; nil until the first refresh answers.
    private(set) var speech: SpeechAssetStatus?
    private(set) var supportedLocales: [Locale] = []
    private(set) var lastError: String?
    /// The system shows its Accessibility prompt once; after that the pane is the only way.
    private(set) var accessibilityPrompted = false
    /// What the Globe key does on its own; nil until the first refresh answers.
    private(set) var globeKey: GlobeKeyUsage?
    /// The recognition locale from Settings; AppState keeps it current.
    var locale: Locale = .current
    /// The push-to-talk key from Settings; AppState keeps it current.
    var hotkey: Settings.Hotkey = .fnGlobe
    /// Whether takes in `locale` go to Apple's recognizer, which needs `speech`; AppState keeps it
    /// current. False for English once Parakeet is in.
    var hearsWithApple = true

    private let logger = Logger.app

    /// The language name for the chosen locale, in the person's language.
    var languageName: String {
        let code = locale.language.languageCode?.identifier ?? locale.identifier
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// Whether the Globe key row shows and counts: only while the hotkey uses Fn, since macOS
    /// acts on a bare Globe press whatever the app does with it.
    var showsGlobeKey: Bool {
        Self.showsGlobeKey(hotkey: hotkey)
    }

    /// Whether every row is done: the Done button, and the menu's status line.
    var allGranted: Bool {
        microphone == .granted && accessibility == .granted
            && Self.isSpeechDone(speech: speech, hearsWithApple: hearsWithApple)
            && Self.isGlobeKeyDone(hotkey: hotkey, globeKey: globeKey)
    }

    /// The speech model's share of `allGranted`: installed, or not needed because another
    /// engine hears the language.
    static func isSpeechDone(speech: SpeechAssetStatus?, hearsWithApple: Bool) -> Bool {
        !hearsWithApple || speech == .installed
    }

    static func showsGlobeKey(hotkey: Settings.Hotkey) -> Bool {
        hotkey.usesFn
    }

    /// The Globe key row's share of `allGranted`: done at Do Nothing, ignored unless the hotkey
    /// is Fn, and not done while it has not been read.
    static func isGlobeKeyDone(hotkey: Settings.Hotkey, globeKey: GlobeKeyUsage?) -> Bool {
        !showsGlobeKey(hotkey: hotkey) || globeKey == .doNothing
    }

    /// Sets every grant and reading at once, for a state the offscreen UI tests render
    /// without asking the system.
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
        // AX reports trusted or not; it cannot tell "never asked" from "declined".
        accessibility = AXIsProcessTrusted() ? .granted : .notDetermined
        globeKey = GlobeKeyUsage.current()
        await refreshSpeech()
    }

    func requestMicrophone() async {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        logger.info("microphone request answered granted=\(granted)")
        microphone = PermissionStatus(AVCaptureDevice.authorizationStatus(for: .audio))
    }

    /// Asks macOS to show its Accessibility prompt, which also lists the app in the pane.
    func requestAccessibility() {
        // The literal stands in for kAXTrustedCheckOptionPrompt, a C global Swift 6 will not touch.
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

    /// Downloads the speech model for the chosen locale and reserves it for the app.
    func installSpeechAssets() async {
        lastError = nil
        speech = .downloading
        do {
            try await SpeechAssets.install(locale: locale)
        } catch {
            logger.error("speech asset install failed: \(error)")
            lastError = error.description
        }
        await refreshSpeech()
    }

    private func refreshSpeech() async {
        supportedLocales = await SpeechAssets.supportedLocales()
        speech = await SpeechAssets.status(locale: locale)
    }

    private func open(_ url: String) {
        guard let url = URL(string: url) else { return }
        NSWorkspace.shared.open(url)
    }
}
