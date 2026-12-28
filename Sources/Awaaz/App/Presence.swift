import AppKit
import Observation
import os

// ADR 0010 D31
@Observable
final class Presence {
    static let shared = Presence()

    var showsInMenuBar: Bool {
        didSet { defaults.set(showsInMenuBar, forKey: SettingsKey.showsInMenuBar) }
    }

    // ADR 0010 D32
    var showsInDock: Bool {
        didSet {
            defaults.set(showsInDock, forKey: SettingsKey.showsInDock)
            applyPolicy()
        }
    }

    // ADR 0010 D33
    private(set) var hasOpenWindow = false

    @ObservationIgnored private let defaults: UserDefaults
    // ADR 0013 D20
    @ObservationIgnored private let appliesPolicy: Bool
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    // ADR 0010 D34
    @ObservationIgnored private weak var previousApp: NSRunningApplication?
    // ADR 0010 D35
    @ObservationIgnored private var hasActivatedAsRegular = false

    init(defaults: UserDefaults = .standard, appliesPolicy: Bool = true) {
        self.defaults = defaults
        self.appliesPolicy = appliesPolicy
        let storedMenuBar = defaults.object(forKey: SettingsKey.showsInMenuBar) as? Bool ?? true
        let storedDock = defaults.object(forKey: SettingsKey.showsInDock) as? Bool ?? true
        showsInDock = storedDock
        showsInMenuBar = PresencePolicy.launchShowsInMenuBar(
            showsInDock: storedDock, showsInMenuBar: storedMenuBar)
        if showsInMenuBar != storedMenuBar {
            Logger.app.info("presence: menu bar icon back on, the Dock icon was off too")
            defaults.set(true, forKey: SettingsKey.showsInMenuBar)
        }
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.willCloseNotification,
        ]
        for name in names {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let window = note.object as? NSWindow
                    let closing = note.name == NSWindow.willCloseNotification
                    MainActor.assumeIsolated {
                        guard let window, Self.isReal(window) else { return }
                        self?.windowsChanged(closing: closing ? window : nil)
                    }
                })
        }
        windowsChanged(closing: nil)
        applyPolicy()
    }

    // ADR 0010 D36
    func rememberFrontApp() {
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current else { return }
        previousApp = front
    }

    func bringForward(_ id: String? = nil) {
        // ADR 0013 D21
        guard !E2EMode.staysInBackground else {
            windowsChanged(closing: nil)
            return
        }
        NSApplication.shared.activate()
        for window in NSApplication.shared.windows where Self.isReal(window) {
            if let id {
                guard window.identifier?.rawValue.hasPrefix(id) == true else { continue }
            } else {
                // ADR 0010 D40
                guard window.isVisible || window.isMiniaturized else { continue }
            }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        // ADR 0010 D37
        windowsChanged(closing: nil)
    }

    private static func isReal(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel)
    }

    // ADR 0010 D38
    private func windowsChanged(closing: NSWindow?) {
        let application = NSApplication.shared
        guard !application.isHidden else { return }
        let open = application.windows.contains { window in
            window !== closing
                && PresencePolicy.countsAsOpen(
                    isTitled: window.styleMask.contains(.titled), isPanel: window is NSPanel,
                    isVisible: window.isVisible, isMiniaturized: window.isMiniaturized)
        }
        guard open != hasOpenWindow else { return }
        hasOpenWindow = open
        Logger.app.info("presence: window open \(open)")
        if !open {
            handFocusBack()
        }
    }

    private func applyPolicy() {
        guard appliesPolicy else { return }
        let application = NSApplication.shared
        let target = PresencePolicy.activationPolicy(showsInDock: showsInDock)
        guard target != application.activationPolicy() else { return }
        Logger.app.info("presence: policy \(target == .regular ? "regular" : "accessory")")
        if target == .regular {
            // ADR 0010 D39
            if application.isActive || hasOpenWindow {
                activateAsRegular()
            } else {
                application.setActivationPolicy(.regular)
            }
            return
        }
        application.setActivationPolicy(.accessory)
        // ADR 0010 D40
        if hasOpenWindow {
            bringForward()
        }
    }

    // ADR 0010 D41
    private func activateAsRegular() {
        // ADR 0013 D22
        if E2EMode.staysInBackground {
            NSApplication.shared.setActivationPolicy(.regular)
            return
        }
        guard hasActivatedAsRegular else {
            hasActivatedAsRegular = true
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first?.activate()
            Task {
                try? await Task.sleep(for: Self.dockHop)
                activateAsRegular()
            }
            return
        }
        if let front = NSWorkspace.shared.frontmostApplication, front != .current {
            NSRunningApplication.current.activate(from: front)
        } else {
            NSApplication.shared.activate()
        }
        // ADR 0010 D42
        guard PresencePolicy.activationPolicy(showsInDock: showsInDock) == .regular else { return }
        NSApplication.shared.setActivationPolicy(.regular)
        bringForward()
    }

    // ADR 0010 D43
    private func handFocusBack() {
        let application = NSApplication.shared
        guard application.isActive, !E2EMode.staysInBackground else { return }
        if let previousApp, !previousApp.isTerminated {
            application.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        } else {
            application.deactivate()
        }
        previousApp = nil
    }

    // ADR 0010 D44
    private static let dockHop: Duration = .milliseconds(200)
}
