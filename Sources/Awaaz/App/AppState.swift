import AppKit
import AwaazAudio
import AwaazCore
import AwaazParakeet
import AwaazSpeech
import AwaazStore
import Foundation
import Observation
import os

/// Root state for the menu bar, windows and the preview panel. Created once by `AwaazApp`: opens
/// the store, keeps the settings saved, and hands both to the coordinator. The offscreen UI
/// tests make their own with `init(offscreen:)`, which starts nothing.
@Observable
final class AppState {
    /// Everything the person can change, saved on every change and pushed to the coordinator.
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            settings.save(to: defaults)
            apply(settings)
            if settings.keepTakes != oldValue.keepTakes {
                pruner.prune()
            }
            // The Globe key row counts only for Fn, so the nudge follows the hotkey.
            if settings.hotkey != oldValue.hotkey {
                Task { await refreshPermissions() }
            }
        }
    }
    /// Whether the menu offers the lab: Awaaz Dev only.
    static let hasLab = AppFlavor.current != .prod

    /// Lab switches earlier builds kept, now settings or gone: cleared at launch.
    static let retiredLabKeys = [
        "lab.earlyWords", "lab.rollingPass", "lab.tapToggles", "lab.unifiedLatency",
        "lab.unifiedLatencyMoved",
    ]

    /// Whether screenshots and recordings can see the pill, from the menu, to capture a bug: on
    /// until turned off, across launches. Awaaz Dev's pill is always capturable.
    var pillInScreenshots = false {
        didSet {
            defaults.set(pillInScreenshots, forKey: Self.pillInScreenshotsKey)
            previewPanel?.allowCapture(pillInScreenshots)
        }
    }
    static let pillInScreenshotsKey = "pillInScreenshots"

    /// Whether takes paste, from the next take: Awaaz Dev's lab turns it off to run beside
    /// another dictation app on the same shortcut, where that app pastes and both keep their takes.
    var pastesTakes =
        !AppState.hasLab
        || UserDefaults.standard.object(forKey: AppState.pastesKey) as? Bool ?? true
    {
        didSet {
            UserDefaults.standard.set(pastesTakes, forKey: Self.pastesKey)
            coordinator.pastes = pastesTakes
        }
    }
    static let pastesKey = "lab.pastes"

    /// Pause Listening: the hotkey is ignored while this is on.
    var isPaused = false {
        didSet { coordinator.isPaused = isPaused }
    }
    /// The window's page in front, remembered so the window reopens where it was.
    var page = Page.fresh {
        didSet {
            guard page != oldValue else { return }
            page.save(to: defaults)
        }
    }
    /// The profile the Apps page opens on next, set by a take's profile chip; the page clears it
    /// once it has shown it.
    var appsProfileID: String?
    /// Whether any of the three grants is missing, or the Globe key still acts on its own while
    /// the hotkey is Fn; the menu offers Grant Permissions until none is.
    private(set) var permissionsMissing = false
    /// Why history is unavailable, for the menu's status line.
    private(set) var storeError: String?
    /// Where the key that seals the store is kept, once the store is open; the Privacy page
    /// names it.
    private(set) var custody: StoreOpener.Custody?
    /// Whether Option was held when a menu last opened; the menu bar menu shows its debug item
    /// then. Set at every menu opening, which also makes the menu's body be built again.
    private(set) var optionHeldAtMenuOpen = false
    /// A window the shell should open, by `WindowID`; set by windows that cannot open a scene.
    var windowRequest: String?
    /// A shorter Keep takes for that would delete takes, waiting on the History tab's question.
    var keepTakesQuestion: KeepTakesQuestion?
    /// Opens the one window and brings it to the front; the menu bar label, the one view alive
    /// from launch, hands this over as soon as it has a scene environment to open with.
    @ObservationIgnored var openMainWindow: (@MainActor () -> Void)?
    let preview = PreviewModel()
    let permissions = PermissionsModel()
    /// The menu bar and Dock icons, the app's one `Presence` unless offscreen.
    let presence: Presence
    /// Where the settings and the page are kept: the standard defaults, or a test's own.
    @ObservationIgnored let defaults: UserDefaults
    /// Whether this state only renders views for the offscreen UI tests: no store of the
    /// person's, no grants read, no hotkey, no panel.
    @ObservationIgnored let isOffscreen: Bool
    /// The connected microphones now, and as they change, for the Microphone settings.
    @ObservationIgnored var microphones: () -> [AudioDevice] = { AudioDevices.inputs() }
    @ObservationIgnored var microphoneChanges: () -> AsyncStream<[AudioDevice]> = {
        AudioDevices().changes()
    }
    /// The store folder the Privacy page names in place of the open store's, offscreen.
    @ObservationIgnored private var shownStoreDirectory: URL?
    let profiles = ProfilesModel()
    let history: HistoryModel
    let vocabulary = VocabularyModel()
    let coordinator: TakeCoordinator
    /// Keep takes for, applied to the store.
    @ObservationIgnored let pruner = TakePruner()
    @ObservationIgnored private let previewPanel: PreviewPanel?
    @ObservationIgnored private var onboardingWindow: OnboardingWindow?
    @ObservationIgnored private var demo: PreviewDemo?
    @ObservationIgnored private var menuObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var quitObserver: (any NSObjectProtocol)?

    /// What the menu bar icon shows: missing permissions first, then the coordinator's state,
    /// then Pause Listening.
    var status: AppStatus {
        AppStatus(
            permissionsMissing: permissionsMissing, activity: coordinator.activity,
            isPaused: isPaused)
    }

    /// The error for the menu's status line, if any.
    var errorMessage: String? {
        if case .error(let message) = coordinator.activity { return message }
        return storeError
    }

    /// Whether the English model is loaded, for the menu's status line; nil in a build without
    /// it. An English take pressed while it prepares is refused and says so.
    var englishModel: UnifiedRecognizer.Readiness?
    /// The English model's download, in a build that downloads it.
    let englishDownload: EnglishDownload
    /// The English recognizer: the bundle's or the downloaded model's, nil until one is here.
    @ObservationIgnored private var unified: UnifiedRecognizer?
    /// Routes each take to Unified or Apple's recognizer; a downloaded model joins it once it
    /// has loaded.
    @ObservationIgnored private var router: RoutedRecognizer?

    /// Mirrors the English model's state into `englishModel`.
    private func watchEnglishModel(_ unified: UnifiedRecognizer) {
        Task { [weak self] in
            for await state in await unified.readinessUpdates() {
                guard let self else { return }
                englishModel = state
            }
        }
    }

    init() {
        let settings = Settings.load(
            from: .standard, fallback: AppFlavor.current.defaultSettings)
        self.settings = settings
        defaults = .standard
        for key in Self.retiredLabKeys { defaults.removeObject(forKey: key) }
        isOffscreen = false
        presence = .shared
        page = Page.load(from: .standard)
        history = HistoryModel(profiles: profiles)
        previewPanel = PreviewPanel(model: preview, capturable: Self.previewDemoAtLaunch)
        // A build with Unified's models (both apps, unless built without models) hears English
        // with it, preview and paste from one model, and every other language with Apple's. A
        // build that downloads the model hears English with Apple's until it has loaded.
        unified = EnglishModels.recognizer
        englishDownload = EnglishDownload(
            location: EnglishModels.atLaunch, downloads: EnglishModels.downloads,
            downloader: EnglishModels.downloader())
        let router = RoutedRecognizer(apple: AppleSpeechRecognizer(), unified: unified)
        self.router = router
        var parts = TakeCoordinator.Parts()
        parts.recognizer = router
        if let root = E2EMode.root {
            parts.e2e(root: root, heard: E2EMode.heard())
        }
        coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: vocabulary, profiles: profiles,
            settings: settings, parts: parts)
        coordinator.pastes = pastesTakes
        wirePruner()
        apply(settings)
        watchMenuOpenings()
        stopWatchingFieldsAtQuit()
        if runLaunchDemo() || runReplay() { return }
        openStore()
        englishDownload.installed = { [weak self] directory in
            self?.loadDownloadedModel(from: directory)
        }
        if OnboardingModel.isCompleted || E2EMode.isActive {
            englishDownload.start()
        }
        if let unified {
            let latency = UnifiedLatency.standard
            let rolls = settings.hearsLongTakesAsYouGo
            watchEnglishModel(unified)
            // User-initiated: the Neural Engine compiles a new model at its client's priority,
            // and a first compile at utility took minutes under load (2026-10-20).
            Task(priority: .userInitiated) {
                await unified.setRollingPass(rolls)
                await unified.setLatency(latency)
                await unified.warmUp()
            }
        }
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
        // Observers do not run in an initializer, so the panel is told here.
        previewPanel?.allowCapture(pillInScreenshots)
        coordinator.startHotkey()
        // An E2E run's hotkey hears only its harness; it never takes the global shortcuts, and
        // asks for no grant.
        guard !E2EMode.isActive else { return }
        coordinator.startMicrophoneReadiness()
        coordinator.startMutingOtherAudio()
        coordinator.startUndoShortcut()
        coordinator.startCopyShortcut()
        checkPermissionsAtLaunch()
    }

    /// A state for the offscreen UI tests: `settings` kept in `defaults`, the models reading
    /// `store`, a Privacy page that names `storeDirectory` and `custody`, the English model's
    /// download showing `englishDownload`, and nothing started:
    /// no hotkey, shortcut, grant check, preview panel, watchdog or store of the person's. The
    /// presence keeps its settings in `defaults` and never changes the activation policy.
    init(
        offscreen store: TakeStore?, settings: Settings = Settings(), defaults: UserDefaults,
        storeDirectory: URL, custody: StoreOpener.Custody? = .enclave,
        englishDownload: EnglishDownload.Phase = .notNeeded
    ) {
        self.settings = settings
        self.defaults = defaults
        isOffscreen = true
        presence = Presence(defaults: defaults, appliesPolicy: false)
        page = Page.load(from: defaults)
        history = HistoryModel(profiles: profiles)
        previewPanel = nil
        self.englishDownload = EnglishDownload(showing: englishDownload)
        var parts = TakeCoordinator.Parts()
        parts.defaults = defaults
        coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: vocabulary, profiles: profiles,
            settings: settings, parts: parts)
        shownStoreDirectory = storeDirectory
        self.custody = custody
        wirePruner()
        apply(settings)
        coordinator.store = store
        vocabulary.store = store
        profiles.store = store
        history.store = store
        pruner.store = store
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
    }

    /// Starts the English model's download, in a build that downloads it and until it is
    /// here; onboarding's welcome step calls this.
    func startEnglishDownload() {
        guard !isOffscreen else { return }
        englishDownload.start()
    }

    /// Loads the model just downloaded, then hands English takes to it. Until it is ready they
    /// stay with Apple's recognizer rather than being refused through its first compile, which
    /// can take a minute.
    private func loadDownloadedModel(from directory: URL) {
        let loading = UnifiedRecognizer(modelsDirectory: directory)
        let rolls = settings.hearsLongTakesAsYouGo
        let router = router
        // User-initiated, as at launch: the Neural Engine compiles at its client's priority.
        Task(priority: .userInitiated) { [weak self] in
            await loading.setRollingPass(rolls)
            await loading.setLatency(.standard)
            await loading.warmUp()
            guard await loading.currentReadiness == .ready else {
                self?.englishDownload.loadFailed()
                return
            }
            await router?.use(loading)
            guard let self else { return }
            unified = loading
            watchEnglishModel(loading)
            englishDownload.loaded()
            permissions.hearsWithApple = RoutedRecognizer.hearsWithApple(
                permissions.locale, unified: true)
            await refreshPermissions()
        }
    }

    /// Brings up the first launch window: the guided first take until it is completed once,
    /// then Something changed; the menu item, and the launch check.
    func showPermissions() {
        guard !isOffscreen else { return }
        let window = onboardingWindow ?? OnboardingWindow(appState: self)
        onboardingWindow = window
        window.show()
    }

    /// Asks the shell to open the window on the Takes page; the first launch window's Open
    /// Takes.
    func openTakes() {
        page = .takes
        Logger.app.info("open takes: opener \(self.openMainWindow == nil ? "pending" : "ready")")
        if let openMainWindow {
            openMainWindow()
        } else {
            windowRequest = WindowID.main
        }
    }

    /// Re-reads the grants and arms the hotkey once Accessibility is trusted; the permissions
    /// window calls this whenever a row changes.
    func refreshPermissions() async {
        // Offscreen, the test sets the grants it renders.
        guard !isOffscreen else { return }
        await permissions.refresh()
        // The E2E bundle has no grants of its own and never arms the hotkey.
        guard !E2EMode.isActive else { return }
        permissionsMissing = !permissions.allGranted
        if permissions.accessibility == .granted, !coordinator.isHotkeyActive {
            coordinator.startHotkey()
        }
    }

    /// Picks Keep takes for: a longer window, or a shorter one that deletes nothing, applies at
    /// once; a shorter one that would delete takes waits on `keepTakesQuestion`.
    func chooseKeepTakes(_ retention: TakeRetention) {
        guard retention != settings.keepTakes else { return }
        if retention.isShorter(than: settings.keepTakes) {
            let count = pruner.count(for: retention)
            if count > 0 {
                keepTakesQuestion = KeepTakesQuestion(retention: retention, count: count)
                return
            }
        }
        settings.keepTakes = retention
    }

    /// Answers the question: the choice applies, and the takes past it are deleted.
    func confirmKeepTakes(_ question: KeepTakesQuestion) {
        keepTakesQuestion = nil
        settings.keepTakes = question.retention
    }

    /// Forgets every remembered drag offset and puts the panel back at the bottom centre.
    func resetPreviewPosition() {
        PreviewPlacement().reset()
        previewPanel?.place()
    }

    /// Steps the preview through every state with sample text; the debug menu item. Each state
    /// stays up until the next click, the terminal ones included; the click after the last state
    /// hides the panel. A real take puts the holds back.
    func cyclePreviewDemo() {
        if demo == PreviewDemo.cycle.last {
            demo = nil
            preview.autoHides = true
            preview.phase = .idle
            return
        }
        let next = demo?.next ?? .armed
        demo = next
        preview.autoHides = false
        next.apply(to: preview)
    }

    /// Reads Option each time a menu begins tracking, for the menu bar menu's debug item.
    private func watchMenuOpenings() {
        menuObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.optionHeldAtMenuOpen = NSEvent.modifierFlags.contains(.option)
            }
        }
    }

    /// Ends every watch on a pasted field and stops the watcher's thread as the app quits, then
    /// lets Don't keep delete the last take.
    private func stopWatchingFieldsAtQuit() {
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.coordinator.learning.stop()
                self?.pruner.pruneAtQuit()
            }
        }
    }

    /// Hands the pruner what it asks the rest of the app: whether a take is in flight, the
    /// history to read again, and each take as it is stored.
    private func wirePruner() {
        let coordinator = coordinator
        let history = history
        let pruner = pruner
        pruner.isTakeInFlight = { coordinator.hasTakeInFlight }
        pruner.pruned = { history.reload() }
        coordinator.stored = { [weak coordinator] id in
            pruner.stored(id)
            if let store = coordinator?.store {
                E2EMode.noteStoredTakes(in: store)
            }
        }
    }

    private func apply(_ settings: Settings) {
        pruner.retention = settings.keepTakes
        coordinator.settings = settings
        coordinator.tapToggles = settings.tapsToToggle
        if let unified {
            let rolls = settings.hearsLongTakesAsYouGo
            Task { await unified.setRollingPass(rolls) }
        }
        permissions.locale = settings.locale ?? .current
        permissions.hotkey = settings.hotkey
        permissions.hearsWithApple = RoutedRecognizer.hearsWithApple(
            permissions.locale, unified: unified != nil)
    }

    /// Opens the store off the main actor, since the keychain can wait at login, then hands it out.
    private func openStore() {
        Task {
            do {
                let opened = try await StoreOpener.open()
                E2EMode.seedIfFresh(opened.store)
                storeError = nil
                custody = opened.custody
                coordinator.store = opened.store
                vocabulary.store = opened.store
                profiles.store = opened.store
                history.store = opened.store
                pruner.store = opened.store
                pruner.prune()
                E2EMode.noteStoredTakes(in: opened.store)
            } catch {
                storeError = "History is unavailable: \(error)"
                Logger.app.error("store failed to open: \(error)")
            }
        }
    }

    /// Shown at first launch until the flow is completed, and at any launch where a grant is
    /// missing.
    private func checkPermissionsAtLaunch() {
        Task {
            await refreshPermissions()
            if OnboardingFlow.showsAtLaunch(
                permissionsMissing: permissionsMissing, completed: OnboardingModel.isCompleted,
                launch: OnboardingLaunch.current)
            {
                showPermissions()
            }
        }
    }

    /// `--preview-demo <state>` shows one state for a few seconds and quits, for screenshots;
    /// `--preview-demo take` plays a whole take, dispatching 200 pt below the panel, and quits.
    /// Returns whether the demo took over the launch.
    private func runLaunchDemo() -> Bool {
        guard let name = Self.argument(after: "--preview-demo"),
            let demo = PreviewDemo(rawValue: name)
        else { return false }
        if demo == .take, let panel = previewPanel {
            let take = PreviewDemoTake {
                let center = panel.cardCenter
                return CGPoint(x: center.x, y: center.y - Self.demoDispatchDrop)
            }
            let preview = preview
            Task {
                try? await Task.sleep(for: Self.demoTakeLead)
                await take.run(on: preview)
                NSApplication.shared.terminate(nil)
            }
            return true
        }
        preview.autoHides = false
        demo.apply(to: preview)
        Task {
            try? await Task.sleep(for: Self.launchDemoHold)
            preview.phase = .idle
            NSApplication.shared.terminate(nil)
        }
        return true
    }

    /// `--replay <audio file>` runs the pipeline on the file, through the engine a take in its
    /// language uses, prints the final text and quits; `--transcribe <audio file>` prints the raw
    /// transcript only and stores nothing, with `--accurate` (no fast results), `--engine
    /// dictation` or `dictation-accent` (the older module, with its heavy accent hint), `--engine
    /// unified` (Unified as a take hears it), `--locale <id>` and `--vocabulary <a,b,c>` (hints
    /// as a dictionary gives them) to compare engines on the same audio; `--export-takes
    /// <folder>` decrypts every take into the folder and quits; `--transcribe-list <file>` runs
    /// every audio file listed in it through one Unified recognizer, as a session's takes reuse
    /// its models; with `--engine unified` or a list, `--streaming-only` leaves the whole-take
    /// pass out. Returns whether one took over the launch.
    private func runReplay() -> Bool {
        if let list = Self.argument(after: "--transcribe-list") {
            let locale =
                Self.argument(after: "--locale").map(Locale.init(identifier:)) ?? settings.locale
                ?? .current
            let latency = Self.argument(after: "--latency").flatMap(UnifiedLatency.init)
            Task {
                exit(
                    await Replay.transcribeUnifiedList(
                        list: URL(filePath: list), locale: locale,
                        realtime: CommandLine.arguments.contains("--realtime"), latency: latency))
            }
            return true
        }
        if let path = Self.argument(after: "--transcribe") {
            let engineName = Self.argument(after: "--engine")
            let engine: AppleSpeechRecognizer.FilePassEngine =
                switch engineName {
                case "dictation": .dictation(atypicalSpeech: false)
                case "dictation-accent": .dictation(atypicalSpeech: true)
                default: .transcriber(fastResults: !CommandLine.arguments.contains("--accurate"))
                }
            let file = URL(filePath: path)
            let locale =
                Self.argument(after: "--locale").map(Locale.init(identifier:)) ?? settings.locale
                ?? .current
            let vocabulary =
                Self.argument(after: "--vocabulary")?.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces)
                } ?? []
            let latency = Self.argument(after: "--latency").flatMap(UnifiedLatency.init)
            let updatesFile = Self.argument(after: "--updates").map { URL(filePath: $0) }
            Task {
                if engineName == "unified" {
                    exit(
                        await Replay.transcribeUnified(
                            file: file, locale: locale,
                            realtime: CommandLine.arguments.contains("--realtime"),
                            latency: latency, updatesFile: updatesFile))
                }
                exit(
                    await Replay.transcribe(
                        file: file, locale: locale, engine: engine, vocabulary: vocabulary))
            }
            return true
        }
        if let seconds = Self.argument(after: "--listen").flatMap(Double.init) {
            let settings = settings
            let url = Self.argument(after: "--listen-save").map { URL(filePath: $0) }
            let takes = Self.argument(after: "--listen-takes").flatMap { Int($0) } ?? 1
            Task {
                exit(
                    await ListenCheck.run(
                        seconds: seconds, takes: takes, settings: settings, saveTo: url))
            }
            return true
        }
        if CommandLine.arguments.contains("--prewarm") {
            let latency = UnifiedLatency.standard
            Task(priority: .userInitiated) { exit(await Prewarm.run(latency: latency)) }
            return true
        }
        if let path = Self.argument(after: "--export-takes") {
            Task { exit(await Replay.exportTakes(to: URL(filePath: path))) }
            return true
        }
        if let path = Self.argument(after: "--export-vocabulary") {
            Task { exit(await VocabularySync.export(to: URL(filePath: path))) }
            return true
        }
        if let path = Self.argument(after: "--remove-words") {
            Task { exit(await VocabularySync.removingWords(listedIn: URL(filePath: path))) }
            return true
        }
        if let path = Self.argument(after: "--import-vocabulary") {
            Task { exit(await VocabularySync.importing(from: URL(filePath: path))) }
            return true
        }
        let screenFile = Self.argument(after: "--screen-text").map { URL(filePath: $0) }
        if let seconds = Self.argument(after: "--read-screen").flatMap(Double.init) {
            let heard = Self.argument(after: "--heard")
            Task {
                exit(
                    await ScreenCheck.run(
                        after: seconds, heard: heard, screenFile: screenFile,
                        saveTo: Self.argument(after: "--screen-out").map { URL(filePath: $0) }))
            }
            return true
        }
        guard let path = Self.argument(after: "--replay") else { return false }
        let settings = settings
        let target = Self.replayTarget(bundleID: Self.argument(after: "--replay-app"))
        Task {
            let code = await Replay.run(
                file: URL(filePath: path), settings: settings, target: target,
                screenFile: screenFile)
            exit(code)
        }
        return true
    }

    /// The app a replay writes as: the one with `bundleID`, named as Finder names it, or Replay.
    private static func replayTarget(bundleID: String?) -> Replay.Target {
        guard let bundleID else { return Replay.Target(bundleID: nil, name: "Replay") }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            FileManager.default.displayName(atPath: $0.path(percentEncoded: false))
                .replacing(".app", with: "")
        }
        return Replay.Target(bundleID: bundleID, name: name ?? bundleID)
    }

    /// The store's directory, where every take and its audio live.
    var storeDirectory: URL {
        shownStoreDirectory ?? history.store?.directory ?? StoreOpener.directory
    }

    /// Whether `--open takes` asked for the window at launch, for screenshots. It opens on the
    /// remembered page, so a screenshot of another page sets `Page` in defaults first.
    static var opensWindowAtLaunch: Bool {
        argument(after: "--open") == "takes"
    }

    /// `--preview-demo` is a screenshot run, so the panel lets screenshots see it.
    static var previewDemoAtLaunch: Bool {
        argument(after: "--preview-demo") != nil
    }

    /// Whether this launch runs one job and quits, with no menu bar icon: a replay, a file
    /// transcription, an export, a vocabulary import or a model prewarm.
    static var isHeadlessLaunch: Bool {
        // A batch run (--transcribe-list) loads the models on the main thread, which the hang
        // watchdog of a full launch took for a freeze and restarted (2026-10-29).
        [
            "--replay", "--transcribe", "--transcribe-list", "--listen", "--export-takes",
            "--export-vocabulary", "--import-vocabulary", "--remove-words", "--read-screen",
        ]
        .contains { argument(after: $0) != nil } || CommandLine.arguments.contains("--prewarm")
    }

    /// `--history-day <offset>` moves the Takes page's day line at launch, for screenshots of
    /// other days.
    static var historyDayOffsetAtLaunch: Int? {
        argument(after: "--history-day").flatMap { Int($0) }
    }

    /// `--fix-word <words>` selects those words in the first take the Takes page shows and opens
    /// the Always write as popover on them, for screenshots.
    static var fixWordAtLaunch: String? {
        argument(after: "--fix-word")
    }

    static func argument(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1)
        else { return nil }
        return arguments[index + 1]
    }

    private static let launchDemoHold: Duration = .seconds(3)
    /// The pause before the demo take starts, so the app has settled when screenshots begin.
    private static let demoTakeLead: Duration = .seconds(1)
    /// How far below the panel the demo take's dispatch goes.
    private static let demoDispatchDrop: CGFloat = 200
}
