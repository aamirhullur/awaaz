import AppKit
import AwaazCore
import Foundation
import Synchronization
import os

// ADR 0005 D230
/// Watches each paste's region in the field it landed in until the person is done with it, then reports what it became.
public final class FieldWatcher: OwnWriteObserving, Sendable {
    private struct Inbox {
        var runLoop: CFRunLoop?
        var commands: [@Sendable (FieldWatchEngine) -> Void] = []
        var stopped = false
        var finished = false
    }

    // ADR 0005 D101
    private final class Confined: @unchecked Sendable {
        // ADR 0005 D99
        var parts: (engine: FieldWatchEngine, timer: CFRunLoopTimer)?
        var isTicking = false
    }

    // ADR 0005 D102
    static let pollInterval = 0.25

    private let inbox = Mutex(Inbox())
    private let confined = Confined()
    private let makeSystem: @Sendable () -> any FieldWatchSystem
    private let clock: any InputClock
    private let interval: Double
    private let onResult: @MainActor @Sendable (FieldWatchResult) -> Void
    private let workspaceObservers = Mutex<[any NSObjectProtocol]>([])

    /// The production watcher, judging edits by the person's keys; onResult gets each result on the main actor.
    public convenience init(
        keys: PersonKeys, onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void
    ) {
        self.init(
            system: { AccessibilityWatchSystem() }, clock: SystemInputClock(keys: keys),
            interval: Self.pollInterval, onResult: onResult)
        observeWorkspace()
    }

    // ADR 0005 D103
    init(
        system: @escaping @Sendable () -> any FieldWatchSystem, clock: any InputClock,
        interval: Double, onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void
    ) {
        makeSystem = system
        self.clock = clock
        self.interval = interval
        self.onResult = onResult
        let thread = Thread { [self] in run() }
        thread.name = "com.razah.awaaz.watch"
        thread.qualityOfService = .utility
        thread.start()
    }

    // ADR 0005 D229
    /// Starts watching the paste receipt records; call right after the paste, from any thread.
    public func watch(_ receipt: Receipt, take: UUID) {
        let time = clock.now
        send { $0.begin(receipt, take: take, at: time) }
    }

    // ADR 0005 D228
    /// The next take's hotkey went down: watches in the focused element re-read and go on, every other watch ends.
    public func takeWillStart() {
        send { $0.takeWillStart() }
    }

    // ADR 0005 D227
    /// Awaaz is about to write into pid's focused element: a paste, a rewrite, Undo Last Take or Put back.
    public func awaazWillWrite(pid: pid_t?) {
        let time = clock.now
        send { $0.ownWrite(pid: pid, at: time) }
    }

    var isFinished: Bool { inbox.withLock { $0.finished } }

    /// Ends every watch without a result and stops the thread. Safe to call more than once.
    public func stop() {
        send { $0.endAll(.stopped) }
        let runLoop: CFRunLoop? = inbox.withLock { inbox in
            inbox.stopped = true
            return inbox.runLoop
        }
        let observers = workspaceObservers.withLock { observers in
            defer { observers.removeAll() }
            return observers
        }
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        perform(on: runLoop) { CFRunLoopStop(CFRunLoopGetCurrent()) }
    }

    private func send(_ command: @escaping @Sendable (FieldWatchEngine) -> Void) {
        let runLoop: CFRunLoop? = inbox.withLock { inbox in
            guard !inbox.stopped else { return nil }
            inbox.commands.append(command)
            return inbox.runLoop
        }
        perform(on: runLoop) { [self] in drain() }
    }

    private func perform(on runLoop: CFRunLoop?, _ work: @escaping @Sendable () -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }

    private func run() {
        defer { inbox.withLock { $0.finished = true } }
        let onResult = onResult
        let engine = FieldWatchEngine(system: makeSystem(), clock: clock) { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { onResult(result) }
            }
        }
        engine.system.handler = { [unowned self, unowned engine] event in
            engine.handle(event)
            self.reschedule()
        }
        let timer = CFRunLoopTimerCreateWithHandler(
            kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 1e9, interval, 0, 0
        ) { [unowned self, unowned engine] _ in
            engine.tick()
            self.reschedule()
        }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
        if let timer { confined.parts = (engine, timer) }
        let stopped = inbox.withLock { inbox in
            inbox.runLoop = CFRunLoopGetCurrent()
            return inbox.stopped
        }
        guard !stopped else { return }
        drain()
        CFRunLoopRun()
        engine.endAll(.stopped)
        clock.watchKeys(false)
        CFRunLoopTimerInvalidate(timer)
        confined.parts = nil
        Log.watch.debug("field watcher thread finished")
    }

    // ADR 0005 D104
    private func drain() {
        let commands = inbox.withLock { inbox in
            defer { inbox.commands.removeAll() }
            return inbox.commands
        }
        guard let engine = confined.parts?.engine else { return }
        for command in commands {
            command(engine)
        }
        reschedule()
    }

    // ADR 0005 D100
    private func reschedule() {
        guard let (engine, timer) = confined.parts else { return }
        if confined.isTicking == engine.isIdle {
            confined.isTicking.toggle()
            CFRunLoopTimerSetNextFireDate(
                timer, CFAbsoluteTimeGetCurrent() + (confined.isTicking ? interval : 1e9))
        }
        // ADR 0004 D87
        clock.watchKeys(confined.isTicking)
    }

    // ADR 0005 D105
    private func observeWorkspace() {
        let workspace = NSWorkspace.shared.notificationCenter
        let asleep: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification),
            (
                DistributedNotificationCenter.default(),
                Notification.Name("com.apple.screenIsLocked")
            ),
        ]
        workspaceObservers.withLock { observers in
            for (center, name) in asleep {
                observers.append(
                    center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                        self?.send { $0.endAll(.systemAsleep) }
                    })
            }
            observers.append(
                workspace.addObserver(
                    forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                    queue: nil
                ) { [weak self] notification in
                    let app =
                        notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication
                    guard let pid = app?.processIdentifier else { return }
                    self?.send { $0.appTerminated(pid) }
                })
        }
    }
}
