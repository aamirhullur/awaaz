import AppKit

// ADR 0001 D6
protocol FocusReturning {
    func returnFocus() async -> Bool
}

// ADR 0001 D7
final class PreviousAppFocus: FocusReturning {
    private var previous: pid_t?
    private let notices = Notices(in: NSWorkspace.shared.notificationCenter, queue: .main)
    private let activations = AppActivations()
    private let clock: any Clock<Duration>

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
        let own = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier, front != own {
            previous = front
        }
        notices.hearApp(NSWorkspace.didActivateApplicationNotification) { [weak self] app in
            let pid = app.processIdentifier
            guard pid != own else { return }
            self?.previous = pid
            self?.activations.activated(pid)
        }
    }

    func returnFocus() async -> Bool {
        // ADR 0013 D79
        guard !E2EMode.staysInBackground, let pid = previous,
            let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated
        else { return false }
        if !isFront(pid) {
            NSApplication.shared.yieldActivation(to: app)
            let front = await activations.bringToFront(
                pid, within: Self.budget, on: clock, isFront: { isFront(pid) },
                activate: { app.activate(from: .current) })
            guard front else { return false }
        }
        // ADR 0001 D8
        try? await Task.sleep(for: Self.settle)
        return isFront(pid)
    }

    private func isFront(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    private static let budget: Duration = .milliseconds(600)
    // ADR 0005 D21
    private static let settle: Duration = .milliseconds(120)
}

final class AppActivations {
    private var listeners: [UUID: AsyncStream<pid_t>.Continuation] = [:]

    func activated(_ pid: pid_t) {
        for listener in listeners.values {
            listener.yield(pid)
        }
    }

    // ADR 0001 D7
    func bringToFront(
        _ pid: pid_t, within budget: Duration, on clock: any Clock<Duration>,
        isFront: () -> Bool, activate: () -> Bool
    ) async -> Bool {
        let (notes, listener) = AsyncStream.makeStream(of: pid_t.self)
        let id = UUID()
        listeners[id] = listener
        defer {
            listeners[id] = nil
            listener.finish()
        }
        guard activate() else { return false }
        guard !isFront() else { return true }
        let activated = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await active in notes where active == pid {
                    return true
                }
                return false
            }
            group.addTask {
                try? await clock.sleep(for: budget)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        return activated || isFront()
    }
}
