import AppKit
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazParakeet
import AwaazSpeech
import AwaazStore
import Foundation
import Observation
import os

// ADR 0010 D5
@Observable
final class AppState {
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            settings.save(to: defaults)
            apply(settings)
            if settings.keepTakes != oldValue.keepTakes
                || settings.keepMeetings != oldValue.keepMeetings
            {
                pruner.prune()
            }
            // ADR 0010 D6
            if settings.hotkey != oldValue.hotkey {
                Task { await refreshPermissions() }
            }
        }
    }
    static let hasLab = AppFlavor.current != .prod

    // ADR 0010 D7
    static let retiredLabKeys = [
        "lab.earlyWords", "lab.rollingPass", "lab.tapToggles", "lab.unifiedLatency",
        "lab.unifiedLatencyMoved",
    ]

    // ADR 0010 D8
    var pillInScreenshots = false {
        didSet {
            defaults.set(pillInScreenshots, forKey: Self.pillInScreenshotsKey)
            previewPanel?.allowCapture(pillInScreenshots)
        }
    }
    static let pillInScreenshotsKey = "pillInScreenshots"

    // ADR 0005 D1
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

    var isPaused = false {
        didSet { coordinator.isPaused = isPaused }
    }
    var page = Page.fresh {
        didSet {
            guard page != oldValue else { return }
            page.save(to: defaults)
        }
    }
    // ADR 0010 D10
    private(set) var permissionsMissing = false
    private(set) var storeError: String?
    private(set) var custody: StoreOpener.Custody?
    // ADR 0010 D11
    private(set) var optionHeldAtMenuOpen = false
    private(set) var menuOpenedAt = AppClock.now
    // ADR 0011 D383
    private(set) var calendarAccess = CalendarAccess.denied
    // ADR 0010 D12
    var windowRequest: String?
    // ADR 0007 D2
    var keepTakesQuestion: KeepTakesQuestion?
    // ADR 0010 D13
    @ObservationIgnored var openMainWindow: (@MainActor () -> Void)?
    let preview = PreviewModel()
    let permissions = PermissionsModel()
    let presence: Presence
    @ObservationIgnored let defaults: UserDefaults
    // ADR 0013 D13
    @ObservationIgnored let isOffscreen: Bool
    @ObservationIgnored var microphones: () -> [AudioDevice] = { AudioDevices.inputs() }
    @ObservationIgnored var microphoneChanges: () -> AsyncStream<[AudioDevice]> = {
        AudioDevices().changes()
    }
    @ObservationIgnored private var shownStoreDirectory: URL?
    let history = HistoryModel()
    let transcripts = MeetingsModel()
    let vocabulary = VocabularyModel()
    let coordinator: TakeCoordinator
    let meetings: MeetingCoordinator
    // ADR 0017 D39
    let callWatcher: CallWatcher
    // ADR 0017 D63
    let calendars: CalendarModel
    // ADR 0017 D50
    let frontApp: FrontCallApp
    @ObservationIgnored let pruner = TakePruner()
    @ObservationIgnored private let previewPanel: PreviewPanel?
    @ObservationIgnored private var onboardingWindow: OnboardingWindow?
    @ObservationIgnored private var demo: PreviewDemo?
    @ObservationIgnored private var menuObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var opening: Task<TakeStore?, Never>?
    @ObservationIgnored private var launchObserver: NotificationCenter.ObservationToken?
    @ObservationIgnored private var activeObserver: NotificationCenter.ObservationToken?

    // ADR 0010 D14
    var status: AppStatus {
        AppStatus(
            permissionsMissing: permissionsMissing, activity: coordinator.activity,
            isPaused: isPaused)
    }

    var errorMessage: String? {
        if case .error(let message) = coordinator.activity { return message }
        return storeError
    }

    // ADR 0002 D1
    var englishModel: UnifiedRecognizer.Readiness?
    let englishDownload: EnglishDownload
    @ObservationIgnored private(set) var unified: UnifiedRecognizer?
    // ADR 0002 D2
    @ObservationIgnored private var router: RoutedRecognizer?
    @ObservationIgnored private(set) var remoteDoor: RemoteDoor<AppHearing>?
    let recentRequests = RecentRequests()

    private func watchEnglishModel(_ unified: UnifiedRecognizer) {
        Task { [weak self] in
            for await state in await unified.readinessUpdates() {
                guard let self else { return }
                englishModel = state
            }
        }
    }

    convenience init() {
        let settings = Settings.load(
            from: .standard, fallback: AppFlavor.current.defaultSettings)
        for key in Self.retiredLabKeys { UserDefaults.standard.removeObject(forKey: key) }
        // ADR 0002 D3
        let unified = EnglishModels.recognizer
        let router = RoutedRecognizer(apple: AppleSpeechRecognizer(), unified: unified)
        var parts = TakeCoordinator.Parts()
        parts.recognizer = router
        parts.pieces = router
        // ADR 0019 D12
        parts.cutter = EnglishModels.cutter
        var meetingParts = MeetingCoordinator.Parts()
        var callParts = CallWatcher.Parts()
        // ADR 0017 D50
        var frontParts = FrontCallApp.Parts()
        // ADR 0017 D29
        if let root = E2EMode.root {
            parts.e2e(root: root, heard: E2EMode.heard())
            meetingParts.calendar = MeetingFixture.calendar()
            // ADR 0013 D401
            meetingParts.open = { MeetingFixture.open($0, in: root) }
            frontParts = MeetingFixture.frontParts
        } else {
            meetingParts.calendar = SystemCalendar.eventKit
        }
        // ADR 0013 D327
        if MeetingFixture.enabled {
            parts.pieces = MeetingFixture.Speech()
            MeetingFixture.standIn(for: &meetingParts)
            callParts = MeetingFixture.callParts
        }
        // ADR 0017 D54
        callParts.calendar = meetingParts.calendar
        self.init(
            settings: settings, defaults: .standard, presence: .shared,
            englishDownload: EnglishDownload(
                location: EnglishModels.atLaunch, downloads: EnglishModels.downloads,
                downloader: EnglishModels.downloader()),
            unified: unified, isOffscreen: false, parts: parts, meetingParts: meetingParts,
            callParts: callParts, frontParts: frontParts)
        self.router = router
        coordinator.pastes = pastesTakes
        watchMenuOpenings()
        watchCalendarAccess()
        AppDelegate.quit = { [weak self] in await self?.quit() ?? true }
        if runLaunchDemo() || runReplay() { return }
        openStore()
        watchCalls()
        frontApp.follow()
        openDoor(in: StoreOpener.directory)
        englishDownload.installed = { [weak self] directory in
            self?.loadDownloadedModel(from: directory)
        }
        if OnboardingModel.isCompleted || E2EMode.isActive {
            englishDownload.start()
        }
        if let unified {
            let rolls = settings.hearsLongTakesAsYouGo
            watchEnglishModel(unified)
            // ADR 0002 D4
            Task(priority: .userInitiated) {
                await unified.setRollingPass(rolls)
                await unified.warmUp()
            }
        }
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
        // ADR 0010 D15
        previewPanel?.allowCapture(pillInScreenshots)
        coordinator.startHotkey()
        // ADR 0013 D14
        guard !E2EMode.isActive else { return }
        coordinator.startMicrophoneReadiness()
        watchMicrophoneNames()
        coordinator.startMutingOtherAudio()
        coordinator.startUndoShortcut()
        coordinator.startCopyShortcut()
        checkPermissionsAtLaunch()
    }

    // ADR 0013 D15
    convenience init(
        offscreen store: TakeStore?, settings: Settings = Settings(), defaults: UserDefaults,
        storeDirectory: URL, custody: StoreOpener.Custody? = .enclave,
        englishDownload: EnglishDownload.Phase = .notNeeded,
        meetingParts: MeetingCoordinator.Parts = MeetingCoordinator.Parts(),
        remoteFolder: URL? = nil,
        callParts: CallWatcher.Parts = .quiet,
        frontParts: FrontCallApp.Parts = .quiet
    ) {
        var parts = TakeCoordinator.Parts()
        parts.defaults = defaults
        self.init(
            settings: settings, defaults: defaults,
            presence: Presence(defaults: defaults, appliesPolicy: false),
            englishDownload: EnglishDownload(showing: englishDownload), unified: nil,
            isOffscreen: true, parts: parts, meetingParts: meetingParts, callParts: callParts,
            frontParts: frontParts)
        shownStoreDirectory = storeDirectory
        self.custody = custody
        if let remoteFolder { openDoor(in: remoteFolder) }
        coordinator.store = store
        vocabulary.store = store
        history.store = store
        transcripts.store = store
        pruner.store = store
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
        watchCalls()
        frontApp.follow()
    }

    private init(
        settings: Settings, defaults: UserDefaults, presence: Presence,
        englishDownload: EnglishDownload, unified: UnifiedRecognizer?, isOffscreen: Bool,
        parts: TakeCoordinator.Parts, meetingParts: MeetingCoordinator.Parts,
        callParts: CallWatcher.Parts, frontParts: FrontCallApp.Parts
    ) {
        self.settings = settings
        self.defaults = defaults
        self.presence = presence
        self.englishDownload = englishDownload
        self.unified = unified
        self.isOffscreen = isOffscreen
        page = Page.load(from: defaults)
        previewPanel =
            isOffscreen
            ? nil : PreviewPanel(model: preview, capturable: Self.previewDemoAtLaunch)
        coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: vocabulary, settings: settings,
            parts: parts)
        meetings = MeetingCoordinator(takes: coordinator, settings: settings, parts: meetingParts)
        callWatcher = CallWatcher(parts: callParts)
        calendars = CalendarModel(calendar: meetingParts.calendar, open: meetingParts.open)
        frontApp = FrontCallApp(parts: frontParts)
        wirePruner()
        apply(settings)
    }

    private func openDoor(in folder: URL) {
        remoteDoor = RemoteDoor(folder: folder, hearing: AppHearing(app: self))
        remoteDoor?.allowed = settings.otherAppsMay
    }

    func startEnglishDownload() {
        guard !isOffscreen else { return }
        englishDownload.start()
    }

    // ADR 0002 D5
    private func loadDownloadedModel(from directory: URL) {
        let loading = UnifiedRecognizer(modelsDirectory: directory)
        let rolls = settings.hearsLongTakesAsYouGo
        let router = router
        // ADR 0002 D6
        Task(priority: .userInitiated) { [weak self] in
            await loading.setRollingPass(rolls)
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

    // ADR 0010 D16
    func showPermissions() {
        guard !isOffscreen else { return }
        let window = onboardingWindow ?? OnboardingWindow(appState: self)
        onboardingWindow = window
        window.show()
    }

    func openTakes() {
        openWindow(on: .takes)
    }

    func openWindow(on page: Page) {
        self.page = page
        Logger.app.info(
            "open window: opener \(self.openMainWindow == nil ? "pending" : "ready")")
        if let openMainWindow {
            openMainWindow()
        } else {
            windowRequest = WindowID.main
        }
    }

    func refreshPermissions() async {
        // ADR 0013 D16
        guard !isOffscreen else { return }
        await permissions.refresh()
        // ADR 0013 D17
        guard !E2EMode.isActive else { return }
        permissionsMissing = !permissions.allGranted
        if permissions.accessibility == .granted, !coordinator.isHotkeyActive {
            coordinator.startHotkey()
        }
    }

    // ADR 0007 D3
    func chooseKeepTakes(_ retention: TakeRetention) {
        let count = retention.isShorter(than: settings.keepTakes) ? pruner.count(for: retention) : 0
        if count > 0 {
            keepTakesQuestion = KeepTakesQuestion(retention: retention, count: count)
        } else {
            settings.keepTakes = retention
        }
    }

    func confirmKeepTakes(_ question: KeepTakesQuestion) {
        keepTakesQuestion = nil
        settings.keepTakes = question.retention
    }

    func resetPreviewPosition() {
        PreviewPlacement().reset()
        previewPanel?.place()
    }

    // ADR 0011 D1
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

    private func watchMenuOpenings() {
        menuObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.optionHeldAtMenuOpen = NSEvent.modifierFlags.contains(.option)
                self?.menuOpened()
            }
        }
    }

    // ADR 0011 D219
    func watchMicrophoneNames() {
        let changes = microphoneChanges()
        Task { [weak self] in
            for await devices in changes {
                self?.keepMicrophoneNames(devices)
            }
        }
    }

    func keepMicrophoneNames(_ devices: [AudioDevice]) {
        let names = MicrophoneList(
            devices: devices, priority: settings.microphonePriority, names: settings.microphoneNames
        ).rankedNames
        guard names != settings.microphoneNames else { return }
        settings.microphoneNames = names
    }

    // ADR 0010 D102
    func menuOpened() {
        menuOpenedAt = AppClock.now
    }

    // ADR 0017 D39
    // ADR 0003 D207
    var callApps: [CallApp] {
        meetings.recording == nil ? callWatcher.calls.map(CallApp.init) : []
    }

    // ADR 0017 D29
    private func watchCalendarAccess() {
        Task { await refreshCalendarAccess() }
        activeObserver = NotificationCenter.default.addObserver(
            of: NSApplication.self, for: .didBecomeActive
        ) { [weak self] _ in
            Task { await self?.refreshCalendarAccess() }
        }
    }

    func refreshCalendarAccess() async {
        let access = await meetings.calendarAccess()
        if access != calendarAccess {
            calendarAccess = access
            // ADR 0017 D30
            if access == .granted { meetings.matchAgain() }
        }
        // ADR 0017 D63
        if access == .granted { calendars.readAgain() } else { calendars.forget() }
    }

    // ADR 0017 D40
    func answer(_ call: CallWatch.Call, _ answer: AskCards.Answer) {
        switch answer {
        // ADR 0017 D56
        case .keep:
            if callWatcher.takesAlways(call) { settings.callRules[call.ruleKey] = .always }
            callWatcher.keep(call)
        case .notNow:
            if settings.callRules[call.ruleKey] == nil { settings.callRules[call.ruleKey] = .ask }
            callWatcher.answered(call)
        }
    }

    // ADR 0017 D56
    func stopKeeping(_ call: CallWatch.Call) async {
        settings.callRules[call.ruleKey] = .ask
        await stopRecording()
    }

    func record(_ app: CallApp) async {
        await meetings.start(app: app.bundleID, name: app.name)
    }

    // ADR 0017 D50
    func record(_ start: ManualStart) async {
        await meetings.start(start.source)
    }

    // ADR 0017 D39
    private func watchCalls() {
        let callWatcher = callWatcher
        callWatcher.rules = { [weak self] in self?.settings.callRules ?? [:] }
        // ADR 0017 D60
        callWatcher.calendarsOff = { [weak self] in self?.settings.calendarsOff ?? [] }
        callWatcher.meetingRuns = { [weak meetings] in (meetings?.phase ?? .idle) != .idle }
        callWatcher.canStart = { [weak meetings] in meetings?.store != nil }
        callWatcher.starts = { [weak meetings] call in
            await meetings?.start(app: call.bundleID, name: call.appName) ?? false
        }
        let runs = Observations { [weak meetings] in (meetings?.phase ?? .idle) != .idle }
        Task { [weak callWatcher] in
            for await isRunning in runs {
                guard let callWatcher else { return }
                callWatcher.meeting(isRunning: isRunning)
            }
        }
        let rules = Observations { [weak self] in self?.settings.callRules ?? [:] }
        Task { [weak callWatcher] in
            for await _ in rules {
                guard let callWatcher else { return }
                callWatcher.rulesChanged()
            }
        }
        callWatcher.follow()
    }

    func stopRecording() async {
        await meetings.stop()
    }

    // ADR 0017 D30
    func askForCalendar() async {
        calendarAccess = await meetings.askForCalendar()
    }

    // ADR 0017 D68
    func openCalendarSettings() {
        defaults.set(SettingsTab.meetings.rawValue, forKey: SettingsKey.settingsTab)
        openWindow(on: .settings)
    }

    // ADR 0011 D358
    var deleteWaitsForTheCall: Bool {
        meetings.phase != .idle
    }

    func deleteEverything() {
        guard !deleteWaitsForTheCall else { return }
        history.deleteAll()
        transcripts.reload()
    }

    // ADR 0012 D73
    func quit(clock: any Clock<Duration> = ContinuousClock()) async -> Bool {
        // ADR 0005 D2
        coordinator.learning.stop()
        // ADR 0017 D14
        await meetings.drainAtQuit()?.value
        // ADR 0007 D108
        await ExportPanel.archive?.value
        // ADR 0007 D108
        await history.audioRemoval?.value
        meetings.endAtQuit()
        pruner.pruneAtQuit()
        let opening = opening
        return await Quit.close(
            { [weak self] in await opening?.value ?? self?.history.store }, clock: clock)
    }

    private func wirePruner() {
        let coordinator = coordinator
        let history = history
        let pruner = pruner
        pruner.isTakeInFlight = { coordinator.hasTakeInFlight }
        let transcripts = transcripts
        pruner.pruned = {
            history.reload()
            transcripts.reload()
        }
        meetings.ended = { _ in
            pruner.prune()
            history.reload()
        }
        // ADR 0013 D434
        coordinator.stored = { [weak coordinator, weak pruner] id in
            pruner?.stored(id)
            if let store = coordinator?.store {
                E2EMode.noteStoredTakes(in: store)
            }
        }
    }

    private func apply(_ settings: Settings) {
        pruner.retention = settings.keepTakes
        pruner.meetingRetention = settings.keepMeetings
        coordinator.settings = settings
        meetings.settings = settings
        coordinator.tapToggles = settings.tapsToToggle
        if let unified {
            let rolls = settings.hearsLongTakesAsYouGo
            Task { await unified.setRollingPass(rolls) }
        }
        permissions.locale = settings.locale ?? .current
        permissions.hotkey = settings.hotkey
        permissions.hearsWithApple = RoutedRecognizer.hearsWithApple(
            permissions.locale, unified: unified != nil)
        // ADR 0010 D106
        if !settings.otherAppsMay.contains(.meetNames) { meetings.meet.end() }
        remoteDoor?.allowed = settings.otherAppsMay
    }

    // ADR 0007 D4
    private func openStore() {
        opening = Task {
            do {
                let opened = try await StoreOpener.open()
                E2EMode.seedIfFresh(opened.store)
                storeError = nil
                custody = opened.custody
                coordinator.store = opened.store
                vocabulary.store = opened.store
                history.store = opened.store
                await meetings.open(opened.store)
                callWatcher.startsAllowed()
                // ADR 0017 D12
                await transcripts.take(opened.store)
                pruner.store = opened.store
                pruner.prune()
                E2EMode.noteStoredTakes(in: opened.store)
                reloadHistory(after: opened.housekeeping)
                return opened.store
            } catch {
                storeError = "History is unavailable: \(error)"
                Logger.app.error("store failed to open: \(error)")
                return nil
            }
        }
    }

    // ADR 0007 D122
    private func reloadHistory(after housekeeping: Task<Int, Never>?) {
        Task { [history] in
            if let removed = await housekeeping?.value, removed > 0 { history.reload() }
        }
    }

    // ADR 0010 D17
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

    // ADR 0010 D18
    private func runLaunchDemo() -> Bool {
        guard
            let demo = CommandLine.arguments.argument(after: "--preview-demo")
                .flatMap({ PreviewDemo(rawValue: $0) })
        else { return false }
        if demo == .take, let panel = previewPanel {
            let take = PreviewDemoTake {
                let center = panel.cardCenter
                return CGPoint(x: center.x, y: center.y - Self.demoDispatchDrop)
            }
            let preview = preview
            whenLaunched {
                Task {
                    await take.run(on: preview)
                    NSApplication.shared.terminate(nil)
                }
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

    private func whenLaunched(_ run: @escaping @MainActor () -> Void) {
        guard !NSRunningApplication.current.isFinishedLaunching else { return run() }
        launchObserver = NotificationCenter.default.addObserver(for: Launched.self) { _ in run() }
    }

    // ADR 0010 D19
    private func runReplay() -> Bool {
        let arguments = CommandLine.arguments
        let settings = settings
        let ownLocale = settings.locale ?? .current
        let locale =
            arguments.argument(after: "--locale").map(Locale.init(identifier:)) ?? ownLocale
        let latency = arguments.argument(after: "--latency").flatMap(UnifiedLatency.init)
        let realtime = arguments.contains("--realtime")
        let screenFile = arguments.argument(after: "--screen-text").map { URL(filePath: $0) }
        if let list = arguments.argument(after: "--transcribe-list") {
            Quit.run("transcribe") { _ in
                try await Replay.transcribeUnifiedList(
                    list: URL(filePath: list), locale: locale, realtime: realtime,
                    latency: latency)
            }
        } else if let path = arguments.argument(after: "--transcribe") {
            let file = URL(filePath: path)
            let engineName = arguments.argument(after: "--engine")
            let engine: AppleSpeechRecognizer.FilePassEngine =
                switch engineName {
                case "dictation": .dictation(atypicalSpeech: false)
                case "dictation-accent": .dictation(atypicalSpeech: true)
                default: .transcriber(fastResults: !arguments.contains("--accurate"))
                }
            let vocabulary =
                arguments.argument(after: "--vocabulary")?.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces)
                } ?? []
            let updatesFile = arguments.argument(after: "--updates").map { URL(filePath: $0) }
            Quit.run("transcribe") { _ in
                if engineName == "unified" {
                    try await Replay.transcribeUnified(
                        file: file, locale: locale, realtime: realtime, latency: latency,
                        updatesFile: updatesFile)
                } else {
                    try await Replay.transcribe(
                        file: file, locale: locale, engine: engine, vocabulary: vocabulary)
                }
            }
        } else if let seconds = arguments.argument(after: "--listen").flatMap(Double.init) {
            let url = arguments.argument(after: "--listen-save").map { URL(filePath: $0) }
            let takes = arguments.argument(after: "--listen-takes").flatMap { Int($0) } ?? 1
            Quit.run("listen") { _ in
                try await ListenCheck.run(
                    seconds: seconds, takes: takes, settings: settings, saveTo: url)
            }
        } else if arguments.contains("--prewarm") {
            Quit.run("prewarm") { _ in try await Prewarm.run() }
        } else if let path = arguments.argument(after: "--export-takes") {
            Quit.run("export") { store in
                try await Replay.exportTakes(to: URL(filePath: path), from: store)
            }
        } else if let path = arguments.argument(after: "--export-vocabulary") {
            Quit.run("vocabulary export") { store in
                try await VocabularySync.export(to: URL(filePath: path), from: store)
            }
        } else if let path = arguments.argument(after: "--remove-words") {
            Quit.run("removing words") { store in
                try await VocabularySync.removingWords(listedIn: URL(filePath: path), from: store)
            }
        } else if let path = arguments.argument(after: "--import-vocabulary") {
            Quit.run("vocabulary import") { store in
                try await VocabularySync.importing(from: URL(filePath: path), into: store)
            }
        } else if let seconds = arguments.argument(after: "--read-screen").flatMap(Double.init) {
            let heard = arguments.argument(after: "--heard")
            let saveTo = arguments.argument(after: "--screen-out").map { URL(filePath: $0) }
            Quit.run("screen read") { store in
                try await ScreenCheck.run(
                    after: seconds, heard: heard, screenFile: screenFile, saveTo: saveTo,
                    locale: ownLocale, store: store)
            }
        } else if let path = arguments.argument(after: "--replay") {
            let bundleID = arguments.argument(after: "--replay-app")
            let appName = Self.replayName(of: bundleID)
            Quit.run("replay") { store in
                try await Replay.run(
                    file: URL(filePath: path), settings: settings, bundleID: bundleID,
                    appName: appName, screenFile: screenFile, store: store)
            }
        } else {
            return false
        }
        return true
    }

    private static func replayName(of bundleID: String?) -> String {
        guard let bundleID else { return "Replay" }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return bundleID
        }
        return FileManager.default.displayName(atPath: app.path(percentEncoded: false))
            .replacing(".app", with: "")
    }

    var storeDirectory: URL {
        shownStoreDirectory ?? history.store?.directory ?? StoreOpener.directory
    }

    // ADR 0010 D20
    static var opensWindowAtLaunch: Bool {
        CommandLine.arguments.argument(after: "--open") == "takes"
    }

    // ADR 0010 D21
    static var previewDemoAtLaunch: Bool {
        CommandLine.arguments.argument(after: "--preview-demo") != nil
    }

    static var isHeadlessLaunch: Bool {
        // ADR 0012 D1
        LaunchFlag.startsJob(CommandLine.arguments)
    }

    static var historyDayOffsetAtLaunch: Int? {
        CommandLine.arguments.argument(after: "--history-day").flatMap { Int($0) }
    }

    private static let launchDemoHold: Duration = .seconds(3)
    private static let demoDispatchDrop: CGFloat = 200
}

private struct Launched: NotificationCenter.MainActorMessage {
    typealias Subject = NSApplication
    static var name: Notification.Name { NSApplication.didFinishLaunchingNotification }
    static func makeMessage(_ notification: Notification) -> Launched? { Launched() }
}
