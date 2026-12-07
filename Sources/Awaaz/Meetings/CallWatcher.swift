import AppKit
import AwaazAudio
import AwaazCore
import AwaazInsert
import AwaazMeetings
import Observation
import os

// ADR 0017 D36
@Observable
final class CallWatcher {
    // ADR 0013 D80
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
        var clock: any Clock<Duration> = ContinuousClock()

        static var quiet: Parts {
            var parts = Parts()
            parts.inputUse = Silent()
            parts.open = { [] }
            parts.site = { _ in nil }
            return parts
        }
    }

    private struct Silent: InputUseWatching {
        func changes() -> AsyncStream<Set<String>> {
            AsyncStream { $0.finish() }
        }
    }

    private(set) var calls: [CallWatch.Call] = []
    private(set) var asking: CallWatch.Call?
    @ObservationIgnored var starts: ((CallWatch.Call) async -> Bool)?
    @ObservationIgnored var rules: () -> [String: CallRule] = { [:] }

    @ObservationIgnored private let parts: Parts
    @ObservationIgnored private var watch: CallWatch
    @ObservationIgnored private var browsers: [String: Bool] = [:]
    @ObservationIgnored private var tabs: [String: CallApps.Service?] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var graces: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let logger = Logger.app

    init(ownBundleID: String = AppFlavor.prodBundleID, parts: Parts = Parts()) {
        watch = CallWatch(ownBundleID: ownBundleID, recorders: CallApp.neverCallIDs)
        self.parts = parts
    }

    func follow() {
        guard following == nil else { return }
        let changes = parts.inputUse.changes()
        following = Task { [weak self] in
            for await apps in changes {
                await self?.saw(apps)
            }
        }
    }

    func recording(_ bundleID: String?) {
        act(on: watch.recording(bundleID))
    }

    func answered(_ call: CallWatch.Call) {
        watch.answered(call)
        if asking == call { asking = nil }
    }

    // ADR 0017 D36
    private func saw(_ apps: Set<String>) async {
        let users = CallApp.users(of: apps, open: parts.open(), name: parts.name)
        let onMicrophone = Set(users.map(\.app.bundleID))
        tabs = tabs.filter { onMicrophone.contains($0.key) }
        for user in users where browsers[user.app.bundleID] == nil {
            browsers[user.app.bundleID] = await parts.isBrowser(user.app.bundleID, user.app.pid)
        }
        for user in users
        where browsers[user.app.bundleID] == true && tabs[user.app.bundleID] == nil {
            let host = await parts.site(user.app.pid)
            tabs[user.app.bundleID] = .some(host.flatMap(CallApps.service(atHost:)))
        }
        let micUsers = users.map { user in
            CallWatch.MicUser(
                bundleID: user.app.bundleID, name: user.name,
                isBrowser: browsers[user.app.bundleID] ?? false,
                tab: tabs[user.app.bundleID] ?? nil)
        }
        let decisions = watch.micUsers(micUsers, rules: rules())
        calls = watch.calls
        logger.notice(
            "call watch: \(apps.count, privacy: .public) apps on the microphone, \(self.calls.count, privacy: .public) calls, \(self.calls.filter(\.isKnown).count, privacy: .public) known"
        )
        act(on: decisions)
    }

    private func act(on decisions: [CallWatch.Decision]) {
        for decision in decisions {
            switch decision {
            case .ask(let call):
                asking = call
                logger.notice("call watch: asks about a call")
            case .withdraw(let call), .ended(let call):
                if asking == call { asking = nil }
            case .start(let call):
                logger.notice("call watch: starts a call its rule records")
                let starts = starts
                Task { [weak self] in
                    guard await starts?(call) != true else { return }
                    self?.logger.error("call watch: a call its rule records did not start")
                    self?.recording(nil)
                }
            case .wait(let call):
                wait(for: call.bundleID)
            case .resume(let call):
                graces.removeValue(forKey: call.bundleID)?.cancel()
            }
        }
    }

    // ADR 0017 D36
    private func wait(for bundleID: String) {
        graces[bundleID]?.cancel()
        graces[bundleID] = Task { [weak self, clock = parts.clock] in
            try? await clock.sleep(for: MeetingCoordinator.endGrace)
            guard !Task.isCancelled, let self else { return }
            graces[bundleID] = nil
            act(on: watch.graceEnded(bundleID))
        }
    }
}
