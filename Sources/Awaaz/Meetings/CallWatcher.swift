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

    // ADR 0017 D48
    private enum Tab: Equatable {
        case plain
        case reading(UUID)
        case call(CallApps.Service)

        var service: CallApps.Service? {
            if case .call(let service) = self { service } else { nil }
        }
    }

    private struct App {
        enum Kind {
            case unchecked, checking, browser, native
        }

        // ADR 0017 D34
        enum Hold {
            case off
            case begun(Task<Void, Never>)
            case steady
        }

        // ADR 0017 D54
        enum Schedule {
            case unread
            case reading(Task<Void, Never>)
            case read([CalendarEvent])
        }

        var kind = Kind.unchecked
        var tab: Tab?
        var hold = Hold.off
        var schedule = Schedule.unread
        var isQuitting = false
        var forget: Task<Void, Never>?

        var isSteady: Bool { if case .steady = hold { true } else { false } }
        var isChecked: Bool { kind == .browser || kind == .native }

        var awaitsSchedule: Bool {
            if case .begun = hold, case .unread = schedule { true } else { false }
        }

        mutating func dropRead() {
            guard case .reading(let read) = schedule else { return }
            read.cancel()
            schedule = .unread
        }

        // ADR 0017 D34
        mutating func letGo() {
            if case .begun(let hold) = hold { hold.cancel() }
            hold = .off
            dropRead()
            schedule = .unread
        }
    }

    // ADR 0017 D39
    private enum Start {
        case held(CallWatch.Call, byRule: Bool)
        case underWay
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
    @ObservationIgnored private var seen: AudioUse?
    @ObservationIgnored private var apps: [String: App] = [:]
    @ObservationIgnored private var pending: Start?
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var graces: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let logger = Logger.app

    init(ownBundleID: String = AppFlavor.prodBundleID, parts: Parts = Parts()) {
        watch = CallWatch(ownBundleID: ownBundleID, recorders: CallApp.neverCallIDs)
        self.parts = parts
    }

    // ADR 0017 D39
    isolated deinit {
        following?.cancel()
        for observer in observers { parts.workspace.removeObserver(observer) }
        for grace in graces.values { grace.cancel() }
        for id in apps.keys {
            apps[id]?.letGo()
            apps[id]?.forget?.cancel()
        }
    }

    func follow() {
        guard following == nil else { return }
        let changes = parts.inputUse.changes()
        following = Task { [weak self] in
            for await use in changes { self?.saw(use) }
        }
        let terminated = NSWorkspace.didTerminateApplicationNotification
        let noticed: @Sendable (Notification) -> Void = { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let id = app?.bundleIdentifier else { return }
            let quit = note.name == terminated
            MainActor.assumeIsolated {
                if quit { self?.quit(id) } else { self?.launched(id) }
            }
        }
        observers = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ].map { name in
            parts.workspace.addObserver(forName: name, object: nil, queue: .main, using: noticed)
        }
    }

    private var recording: Set<String> { seen?.recording ?? [] }

    // ADR 0011 D387
    var mayAsk: Bool { !meetingRuns() && pending == nil }

    func meeting(isRunning: Bool) {
        // ADR 0017 D54
        if isRunning { dropReads() }
        guard pending == nil else { return }
        act(on: watch.meeting(isRunning: isRunning, rules: rules()))
    }

    // ADR 0017 D34
    func answered(_ call: CallWatch.Call, keeps: Bool = false) {
        let next = watch.answered(call, keeps: keeps, rules: rules())
        if asking == call { ask(nil) }
        act(on: next)
    }

    // ADR 0017 D35
    func takesAlways(_ call: CallWatch.Call) -> Bool { watch.takesAlways(call) }

    // ADR 0017 D40
    func keep(_ call: CallWatch.Call) {
        answered(call, keeps: true)
        startOnceAllowed(call, byRule: false)
    }

    // ADR 0017 D39
    func startsAllowed() {
        guard case .held(let call, let byRule)? = pending else { return }
        pending = nil
        guard !byRule || rules()[call.ruleKey] == .always else {
            logger.notice("call watch: a held start's rule is no longer Always")
            watch.notStarted(call)
            act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
            return
        }
        start(call, byRule: byRule)
    }

    // ADR 0017 D39
    func rulesChanged() {
        guard following != nil else { return }
        evaluate()
    }

    // ADR 0017 D39
    private func saw(_ use: AudioUse) {
        guard use.recording != seen?.recording || use.unheard != seen?.unheard else { return }
        let last = seen ?? AudioUse()
        seen = use
        // ADR 0017 D49
        let retook = last.unheard.subtracting(use.unheard).intersection(use.recording)
        for back in retook where apps[back]?.kind == .browser && apps[back]?.tab == nil {
            apps[back]?.tab = .plain
        }
        for gone in last.recording.subtracting(use.recording) {
            apps[gone]?.isQuitting = false
            if apps[gone]?.kind == .browser, apps[gone]?.tab?.service == nil {
                apps[gone]?.tab = .plain
                forget(gone)
            }
            apps[gone]?.letGo()
        }
        for back in use.recording.subtracting(last.recording) {
            apps[back]?.forget?.cancel()
            startHold(back)
        }
        evaluate()
        logger.notice(
            "call watch: \(use.recording.count, privacy: .public) apps on the microphone, \(self.calls.count, privacy: .public) calls, \(self.apps.values.count(where: \.isSteady), privacy: .public) held 2 s"
        )
    }

    // ADR 0017 D34
    func quit(_ bundleID: String) {
        if recording.contains(bundleID) { apps[bundleID]?.isQuitting = true }
        apps[bundleID]?.letGo()
        apps[bundleID]?.tab = nil
        apps[bundleID]?.forget?.cancel()
        act(on: watch.quit(bundleID, rules: rules()))
        calls = watch.calls
    }

    // ADR 0017 D39
    func launched(_ bundleID: String) {
        guard apps[bundleID]?.isQuitting == true else { return }
        apps[bundleID]?.isQuitting = false
        startHold(bundleID)
        evaluate()
    }

    // ADR 0017 D34
    private func startHold(_ bundleID: String) {
        apps[bundleID, default: App()].letGo()
        apps[bundleID]?.hold = .begun(
            Task { [weak self, clock = parts.clock] in
                try? await clock.sleep(for: Self.hold)
                guard !Task.isCancelled, let self else { return }
                apps[bundleID]?.hold = .steady
                evaluate()
            })
    }

    // ADR 0017 D54
    private func readCalendar(for bundleID: String) {
        let now = AppClock.now
        apps[bundleID]?.schedule = .reading(
            Task { [weak self, calendar = parts.calendar, off = calendarsOff()] in
                guard await calendar.access() == .granted, !Task.isCancelled else { return }
                let events = await calendar.events(
                    from: now, to: now.addingTimeInterval(EventMatch.askLead + 60), off: off)
                guard !Task.isCancelled else { return }
                self?.apps[bundleID]?.schedule = .read(events)
            })
    }

    // ADR 0017 D54
    private func dropReads() {
        for id in apps.keys { apps[id]?.dropRead() }
    }

    func schedule(of bundleID: String) -> [CalendarEvent]? {
        guard case .read(let events)? = apps[bundleID]?.schedule else { return nil }
        return events
    }

    // ADR 0017 D54
    private func event(for call: CallWatch.Call) -> String? {
        // ADR 0017 D60
        let off = calendarsOff()
        return EventMatch.askedEvent(
            at: AppClock.now, in: call.bundleID, isBrowser: apps[call.bundleID]?.kind == .browser,
            among: schedule(of: call.bundleID)?.filter { !$0.isOff(off) } ?? [])?.title
    }

    private func ask(_ call: CallWatch.Call?) {
        askingEvent = call.flatMap { event(for: $0) }
        asking = call
    }

    private func evaluate() {
        let users = CallApp.users(
            of: recording.filter { apps[$0]?.isQuitting != true }, open: parts.open(),
            name: parts.name)
        for user in users {
            let id = user.app.bundleID
            if apps[id]?.kind == .unchecked {
                probe(user.app)
            } else if apps[id]?.kind == .browser, apps[id]?.tab == nil,
                seen?.unheard.contains(id) == false
            {
                readTab(of: user.app)
            }
        }
        let micUsers = users.map { user in
            let app = apps[user.app.bundleID]
            return CallWatch.MicUser(
                bundleID: user.app.bundleID, name: user.name, isBrowser: app?.kind == .browser,
                tab: app?.tab?.service,
                // ADR 0017 D35
                isSteady: app?.isSteady == true && app?.isChecked == true)
        }
        act(on: watch.micUsers(micUsers, rules: rules()))
        calls = watch.calls
        // ADR 0017 D54
        guard mayAsk else { return }
        for call in calls where apps[call.bundleID]?.awaitsSchedule == true {
            readCalendar(for: call.bundleID)
        }
    }

    private func probe(_ app: CallApp.OpenApp) {
        apps[app.bundleID]?.kind = .checking
        Task { [weak self, isBrowser = parts.isBrowser] in
            let found = await isBrowser(app.bundleID, app.pid)
            guard let self else { return }
            apps[app.bundleID]?.kind = found ? .browser : .native
            guard recording.contains(app.bundleID) else { return }
            evaluate()
        }
    }

    // ADR 0017 D48
    private func readTab(of app: CallApp.OpenApp) {
        let read = UUID()
        apps[app.bundleID]?.tab = .reading(read)
        Task { [weak self, site = parts.site] in
            let host = await site(app.pid)
            guard let self, apps[app.bundleID]?.tab == .reading(read),
                let service = host.flatMap(CallApps.service(atHost:))
            else { return }
            apps[app.bundleID]?.tab = .call(service)
            evaluate()
        }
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
                if case .held(let held, _)? = pending, held == call {
                    pending = nil
                    act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
                }
                graces.removeValue(forKey: call.id)?.cancel()
                if !recording.contains(call.bundleID) { apps[call.bundleID]?.tab = nil }
            case .start(let call):
                startOnceAllowed(call, byRule: true)
            case .grace(let call):
                startGrace(of: call)
            case .resume(let call):
                graces.removeValue(forKey: call.id)?.cancel()
            }
        }
    }

    private func startOnceAllowed(_ call: CallWatch.Call, byRule: Bool) {
        dropReads()
        guard canStart() else {
            if byRule {
                logger.notice("call watch: holds a start until the store opens")
            } else {
                logger.notice("call watch: holds a kept call until the store opens")
            }
            pending = .held(call, byRule: byRule)
            return
        }
        start(call, byRule: byRule)
    }

    private func start(_ call: CallWatch.Call, byRule: Bool) {
        logger.notice("call watch: starts a call its rule records")
        pending = .underWay
        // ADR 0017 D56
        let event = byRule ? event(for: call) : nil
        let starts = starts
        Task { [weak self] in
            let started = await starts?(call) == true
            guard let self else { return }
            pending = nil
            if !started { logger.error("call watch: a call its rule records did not start") }
            act(on: watch.meeting(isRunning: meetingRuns(), rules: rules()))
            if started, byRule { kept(Kept(call: call, event: event)) }
        }
    }

    // ADR 0017 D49
    private func forget(_ bundleID: String) {
        apps[bundleID]?.forget = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: MeetingCoordinator.endGrace)
            guard !Task.isCancelled else { return }
            self?.apps[bundleID]?.tab = nil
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
