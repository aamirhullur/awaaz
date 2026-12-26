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
        var workspace: NotificationCenter = NSWorkspace.shared.notificationCenter
        var clock: any Clock<Duration> = ContinuousClock()
        // ADR 0017 D54
        var calendar: any MeetingCalendar = NoCalendar()

        static var quiet: Parts {
            var parts = Parts()
            parts.inputUse = Silent()
            parts.open = { [] }
            parts.site = { _ in nil }
            parts.workspace = NotificationCenter()
            return parts
        }
    }

    private struct Silent: InputUseWatching {
        func changes() -> AsyncStream<AudioUse> {
            AsyncStream { $0.finish() }
        }
    }

    // ADR 0017 D34
    static let hold: Duration = .seconds(2)

    // ADR 0017 D56
    struct Kept: Equatable {
        let call: CallWatch.Call
        let event: String?
    }

    private struct Tab {
        var generation: Int
        var service: CallApps.Service? = nil
    }

    private(set) var calls: [CallWatch.Call] = []
    private(set) var asking: CallWatch.Call?
    // ADR 0017 D54
    private(set) var askingEvent: String?
    @ObservationIgnored var starts: ((CallWatch.Call) async -> Bool)?
    @ObservationIgnored var rules: () -> [String: CallRule] = { [:] }
    // ADR 0017 D60
    @ObservationIgnored var calendarsOff: () -> Set<String> = { [] }
    @ObservationIgnored var meetingRuns: () -> Bool = { false }
    @ObservationIgnored var canStart: () -> Bool = { true }
    // ADR 0017 D56
    @ObservationIgnored var kept: (Kept) -> Void = { _ in }

    @ObservationIgnored private let parts: Parts
    @ObservationIgnored private var watch: CallWatch
    @ObservationIgnored private var apps: Set<String> = []
    @ObservationIgnored private var seen: AudioUse?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var browsers: [String: Bool] = [:]
    @ObservationIgnored private var probing: Set<String> = []
    @ObservationIgnored private var tabs: [String: Tab] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var graces: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var forgets: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var held: (call: CallWatch.Call, kept: Bool)?
    @ObservationIgnored private var quitting: Set<String> = []
    @ObservationIgnored private var starting: CallWatch.Call?
    @ObservationIgnored private var holding: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var steady: Set<String> = []
    @ObservationIgnored private var reads: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private(set) var schedules: [String: [CalendarEvent]] = [:]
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
            for await use in changes { self?.saw(use) }
        }
        observers = [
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
        for forget in forgets.values { forget.cancel() }
        forgets = [:]
        for hold in holding.values { hold.cancel() }
        holding = [:]
        for read in reads.values { read.cancel() }
        reads = [:]
        steady = []
        schedules = [:]
        tabs = [:]
        seen = nil
    }

    var isFollowing: Bool { following != nil }

    // ADR 0011 D387
    var mayAsk: Bool { !meetingRuns() && starting == nil && held == nil }

    func meeting(isRunning: Bool) {
        // ADR 0017 D54
        if isRunning { dropReads() }
        guard starting == nil, held == nil else { return }
        act(on: watch.meeting(isRunning: isRunning, rules: rules()))
    }

    func answered(_ call: CallWatch.Call) {
        answer(call, keeps: false)
    }

    // ADR 0017 D34
    private func answer(_ call: CallWatch.Call, keeps: Bool) {
        let next = watch.answered(call, keeps: keeps, rules: rules())
        if asking == call { ask(nil) }
        act(on: next)
    }

    // ADR 0017 D35
    func takesAlways(_ call: CallWatch.Call) -> Bool { watch.takesAlways(call) }

    // ADR 0017 D40
    func keep(_ call: CallWatch.Call) {
        answer(call, keeps: true)
        dropReads()
        guard canStart() else {
            logger.notice("call watch: holds a kept call until the store opens")
            held = (call, true)
            return
        }
        start(call, byRule: false)
    }

    // ADR 0017 D39
    func startsAllowed() {
        guard let (call, kept) = held else { return }
        held = nil
        guard kept || rules()[call.ruleKey] == .always else {
            logger.notice("call watch: a held start's rule is no longer Always")
            watch.notStarted(call)
            act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
            return
        }
        start(call, byRule: !kept)
    }

    // ADR 0017 D39
    func rulesChanged() {
        guard following != nil else { return }
        evaluate()
    }

    // ADR 0017 D39
    private func saw(_ use: AudioUse) {
        guard use.recording != seen?.recording || use.unheard != seen?.unheard else { return }
        let wasUnheard = seen?.unheard ?? []
        seen = use
        let apps = use.recording
        quitting.formIntersection(apps)
        // ADR 0017 D49
        let retook = wasUnheard.subtracting(use.unheard).intersection(apps).intersection(self.apps)
        for back in retook where browsers[back] == true && tabs[back] == nil {
            tabs[back] = Tab(generation: -1)
        }
        for gone in self.apps.subtracting(apps)
        where browsers[gone] == true && tabs[gone]?.service == nil {
            tabs[gone] = Tab(generation: -1)
            forget(gone)
        }
        for back in apps.subtracting(self.apps) {
            forgets.removeValue(forKey: back)?.cancel()
        }
        // ADR 0017 D34
        for gone in self.apps.subtracting(apps) { letGo(gone) }
        for back in apps.subtracting(self.apps) { startHold(back) }
        self.apps = apps
        evaluate()
        logger.notice(
            "call watch: \(apps.count, privacy: .public) apps on the microphone, \(self.calls.count, privacy: .public) calls, \(self.steady.count, privacy: .public) held 2 s"
        )
    }

    // ADR 0017 D34
    func quit(_ bundleID: String) {
        if apps.contains(bundleID) { quitting.insert(bundleID) }
        letGo(bundleID)
        tabs[bundleID] = nil
        forgets.removeValue(forKey: bundleID)?.cancel()
        act(on: watch.quit(bundleID, rules: rules()))
        calls = watch.calls
    }

    // ADR 0017 D39
    func launched(_ bundleID: String) {
        guard quitting.remove(bundleID) != nil else { return }
        startHold(bundleID)
        evaluate()
    }

    // ADR 0017 D34
    private func startHold(_ bundleID: String) {
        holding[bundleID]?.cancel()
        holding[bundleID] = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: Self.hold)
            guard !Task.isCancelled, let self else { return }
            holding[bundleID] = nil
            guard apps.contains(bundleID), !quitting.contains(bundleID) else { return }
            steady.insert(bundleID)
            evaluate()
        }
    }

    private func letGo(_ bundleID: String) {
        holding.removeValue(forKey: bundleID)?.cancel()
        reads.removeValue(forKey: bundleID)?.cancel()
        steady.remove(bundleID)
        schedules[bundleID] = nil
    }

    // ADR 0017 D54
    private func readCalendar(for bundleID: String) {
        reads[bundleID]?.cancel()
        schedules[bundleID] = nil
        let calendar = parts.calendar
        let off = calendarsOff()
        let now = AppClock.now
        reads[bundleID] = Task { [weak self] in
            guard await calendar.access() == .granted, !Task.isCancelled else { return }
            let events = await calendar.events(
                from: now, to: now.addingTimeInterval(EventMatch.askLead + 60), off: off)
            guard !Task.isCancelled, let self else { return }
            reads[bundleID] = nil
            schedules[bundleID] = events
        }
    }

    // ADR 0017 D54
    private func dropReads() {
        for read in reads.values { read.cancel() }
        reads = [:]
    }

    // ADR 0017 D54
    private func event(for call: CallWatch.Call) -> String? {
        guard let events = schedules[call.bundleID] else { return nil }
        // ADR 0017 D60
        let off = calendarsOff()
        return EventMatch.askedEvent(
            at: AppClock.now, in: call.bundleID, isBrowser: browsers[call.bundleID] ?? false,
            among: events.filter { !$0.isOff(off) })?.title
    }

    private func ask(_ call: CallWatch.Call?) {
        askingEvent = call.flatMap { event(for: $0) }
        asking = call
    }

    private func evaluate() {
        BenchCount.hit("CallWatcher.evaluate")
        let users = CallApp.users(
            of: apps.subtracting(quitting), open: parts.open(), name: parts.name)
        for user in users {
            let id = user.app.bundleID
            switch browsers[id] {
            case nil: probe(user.app)
            // ADR 0017 D48
            case true? where tabs[id] == nil && seen?.unheard.contains(id) == false:
                readTab(of: user.app)
            default: break
            }
        }
        let micUsers = users.map { user in
            let id = user.app.bundleID
            return CallWatch.MicUser(
                bundleID: id, name: user.name, isBrowser: browsers[id] ?? false,
                tab: tabs[id]?.service,
                // ADR 0017 D35
                isSteady: steady.contains(id) && browsers[id] != nil)
        }
        act(on: watch.micUsers(micUsers, rules: rules()))
        calls = watch.calls
        // ADR 0017 D54
        guard !meetingRuns(), starting == nil, held == nil else { return }
        for call in calls
        where holding[call.bundleID] != nil && reads[call.bundleID] == nil
            && schedules[call.bundleID] == nil
        {
            readCalendar(for: call.bundleID)
        }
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

    // ADR 0017 D48
    private func readTab(of app: CallApp.OpenApp) {
        generation += 1
        let mine = generation
        tabs[app.bundleID] = Tab(generation: mine)
        let site = parts.site
        Task { [weak self] in
            let host = await site(app.pid)
            self?.landed(host, for: app, generation: mine)
        }
    }

    private func landed(_ host: String?, for app: CallApp.OpenApp, generation: Int) {
        guard var tab = tabs[app.bundleID], tab.generation == generation,
            let found = host.flatMap(CallApps.service(atHost:))
        else { return }
        tab.service = found
        tabs[app.bundleID] = tab
        evaluate()
    }

    private func act(on decisions: [CallWatch.Decision]) {
        for decision in decisions {
            switch decision {
            case .ask(let call):
                ask(call)
                logger.notice("call watch: asks about a call")
            case .withdraw(let call):
                if asking == call { ask(nil) }
            case .ended(let call):
                if asking == call { ask(nil) }
                if held?.call == call {
                    held = nil
                    act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
                }
                graces.removeValue(forKey: call.id)?.cancel()
                if !apps.contains(call.bundleID) { tabs[call.bundleID] = nil }
            case .start(let call):
                dropReads()
                guard canStart() else {
                    logger.notice("call watch: holds a start until the store opens")
                    held = (call, false)
                    continue
                }
                start(call, byRule: true)
            case .grace(let call):
                startGrace(of: call)
            case .resume(let call):
                graces.removeValue(forKey: call.id)?.cancel()
            }
        }
    }

    private func start(_ call: CallWatch.Call, byRule: Bool) {
        logger.notice("call watch: starts a call its rule records")
        starting = call
        // ADR 0017 D56
        let event = byRule ? event(for: call) : nil
        let starts = starts
        Task { [weak self] in
            let started = await starts?(call) == true
            guard let self else { return }
            starting = nil
            if !started { logger.error("call watch: a call its rule records did not start") }
            act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
            if started, byRule { kept(Kept(call: call, event: event)) }
        }
    }

    // ADR 0017 D49
    private func forget(_ bundleID: String) {
        forgets[bundleID]?.cancel()
        forgets[bundleID] = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: MeetingCoordinator.endGrace)
            guard !Task.isCancelled, let self else { return }
            forgets[bundleID] = nil
            guard !apps.contains(bundleID), tabs[bundleID]?.service == nil else { return }
            tabs[bundleID] = nil
        }
    }

    // ADR 0017 D39
    private func startGrace(of call: CallWatch.Call) {
        graces[call.id]?.cancel()
        graces[call.id] = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: MeetingCoordinator.endGrace)
            guard !Task.isCancelled, let self else { return }
            graces[call.id] = nil
            act(on: watch.graceEnded(call, rules: rules()))
        }
    }
}
