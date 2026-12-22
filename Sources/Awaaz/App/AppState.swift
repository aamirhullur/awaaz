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

    // ADR 0011 D411
    var showsLine = false {
        didSet { defaults.set(showsLine, forKey: SettingsKey.showsLine) }
    }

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
    let history: HistoryModel
    let transcripts = MeetingsModel()
    let vocabulary = VocabularyModel()
    // ADR 0011 D403
    let line: LineModel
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

    init() {
        let settings = Settings.load(
            from: .standard, fallback: AppFlavor.current.defaultSettings)
        self.settings = settings
        defaults = .standard
        for key in Self.retiredLabKeys { defaults.removeObject(forKey: key) }
        isOffscreen = false
        presence = .shared
        page = Page.load(from: .standard)
        history = HistoryModel()
        line = LineModel(defaults: .standard)
        previewPanel = PreviewPanel(model: preview, capturable: Self.previewDemoAtLaunch)
        // ADR 0002 D3
        unified = EnglishModels.recognizer
        englishDownload = EnglishDownload(
            location: EnglishModels.atLaunch, downloads: EnglishModels.downloads,
            downloader: EnglishModels.downloader())
        let router = RoutedRecognizer(apple: AppleSpeechRecognizer(), unified: unified)
        self.router = router
        var parts = TakeCoordinator.Parts()
        parts.recognizer = router
        parts.pieces = router
        // ADR 0019 D12
        parts.cutter = EnglishModels.cutter
        if let root = E2EMode.root {
            parts.e2e(root: root, heard: E2EMode.heard())
        }
        var meetingParts = MeetingCoordinator.Parts()
        var callParts = CallWatcher.Parts()
        // ADR 0017 D29
        meetingParts.calendar =
            E2EMode.isActive ? MeetingFixture.calendar() : SystemCalendar.eventKit
        if E2EMode.tries { meetingParts.calendar = TryDay.calendar }
        if let root = E2EMode.root {
            // ADR 0013 D401
            meetingParts.open = { MeetingFixture.open($0, in: root) }
        }
        // ADR 0013 D327
        if MeetingFixture.enabled {
            parts.pieces = MeetingFixture.Speech()
            meetingParts.inputUse = MeetingFixture.Input()
            let unheard = MeetingFixture.unheard
            meetingParts.callTrack = { _ in MeetingFixture.Audio(loudness: unheard ? 0 : 0.3) }
            meetingParts.systemAudio = { !unheard }
            // ADR 0011 D398
            let refused = MeetingFixture.refused
            meetingParts.youTrack = { _ in
                if refused { return MeetingFixture.Refused() }
                return MeetingFixture.Audio(loudness: 0.2)
            }
            meetingParts.route = { .headphones }
            // ADR 0013 D358
            let isBrowser = MeetingFixture.isBrowser
            meetingParts.isBrowser = { _, _ in isBrowser }
            callParts = MeetingFixture.callParts
        }
        // ADR 0017 D54
        callParts.calendar = meetingParts.calendar
        coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: vocabulary, settings: settings,
            parts: parts)
        meetings = MeetingCoordinator(takes: coordinator, settings: settings, parts: meetingParts)
        callWatcher = CallWatcher(parts: callParts)
        calendars = CalendarModel(calendar: meetingParts.calendar, open: meetingParts.open)
        // ADR 0017 D50
        frontApp = FrontCallApp(
            parts: E2EMode.isActive ? MeetingFixture.frontParts : FrontCallApp.Parts())
        coordinator.pastes = pastesTakes
        wirePruner()
        apply(settings)
        watchMenuOpenings()
        watchCalendarAccess()
        AppDelegate.quit = { [weak self] in await self?.quit() ?? true }
        if runLaunchDemo() || runReplay() { return }
        if E2EMode.tries {
            let known = [TryDay.tom]
            transcripts.readVoiceprints = { _ in known }
        }
        openStore()
        watchCalls()
        frontApp.follow()
        remoteDoor = RemoteDoor(folder: StoreOpener.directory, hearing: AppHearing(app: self))
        remoteDoor?.allowed = settings.otherAppsMay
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
            // ADR 0002 D4
            Task(priority: .userInitiated) {
                await unified.setRollingPass(rolls)
                await unified.setLatency(latency)
                await unified.warmUp()
            }
        }
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
        showsLine = defaults.bool(forKey: SettingsKey.showsLine)
        // ADR 0010 D15
        previewPanel?.allowCapture(pillInScreenshots)
        coordinator.startHotkey()
        // ADR 0013 D14
        guard !E2EMode.isActive else { return }
        coordinator.startMicrophoneReadiness()
        coordinator.startMutingOtherAudio()
        coordinator.startUndoShortcut()
        coordinator.startCopyShortcut()
        checkPermissionsAtLaunch()
    }

    // ADR 0013 D15
    init(
        offscreen store: TakeStore?, settings: Settings = Settings(), defaults: UserDefaults,
        storeDirectory: URL, custody: StoreOpener.Custody? = .enclave,
        englishDownload: EnglishDownload.Phase = .notNeeded,
        meetingParts: MeetingCoordinator.Parts = MeetingCoordinator.Parts(),
        remoteFolder: URL? = nil,
        callParts: CallWatcher.Parts = .quiet,
        frontParts: FrontCallApp.Parts = .quiet
    ) {
        self.settings = settings
        self.defaults = defaults
        isOffscreen = true
        presence = Presence(defaults: defaults, appliesPolicy: false)
        page = Page.load(from: defaults)
        history = HistoryModel()
        line = LineModel(defaults: defaults)
        previewPanel = nil
        self.englishDownload = EnglishDownload(showing: englishDownload)
        var parts = TakeCoordinator.Parts()
        parts.defaults = defaults
        coordinator = TakeCoordinator(
            preview: preview, history: history, vocabulary: vocabulary, settings: settings,
            parts: parts)
        meetings = MeetingCoordinator(takes: coordinator, settings: settings, parts: meetingParts)
        callWatcher = CallWatcher(parts: callParts)
        calendars = CalendarModel(calendar: meetingParts.calendar, open: meetingParts.open)
        frontApp = FrontCallApp(parts: frontParts)
        shownStoreDirectory = storeDirectory
        self.custody = custody
        wirePruner()
        if let remoteFolder {
            remoteDoor = RemoteDoor(folder: remoteFolder, hearing: AppHearing(app: self))
        }
        apply(settings)
        coordinator.store = store
        vocabulary.store = store
        history.store = store
        transcripts.store = store
        pruner.store = store
        pillInScreenshots = defaults.bool(forKey: Self.pillInScreenshotsKey)
        showsLine = defaults.bool(forKey: SettingsKey.showsLine)
        watchCalls()
        frontApp.follow()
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
        if access != calendarAccess { calendarAccess = access }
        // ADR 0017 D63
        calendars.readAgain()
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
        // ADR 0011 D413
        transcripts.reload()
        line.reload()
        if !history.hasStoredHistory { line.forgetTicks() }
    }

    // ADR 0011 D416
    func putLineAway() {
        transcripts.close()
        history.selection = []
        line.leave()
        page = .today
    }

    // ADR 0011 D410
    private func forgetAQuestion(_ id: UUID) {
        guard showsLine, let take = try? coordinator.store?.take(id: id),
            let receipt = take.receipt, receipt.bundleID.map(AppFlavor.isAwaaz) == true
        else { return }
        line.landed(take.id, take.finalText, at: receipt.insertedAt)
    }

    // ADR 0012 D73
    func quit(clock: any Clock<Duration> = ContinuousClock()) async -> Bool {
        // ADR 0005 D2
        coordinator.learning.stop()
        // ADR 0017 D14
        await meetings.drainAtQuit()?.value
        // ADR 0007 D108
        await ExportPanel.archive?.value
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
        let line = line
        pruner.pruned = {
            history.reload()
            transcripts.reload()
            // ADR 0011 D413
            line.reload()
        }
        meetings.ended = { _ in
            pruner.prune()
            history.reload()
        }
        // ADR 0013 D434
        coordinator.stored = { [weak self, weak coordinator, weak pruner] id in
            pruner?.stored(id)
            if let store = coordinator?.store {
                E2EMode.noteStoredTakes(in: store)
            }
            self?.forgetAQuestion(id)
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
                transcripts.store = opened.store
                pruner.store = opened.store
                pruner.prune()
                E2EMode.noteStoredTakes(in: opened.store)
                return opened.store
            } catch {
                storeError = "History is unavailable: \(error)"
                Logger.app.error("store failed to open: \(error)")
                return nil
            }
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
        guard let name = Self.argument(after: "--preview-demo"),
            let demo = PreviewDemo(rawValue: name)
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
        if let list = Self.argument(after: "--transcribe-list") {
            let locale =
                Self.argument(after: "--locale").map(Locale.init(identifier:)) ?? settings.locale
                ?? .current
            let latency = Self.argument(after: "--latency").flatMap(UnifiedLatency.init)
            Quit.run { _ in
                await Replay.transcribeUnifiedList(
                    list: URL(filePath: list), locale: locale,
                    realtime: CommandLine.arguments.contains("--realtime"), latency: latency)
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
            Quit.run { _ in
                if engineName == "unified" {
                    return await Replay.transcribeUnified(
                        file: file, locale: locale,
                        realtime: CommandLine.arguments.contains("--realtime"),
                        latency: latency, updatesFile: updatesFile)
                }
                return await Replay.transcribe(
                    file: file, locale: locale, engine: engine, vocabulary: vocabulary)
            }
            return true
        }
        if let seconds = Self.argument(after: "--listen").flatMap(Double.init) {
            let settings = settings
            let url = Self.argument(after: "--listen-save").map { URL(filePath: $0) }
            let takes = Self.argument(after: "--listen-takes").flatMap { Int($0) } ?? 1
            Quit.run { _ in
                await ListenCheck.run(
                    seconds: seconds, takes: takes, settings: settings, saveTo: url)
            }
            return true
        }
        if CommandLine.arguments.contains("--prewarm") {
            let latency = UnifiedLatency.standard
            Quit.run { _ in await Prewarm.run(latency: latency) }
            return true
        }
        if let path = Self.argument(after: "--export-takes") {
            Quit.run { store in await Replay.exportTakes(to: URL(filePath: path), from: store) }
            return true
        }
        if let path = Self.argument(after: "--export-vocabulary") {
            Quit.run { store in await VocabularySync.export(to: URL(filePath: path), from: store) }
            return true
        }
        if let path = Self.argument(after: "--remove-words") {
            Quit.run { store in
                await VocabularySync.removingWords(listedIn: URL(filePath: path), from: store)
            }
            return true
        }
        if let path = Self.argument(after: "--import-vocabulary") {
            Quit.run { store in
                await VocabularySync.importing(from: URL(filePath: path), into: store)
            }
            return true
        }
        let screenFile = Self.argument(after: "--screen-text").map { URL(filePath: $0) }
        let settings = settings
        if let seconds = Self.argument(after: "--read-screen").flatMap(Double.init) {
            let heard = Self.argument(after: "--heard")
            let saveTo = Self.argument(after: "--screen-out").map { URL(filePath: $0) }
            Quit.run { store in
                await ScreenCheck.run(
                    after: seconds, heard: heard, screenFile: screenFile, saveTo: saveTo,
                    locale: settings.locale ?? .current, store: store)
            }
            return true
        }
        guard let path = Self.argument(after: "--replay") else { return false }
        let target = Self.replayTarget(bundleID: Self.argument(after: "--replay-app"))
        Quit.run { store in
            await Replay.run(
                file: URL(filePath: path), settings: settings, target: target,
                screenFile: screenFile, store: store)
        }
        return true
    }

    private static func replayTarget(bundleID: String?) -> Replay.Target {
        guard let bundleID else { return Replay.Target(bundleID: nil, name: "Replay") }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            FileManager.default.displayName(atPath: $0.path(percentEncoded: false))
                .replacing(".app", with: "")
        }
        return Replay.Target(bundleID: bundleID, name: name ?? bundleID)
    }

    var storeDirectory: URL {
        shownStoreDirectory ?? history.store?.directory ?? StoreOpener.directory
    }

    // ADR 0010 D20
    static var opensWindowAtLaunch: Bool {
        argument(after: "--open") == "takes"
    }

    // ADR 0010 D21
    static var previewDemoAtLaunch: Bool {
        argument(after: "--preview-demo") != nil
    }

    static var isHeadlessLaunch: Bool {
        // ADR 0012 D1
        [
            "--replay", "--transcribe", "--transcribe-list", "--listen", "--export-takes",
            "--export-vocabulary", "--import-vocabulary", "--remove-words", "--read-screen",
        ]
        .contains { argument(after: $0) != nil } || CommandLine.arguments.contains("--prewarm")
    }

    static var historyDayOffsetAtLaunch: Int? {
        argument(after: "--history-day").flatMap { Int($0) }
    }

    static func argument(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1)
        else { return nil }
        return arguments[index + 1]
    }

    private static let launchDemoHold: Duration = .seconds(3)
    private static let demoDispatchDrop: CGFloat = 200
}

private struct Launched: NotificationCenter.MainActorMessage {
    typealias Subject = NSApplication
    static var name: Notification.Name { NSApplication.didFinishLaunchingNotification }
    static func makeMessage(_ notification: Notification) -> Launched? { Launched() }
}
