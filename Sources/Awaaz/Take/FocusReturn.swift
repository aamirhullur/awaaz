import AppKit

// ADR 0001 D6
protocol FocusReturning {
    func returnFocus() async -> Bool
}

// ADR 0001 D7
final class PreviousAppFocus: FocusReturning {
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
        // ADR 0013 D79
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
        // ADR 0001 D8
        try? await Task.sleep(for: Self.settle)
        return isFront(pid)
    }

    private func isFront(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private static let budget: Duration = .milliseconds(600)
    private static let poll: Duration = .milliseconds(20)
    // ADR 0005 D21
    private static let settle: Duration = .milliseconds(120)
}
