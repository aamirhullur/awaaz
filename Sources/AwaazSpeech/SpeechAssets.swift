import Foundation
import Speech
import os

/// The speech models `AssetInventory` manages, by locale.
public struct SpeechAssets: Sendable {
    public init() {}

    /// Whether the model for the closest supported locale is usable now.
    ///
    /// `AssetInventory` reports `.installed` only for locales this app has reserved, so a model macOS already has (one in `installedLocales`) counts as installed here too; `install` reserves it.
    public static func status(locale: Locale) async -> SpeechAssetStatus {
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            return .unsupported
        }
        let status = SpeechAssetStatus(
            await AssetInventory.status(forModules: [transcriber(for: resolved)]))
        guard status == .notInstalled else { return status }
        let wanted = resolved.identifier(.bcp47)
        let present = await SpeechTranscriber.installedLocales.contains {
            $0.identifier(.bcp47) == wanted
        }
        return present ? .installed : .notInstalled
    }

    /// Downloads the model when macOS lacks it, then reserves the locale so the system keeps the model for this app. Fast when the model is present; call it once per chosen locale.
    public static func install(locale: Locale) async throws(RecognitionError) {
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw .localeUnsupported(locale)
        }
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [
                transcriber(for: resolved)
            ]) {
                Log.speech.info("downloading speech assets for \(resolved.identifier)")
                try await request.downloadAndInstall()
            }
            try await AssetInventory.reserve(locale: resolved)
            Log.speech.info("speech assets for \(resolved.identifier) installed and reserved")
        } catch {
            Log.speech.error("speech asset install for \(resolved.identifier) failed: \(error)")
            throw .installFailed(resolved, String(describing: error))
        }
    }

    /// Reserves `resolved` for this app when the app has not yet: `status` counts a model macOS
    /// already has as installed, but a session on a locale the app never reserved fails with
    /// "Cannot use modules with unallocated locales". Awaaz Dev hit it on 2026-10-02: its first
    /// launch found the model on the Mac, so the guided take never ran `install`. No download;
    /// a no-op once reserved.
    static func ensureReserved(_ resolved: Locale) async throws(RecognitionError) {
        let wanted = resolved.identifier(.bcp47)
        let reserved = await AssetInventory.reservedLocales.contains {
            $0.identifier(.bcp47) == wanted
        }
        guard !reserved else { return }
        do {
            try await AssetInventory.reserve(locale: resolved)
            Log.speech.notice("reserved the speech model for \(resolved.identifier)")
        } catch {
            throw .installFailed(resolved, String(describing: error))
        }
    }

    /// Every locale the transcriber can work in, installed or not.
    public static func supportedLocales() async -> [Locale] {
        await SpeechTranscriber.supportedLocales
    }

    /// The locales whose models are installed right now.
    public static func installedLocales() async -> [Locale] {
        await SpeechTranscriber.installedLocales
    }

    /// The transcriber configuration every session uses, so asset status matches what `start`
    /// needs. `fastResults` false drops the option that trades accuracy for latency, for
    /// comparing the two on the same audio.
    static func transcriber(for locale: Locale, fastResults: Bool = true) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: fastResults ? [.volatileResults, .fastResults] : [.volatileResults],
            attributeOptions: [])
    }
}
