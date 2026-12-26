import AppKit
import AwaazCore
import AwaazMeetings
import Observation

// ADR 0017 D50
enum ManualStart: Hashable {
    case app(CallApp)
    case everyApp

    var source: MeetingCoordinator.Source {
        switch self {
        case .app(let app): .chosen(app: app.bundleID, name: app.name)
        case .everyApp: .everyApp
        }
    }

    func duplicates(_ found: [CallApp]) -> Bool {
        guard case .app(let app) = self else { return false }
        return found.contains { $0.bundleID == app.bundleID }
    }
}

// ADR 0017 D50
@Observable
final class FrontCallApp {
    struct Front: Equatable {
        let pid: pid_t
        let bundleID: String
        let name: String

        init(pid: pid_t, bundleID: String, name: String) {
            self.pid = pid
            self.bundleID = bundleID
            self.name = name
        }

        init?(_ app: NSRunningApplication) {
            guard let bundleID = app.bundleIdentifier else { return nil }
            self.init(
                pid: app.processIdentifier, bundleID: bundleID,
                name: app.localizedName ?? bundleID)
        }
    }

    struct Parts {
        var workspace: NotificationCenter = NSWorkspace.shared.notificationCenter
        var front: () -> Front? = { NSWorkspace.shared.frontmostApplication.flatMap { Front($0) } }
        var read: (NSRunningApplication) -> Front? = { Front($0) }
        var isBrowser: (String, pid_t) async -> Bool = { await Browsers.contains($0, pid: $1) }

        static var quiet: Parts {
            var parts = Parts()
            parts.workspace = NotificationCenter()
            parts.front = { nil }
            parts.isBrowser = { _, _ in false }
            return parts
        }
    }

    private(set) var app: CallApp?
    var start: ManualStart { app.map(ManualStart.app) ?? .everyApp }

    @ObservationIgnored private let parts: Parts
    @ObservationIgnored private var following: pid_t?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var reading: Task<Void, Never>?

    init(parts: Parts = Parts()) {
        self.parts = parts
    }

    isolated deinit { stop() }

    func follow() {
        guard observers.isEmpty else { return }
        if let front = parts.front() { activated(front) }
        let noticed: @Sendable (Notification) -> Void = { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let quit = note.name == NSWorkspace.didTerminateApplicationNotification
            MainActor.assumeIsolated {
                guard let app else { return }
                self?.noticed(app, quit: quit)
            }
        }
        observers = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ].map { name in
            parts.workspace.addObserver(forName: name, object: nil, queue: .main, using: noticed)
        }
    }

    private func noticed(_ app: NSRunningApplication, quit: Bool) {
        guard let front = parts.read(app) else { return }
        if quit {
            self.quit(front)
        } else {
            activated(front)
        }
    }

    func stop() {
        for observer in observers { parts.workspace.removeObserver(observer) }
        observers = []
        reading?.cancel()
        reading = nil
    }

    func quit(_ front: Front) {
        guard following == front.pid else { return }
        following = nil
        reading?.cancel()
        reading = nil
        app = nil
    }

    func activated(_ front: Front) {
        BenchCount.hit("FrontCallApp.activated")
        guard !AppFlavor.isAwaaz(front.bundleID) else { return }
        reading?.cancel()
        reading = nil
        following = front.pid
        let app = CallApp(bundleID: front.bundleID, name: front.name)
        guard !CallApp.neverCallIDs.contains(front.bundleID.lowercased()) else {
            self.app = nil
            return
        }
        if CallApps.service(ofApp: front.bundleID) != nil || Browsers.contains(front.bundleID) {
            self.app = app
            return
        }
        self.app = nil
        let isBrowser = parts.isBrowser
        reading = Task { [weak self] in
            let browser = await isBrowser(front.bundleID, front.pid)
            guard !Task.isCancelled, browser else { return }
            self?.app = app
        }
    }

    func settled() async {
        await reading?.value
    }
}
