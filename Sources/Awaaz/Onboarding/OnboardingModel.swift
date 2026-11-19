import AwaazCore
import AwaazSpeech
import Foundation
import Observation

/// The first launch window's state: the step, the grants (read through `PermissionsModel`), the
/// chosen key, the try-it text and whether the first take has landed. The rules live in
/// `OnboardingFlow`; this wires them to the app.
@Observable
final class OnboardingModel {
    /// Whether the full flow has been completed once, from defaults.
    static var isCompleted: Bool {
        UserDefaults.standard.bool(forKey: SettingsKey.onboardingCompleted)
    }

    var flow = OnboardingFlow(mode: .firstLaunch)
    let appState: AppState
    /// Closes the window; Done, Open Takes, and Done in Something changed.
    @ObservationIgnored var close: () -> Void = {}
    /// History's newest take and the time when the try-it step appeared, to tell a new take
    /// from an old one.
    @ObservationIgnored private var takeBaseline: UUID?
    @ObservationIgnored private var arrivedAt = Date.distantFuture
    /// Records a new key from the key step.
    let recorder = HotkeyRecorderModel()
    /// The speech model download is started once per showing.
    private var startedSpeechDownload = false

    init(appState: AppState) {
        self.appState = appState
    }

    var permissions: PermissionsModel {
        appState.permissions
    }

    var hotkey: Settings.Hotkey {
        appState.settings.hotkey
    }

    /// Whether a tap starts and stops a take, which the steps' words follow.
    var toggles: Bool {
        appState.settings.tapsToToggle
    }

    /// The grants as the rules read them; a sample opening shows both as granted.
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

    // MARK: Showing

    /// Starts a showing of the window at the flow the launch and the defaults call for.
    func begin(launch: OnboardingLaunch?) {
        flow = OnboardingFlow.start(launch: launch, completed: Self.isCompleted)
        startedSpeechDownload = false
        // From the welcome step, so the model downloads while the person grants permissions.
        if !flow.isSample {
            appState.startEnglishDownload()
        }
        arrived()
    }

    /// Reads the grants again, arming the hotkey once Accessibility is in; each time the window
    /// becomes key and after each Allow.
    func refresh() async {
        await appState.refreshPermissions()
        flow.note(grants)
        if flow.step == .permissions {
            startSpeechDownload()
        }
    }

    // MARK: Buttons

    /// Set up and Continue.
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

    /// Done: records the flow as completed, unless it is a sample or Something changed, and
    /// closes the window.
    func finish() {
        if flow.marksCompleted {
            UserDefaults.standard.set(true, forKey: SettingsKey.onboardingCompleted)
        }
        close()
    }

    /// Open Takes: finishes, then asks the shell for the Takes page.
    func openTakes() {
        // The window opens while this one still makes the app active; then this one closes.
        appState.openTakes()
        finish()
    }

    /// Records a new key on the key step, or ends the recording.
    func switchKey() {
        recorder.toggle(in: appState)
    }

    // MARK: The first take

    /// History reloaded while the try-it step shows: a new newest take is the one just made.
    func historyChanged() {
        guard flow.step == .tryIt else { return }
        let newest = appState.history.rows.first
        guard
            OnboardingFlow.isNewTake(
                baseline: takeBaseline, newestID: newest?.id, newestStartedAt: newest?.startedAt,
                arrivedAt: arrivedAt)
        else { return }
        flow.land(take: newest?.finalText)
    }

    /// The field changed: with the store closed no row ever appears, so the first words count.
    func textChanged(from old: String, to new: String) {
        guard flow.step == .tryIt, appState.history.store == nil,
            OnboardingFlow.isFirstText(old: old, new: new)
        else { return }
        flow.land(take: nil)
    }

    // MARK: Rows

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

    /// The Globe key row's live status: Set to Do Nothing with the check, or the way to the
    /// Keyboard pane.
    var globeKeyRow: PermissionRowState {
        permissions.globeKey?.rowState(openSettings: GlobeKeyUsage.openSettings) ?? .checking
    }

    /// The speech model row: a quiet progress row while it downloads, Installed after.
    var speechRow: PermissionRowState {
        switch permissions.speech {
        case nil: .checking
        case .installed?: .granted("Installed")
        case .downloading?: .downloading
        case .unsupported?: .unavailable("Not supported")
        case .notInstalled? where !startedSpeechDownload: .checking
        case .notInstalled? where !speechDownloadFailed: .downloading
        case .notInstalled?:
            // The download failed, so offer it again.
            .action("Download", prominent: false) { [self] in
                startedSpeechDownload = false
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

    /// Whether the download this showing started failed, so the row offers it again.
    private var speechDownloadFailed: Bool {
        startedSpeechDownload && permissions.lastError != nil
    }

    /// The speech row's detail for `speech`, `failed` once the row offers Download again.
    static func speechRowDetail(_ speech: SpeechAssetStatus?, failed: Bool) -> String {
        switch speech {
        case .installed?: "On-device, downloaded once from Apple. No audio is sent anywhere."
        case .unsupported?: "This language has no on-device model."
        case .notInstalled? where failed: "The download did not finish. Download to try again."
        case nil, .downloading?, .notInstalled?: "Downloading from Apple in the background."
        }
    }

    /// Whether the permissions step shows the English model: in a build that downloads it, at
    /// first launch, and in Something changed until it is ready.
    var showsEnglishRow: Bool {
        let download = appState.englishDownload
        guard download.downloads, flow.step == .permissions else { return false }
        return flow.mode == .firstLaunch || download.phase != .ready
    }

    /// The English model's row: its progress, Ready, or Retry after a failure.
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

    // MARK: Arriving

    /// What a step does as it appears: the permissions step starts the model download, the
    /// try-it step arms the hotkey and remembers history's newest take.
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

    /// Starts the download for the chosen language once, in the background; it carries on
    /// through the later steps. A sample opening only shows the row, and Something changed
    /// downloads only a model whose row it shows, so a failure never shows without the row.
    private func startSpeechDownload() {
        guard !flow.isSample, !startedSpeechDownload, permissions.speech == .notInstalled,
            flow.mode == .firstLaunch || permissions.hearsWithApple
        else { return }
        startedSpeechDownload = true
        Task {
            await permissions.installSpeechAssets()
            await appState.refreshPermissions()
        }
    }
}
