import AppKit

/// Gives the keyboard focus back to the app that had it before awaaz came to the front, so
/// Paste again, clicked in awaaz's own window, pastes where the person was working.
protocol FocusReturning {
    /// Brings that app back to the front and waits for it to settle; returns whether it is in
    /// front now. False leaves awaaz in front, and the take goes on the clipboard instead.
    func returnFocus() async -> Bool
}

/// The real focus return: remembers the last app other than awaaz to become active, and on
/// Paste again yields awaaz's activation to it, the cooperative activation of macOS 14 and
/// later that an active app may always do. awaaz stays open behind it, the Takes page where
/// it was, rather than hiding, so the next miss is a click away.
///
/// It listens to the workspace's activation notifications from the coordinator's start: one
/// note per app switch and nothing between, so idle still costs nothing.
final class PreviousAppFocus: FocusReturning {
    /// The last app other than awaaz that became active.
    private var previous: pid_t?
    private var observer: (any NSObjectProtocol)?

    init() {
        let own = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, front != own {
            previous = front
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier, pid != own else { return }
            MainActor.assumeIsolated { self?.previous = pid }
        }
    }

    isolated deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func returnFocus() async -> Bool {
        // An E2E run never moves the focus: the app in front is the person's, not the test's.
        guard !E2EMode.staysInBackground, let pid = previous,
            let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated
        else { return false }
        if !isFront(pid) {
            NSApplication.shared.yieldActivation(to: app)
            guard app.activate(from: .current) else { return false }
            let clock = ContinuousClock()
            let deadline = clock.now + Self.budget
            while !isFront(pid) {
                guard clock.now < deadline else { return false }
                try? await Task.sleep(for: Self.poll)
            }
        }
        // The app puts its key window's focused field back a moment after it is in front.
        try? await Task.sleep(for: Self.settle)
        return isFront(pid)
    }

    private func isFront(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    /// How long the app before awaaz gets to come back to the front.
    private static let budget: Duration = .milliseconds(600)
    /// How often its coming back is checked, only during that budget.
    private static let poll: Duration = .milliseconds(20)
    /// How long it then gets to put its focus back before the field is read.
    private static let settle: Duration = .milliseconds(120)
}
