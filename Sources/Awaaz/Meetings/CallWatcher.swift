import AppKit
import AwaazAudio
import AwaazCore
import AwaazInsert
import AwaazMeetings
import Observation
import os

// ADR 0017 D39
@Observable
final class CallWatcher {
    // ADR 0017 D39
    struct Parts {
        var inputUse: any InputUseWatching = InputUse(isRunning: CallApp.isRunning)
        var open: () -> [CallApp.OpenApp] = {
            NSWorkspace.shared.runningApplications.compactMap(CallApp.OpenApp.init)
        }
        var name: (CallApp.OpenApp) -> String? = {
            NSRunningApplication(processIdentifier: $0.pid)?.localizedName
        }
        var isBrowser: (String, pid_t) async -> Bool = { await Browsers.contains($0, pid: $1) }
        var site: (pid_t) async -> String? = { pid in
            await Blocking.run { AccessibilityLandingFinder().site(in: pid) }
        }
        var tabChanges: (pid_t) -> AsyncStream<Void> = {
            AccessibilityLandingFinder().tabChanges(in: $0)
        }
        var workspace: NotificationCenter = NSWorkspace.shared.notificationCenter
        var clock: any Clock<Duration> = ContinuousClock()

        static var quiet: Parts {
            var parts = Parts()
            parts.inputUse = Silent()
            parts.open = { [] }
            parts.site = { _ in nil }
            parts.tabChanges = { _ in AsyncStream { $0.finish() } }
            parts.workspace = NotificationCenter()
            return parts
        }
    }

    private struct Silent: InputUseWatching {
        func changes() -> AsyncStream<Set<String>> {
            AsyncStream { $0.finish() }
        }
    }

    private struct Tab {
        var generation: Int
        var service: CallApps.Service?
        var reading = false
        var again = false
        var changes: Task<Void, Never>?
    }

    private(set) var calls: [CallWatch.Call] = []
    private(set) var asking: CallWatch.Call?
    @ObservationIgnored var starts: ((CallWatch.Call) async -> Bool)?
    @ObservationIgnored var rules: () -> [String: CallRule] = { [:] }
    @ObservationIgnored var meetingRuns: () -> Bool = { false }
    @ObservationIgnored var canStart: () -> Bool = { true }

    @ObservationIgnored private let parts: Parts
    @ObservationIgnored private var watch: CallWatch
    @ObservationIgnored private var apps: Set<String> = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var browsers: [String: Bool] = [:]
    @ObservationIgnored private var probing: Set<String> = []
    @ObservationIgnored private var tabs: [String: Tab] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var graces: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var held: (call: CallWatch.Call, kept: Bool)?
    @ObservationIgnored private var quitting: Set<String> = []
    @ObservationIgnored private var starting: CallWatch.Call?
    @ObservationIgnored private let logger = Logger.app

    init(ownBundleID: String = AppFlavor.prodBundleID, parts: Parts = Parts()) {
        watch = CallWatch(ownBundleID: ownBundleID, recorders: CallApp.neverCallIDs)
        self.parts = parts
    }

    isolated deinit { stop() }

    func follow() {
        guard following == nil else { return }
        let changes = parts.inputUse.changes()
        following = Task { [weak self] in
            for await apps in changes { self?.saw(apps) }
        }
        observers = [
            parts.workspace.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app =
                    note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let pid = app?.processIdentifier else { return }
                MainActor.assumeIsolated { self?.activated(pid) }
            },
            parts.workspace.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                let app =
                    note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.launched(id) }
            },
            parts.workspace.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                queue: .main
            ) { [weak self] note in
                let app =
                    note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.quit(id) }
            },
        ]
    }

    // ADR 0017 D39
    func stop() {
        following?.cancel()
        following = nil
        for observer in observers { parts.workspace.removeObserver(observer) }
        observers = []
        for grace in graces.values { grace.cancel() }
        graces = [:]
        for tab in tabs.values { tab.changes?.cancel() }
        tabs = [:]
    }

    var isFollowing: Bool { following != nil }

    func meeting(isRunning: Bool) {
        guard starting == nil, held == nil else { return }
        act(on: watch.meeting(isRunning: isRunning))
    }

    func answered(_ call: CallWatch.Call) {
        watch.answered(call)
        if asking == call { asking = nil }
    }

    // ADR 0017 D40
    func keep(_ call: CallWatch.Call) {
        answered(call)
        guard canStart() else {
            logger.notice("call watch: holds a kept call until the store opens")
            held = (call, true)
            return
        }
        start(call)
    }

    // ADR 0017 D39
    func startsAllowed() {
        guard let (call, kept) = held else { return }
        held = nil
        guard kept || rules()[call.ruleKey] == .always else {
            logger.notice("call watch: a held start's rule is no longer Always")
            act(on: watch.meeting(isRunning: meetingRuns()))
            return
        }
        start(call)
    }

    // ADR 0017 D39
    func rulesChanged() {
        guard following != nil else { return }
        evaluate()
    }

    // ADR 0017 D39
    private func saw(_ apps: Set<String>) {
        quitting.formIntersection(apps)
        for gone in self.apps.subtracting(apps) {
            guard var tab = tabs[gone] else { continue }
            tab.changes?.cancel()
            tab.changes = nil
            if tab.service == nil {
                tabs[gone] = nil
            } else {
                tab.generation = -1
                tabs[gone] = tab
            }
        }
        self.apps = apps
        evaluate()
        logger.notice(
            "call watch: \(apps.count, privacy: .public) apps on the microphone, \(self.calls.count, privacy: .public) calls, \(self.calls.filter(\.isKnown).count, privacy: .public) known"
        )
    }

    // ADR 0017 D39
    func activated(_ pid: pid_t) {
        guard let app = parts.open().first(where: { $0.pid == pid }), let tab = tabs[app.bundleID]
        else { return }
        read(app, generation: tab.generation)
    }

    // ADR 0017 D34
    func quit(_ bundleID: String) {
        if apps.contains(bundleID) { quitting.insert(bundleID) }
        tabs.removeValue(forKey: bundleID)?.changes?.cancel()
        act(on: watch.quit(bundleID))
        calls = watch.calls
    }

    // ADR 0017 D39
    func launched(_ bundleID: String) {
        guard quitting.remove(bundleID) != nil else { return }
        evaluate()
    }

    private func evaluate() {
        let users = CallApp.users(
            of: apps.subtracting(quitting), open: parts.open(), name: parts.name)
        for user in users {
            let id = user.app.bundleID
            switch browsers[id] {
            case nil: probe(user.app)
            case true? where (tabs[id]?.generation ?? -1) < 0: watchTab(of: user.app)
            default: break
            }
        }
        let micUsers = users.map { user in
            CallWatch.MicUser(
                bundleID: user.app.bundleID, name: user.name,
                isBrowser: browsers[user.app.bundleID] ?? false,
                tab: tabs[user.app.bundleID]?.service)
        }
        act(on: watch.micUsers(micUsers, rules: rules()))
        calls = watch.calls
    }

    private func probe(_ app: CallApp.OpenApp) {
        guard probing.insert(app.bundleID).inserted else { return }
        let isBrowser = parts.isBrowser
        Task { [weak self] in
            let found = await isBrowser(app.bundleID, app.pid)
            guard let self else { return }
            probing.remove(app.bundleID)
            browsers[app.bundleID] = found
            guard apps.contains(app.bundleID) else { return }
            evaluate()
        }
    }

    // ADR 0017 D39
    private func watchTab(of app: CallApp.OpenApp) {
        generation += 1
        let mine = generation
        let changes = parts.tabChanges(app.pid)
        var tab = Tab(generation: mine, service: tabs[app.bundleID]?.service)
        tab.changes = Task { [weak self] in
            for await _ in changes { self?.read(app, generation: mine) }
        }
        tabs[app.bundleID] = tab
        read(app, generation: mine)
    }

    private func read(_ app: CallApp.OpenApp, generation: Int) {
        guard var tab = tabs[app.bundleID], tab.generation == generation, tab.changes != nil else {
            return
        }
        guard !tab.reading else {
            tab.again = true
            tabs[app.bundleID] = tab
            return
        }
        tab.reading = true
        tabs[app.bundleID] = tab
        let site = parts.site
        Task { [weak self] in
            let host = await site(app.pid)
            self?.landed(host, for: app, generation: generation)
        }
    }

    private func landed(_ host: String?, for app: CallApp.OpenApp, generation: Int) {
        guard var tab = tabs[app.bundleID], tab.generation == generation else { return }
        tab.reading = false
        let found = host.flatMap(CallApps.service(atHost:))
        let again = tab.again && found == nil
        tab.again = false
        if let found {
            tab.service = found
            tab.changes?.cancel()
            tab.changes = nil
        }
        tabs[app.bundleID] = tab
        if again { read(app, generation: generation) }
        guard found != nil else { return }
        evaluate()
    }

    private func act(on decisions: [CallWatch.Decision]) {
        for decision in decisions {
            switch decision {
            case .ask(let call):
                asking = call
                logger.notice("call watch: asks about a call")
            case .withdraw(let call):
                if asking == call { asking = nil }
            case .ended(let call):
                if asking == call { asking = nil }
                if held?.call == call {
                    held = nil
                    act(on: watch.meeting(isRunning: meetingRuns()))
                }
                graces.removeValue(forKey: call.id)?.cancel()
                if !apps.contains(call.bundleID) { tabs[call.bundleID] = nil }
            case .start(let call):
                guard canStart() else {
                    logger.notice("call watch: holds a start until the store opens")
                    held = (call, false)
                    continue
                }
                start(call)
            case .grace(let call):
                startGrace(of: call)
            case .resume(let call):
                graces.removeValue(forKey: call.id)?.cancel()
            }
        }
    }

    private func start(_ call: CallWatch.Call) {
        logger.notice("call watch: starts a call its rule records")
        starting = call
        let starts = starts
        Task { [weak self] in
            let started = await starts?(call) == true
            guard let self else { return }
            starting = nil
            if !started { logger.error("call watch: a call its rule records did not start") }
            act(on: watch.meeting(isRunning: meetingRuns()))
        }
    }

    // ADR 0017 D39
    private func startGrace(of call: CallWatch.Call) {
        graces[call.id]?.cancel()
        graces[call.id] = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: MeetingCoordinator.endGrace)
            guard !Task.isCancelled, let self else { return }
            graces[call.id] = nil
            act(on: watch.graceEnded(call))
        }
    }
}
