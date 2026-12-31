import AwaazCore
import AwaazSpeech
import Foundation
import Observation

// ADR 0011 D184
@Observable
final class OnboardingModel {
    static var isCompleted: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.onboardingCompleted)
    }

    var flow = OnboardingFlow(mode: .firstLaunch)
    let appState: AppState
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored private var takeBaseline: UUID?
    @ObservationIgnored private var arrivedAt = Date.distantFuture
    let recorder = HotkeyRecorderModel()
    // ADR 0011 D186
    private var speechDownloadsStarted: Set<Locale> = []

    init(appState: AppState) {
        self.appState = appState
    }

    var permissions: PermissionsModel {
        appState.permissions
    }

    var hotkey: Settings.Hotkey {
        appState.settings.hotkey
    }

    var toggles: Bool {
        appState.settings.tapsToToggle
    }

    var grants: OnboardingGrants {
        OnboardingGrants(
            microphone: flow.isSample || permissions.microphone == .granted,
            accessibility: flow.isSample || permissions.accessibility == .granted,
            hotkey: hotkey, globeKey: permissions.globeKey, speech: permissions.speech,
            hearsWithApple: permissions.hearsWithApple)
    }

    var canContinue: Bool {
        flow.canContinue(grants)
    }

    func begin(launch: OnboardingLaunch?) {
        flow = OnboardingFlow.start(launch: launch, completed: Self.isCompleted)
        speechDownloadsStarted = []
        // ADR 0011 D185
        if !flow.isSample {
            appState.startEnglishDownload()
        }
        arrived()
    }

    // ADR 0010 D61
    func refresh() async {
        await appState.refreshPermissions()
        flow.note(grants)
        if flow.step == .permissions {
            startSpeechDownload()
        }
    }

    func advance() {
        guard flow.advance(grants) else { return }
        arrived()
    }

    func back() {
        flow.back()
        arrived()
    }

    func skip() {
        flow.skip()
    }

    func finish() {
        if flow.marksCompleted {
            UserDefaults.standard.set(true, forKey: SettingsKey.onboardingCompleted)
        }
        close()
    }

    func openTakes() {
        // ADR 0010 D62
        appState.openTakes()
        finish()
    }

    func switchKey() {
        recorder.toggle(in: appState)
    }

    func historyChanged() {
        guard flow.step == .tryIt else { return }
        let newest = appState.history.rows.first { !$0.isCancelled }
        guard
            OnboardingFlow.isNewTake(
                baseline: takeBaseline, newestID: newest?.id, newestStartedAt: newest?.startedAt,
                arrivedAt: arrivedAt)
        else { return }
        flow.land(take: newest?.finalText)
    }

    // ADR 0010 D63
    func textChanged(from old: String, to new: String) {
        guard flow.step == .tryIt, appState.history.store == nil,
            OnboardingFlow.isFirstText(old: old, new: new)
        else { return }
        flow.land(take: nil)
    }

    var microphoneRow: PermissionRowState {
        if flow.isSample { return .granted("Granted") }
        return switch permissions.microphone {
        case .unknown: .checking
        case .granted: .granted("Granted")
        case .notDetermined:
            .action("Allow", prominent: true) { [self] in
                Task {
                    await permissions.requestMicrophone()
                    await refresh()
                }
            }
        case .denied:
            .action("Open System Settings", prominent: false, permissions.openMicrophoneSettings)
        }
    }

    var accessibilityRow: PermissionRowState {
        if flow.isSample { return .granted("Granted") }
        return switch permissions.accessibility {
        case .unknown: .checking
        case .granted: .granted("Granted")
        case .notDetermined, .denied:
            if permissions.accessibilityPrompted {
                .action(
                    "Open System Settings", prominent: false,
                    permissions.openAccessibilitySettings)
            } else {
                .action("Allow", prominent: true) { [self] in
                    permissions.requestAccessibility()
                    Task { await refresh() }
                }
            }
        }
    }

    var globeKeyRow: PermissionRowState {
        permissions.globeKey?.rowState(openSettings: GlobeKeyUsage.openSettings) ?? .checking
    }

    var speechRow: PermissionRowState {
        switch permissions.speech {
        case nil: .checking
        case .installed?: .granted("Installed")
        case .downloading?: .downloading
        case .unsupported?: .unavailable("Not supported")
        case .notInstalled? where !startedSpeechDownload: .checking
        case .notInstalled? where !speechDownloadFailed: .downloading
        case .notInstalled?:
            .action("Download", prominent: false) { [self] in
                speechDownloadsStarted.remove(permissions.locale)
                startSpeechDownload()
            }
        }
    }

    var speechRowTitle: String {
        "Speech model, \(permissions.languageName)"
    }

    var speechRowDetail: String {
        Self.speechRowDetail(permissions.speech, failed: speechDownloadFailed)
    }

    private var startedSpeechDownload: Bool {
        speechDownloadsStarted.contains(permissions.locale)
    }

    private var speechDownloadFailed: Bool {
        startedSpeechDownload && permissions.lastError != nil
    }

    static func speechRowDetail(_ speech: SpeechAssetStatus?, failed: Bool) -> String {
        switch speech {
        case .installed?: "On-device, downloaded once from Apple. No audio is sent anywhere."
        case .unsupported?: "This language has no on-device model."
        case .notInstalled? where failed: "The download did not finish. Download to try again."
        case nil, .downloading?, .notInstalled?: "Downloading from Apple in the background."
        }
    }

    var showsEnglishRow: Bool {
        let download = appState.englishDownload
        guard download.downloads, flow.step == .permissions else { return false }
        return flow.mode == .firstLaunch || download.phase != .ready
    }

    var englishRow: PermissionRowState {
        switch appState.englishDownload.phase {
        case .notNeeded, .ready: .granted("Ready")
        case .waiting: .checking
        case .downloading(let fraction): .progress(fraction)
        case .preparing: .preparing
        case .failed:
            .action("Retry", prominent: false) { [self] in appState.startEnglishDownload() }
        }
    }

    var englishRowDetail: String {
        let download = appState.englishDownload
        return switch download.phase {
        case .notNeeded, .ready: "On this Mac. Nothing you say leaves it."
        case .failed(let reason): "\(reason) English uses Apple's recogniser until then."
        case .waiting, .downloading, .preparing:
            "Downloading once, \(download.byteCount.formatted(.byteCount(style: .file))). English uses Apple's recogniser until then."
        }
    }

    private func arrived() {
        switch flow.step {
        case .permissions:
            startSpeechDownload()
        case .tryIt:
            takeBaseline = appState.history.rows.first?.id
            arrivedAt = .now
            Task { await appState.refreshPermissions() }
        case .welcome, .key, .done:
            break
        }
    }

    // ADR 0011 D186
    private func startSpeechDownload() {
        guard !flow.isSample, !startedSpeechDownload, permissions.speech == .notInstalled,
            flow.mode == .firstLaunch || permissions.hearsWithApple
        else { return }
        speechDownloadsStarted.insert(permissions.locale)
        Task {
            await permissions.installSpeechAssets()
            await appState.refreshPermissions()
        }
    }
}
