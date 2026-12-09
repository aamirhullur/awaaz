import AppKit
import AwaazCore
import Foundation
import Synchronization
import os

// ADR 0005 D230
/// Watches each paste's region in the field it landed in until the person is done with it, then reports what it became.
public final class FieldWatcher: OwnWriteObserving, Sendable {
    private enum Command: Sendable {
        case watch(Receipt, take: UUID, at: Double)
        case takeWillStart
        case ownWrite(pid_t?, at: Double)
        case appTerminated(pid_t)
        case endAll(FieldWatchEngine.Stop)
    }

    private struct Inbox {
        var runLoop: CFRunLoop?
        var commands: [Command] = []
        var stopped = false
        var finished = false
    }

    // ADR 0005 D99
    private final class Worker {
        let engine: FieldWatchEngine
        let clock: any InputClock
        var timer: CFRunLoopTimer?
        var ticking = false
        let interval: Double

        init(engine: FieldWatchEngine, clock: any InputClock, interval: Double) {
            self.engine = engine
            self.clock = clock
            self.interval = interval
        }

        // ADR 0005 D100
        func reschedule() {
            guard let timer else { return }
            if engine.isIdle {
                CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + 1e9)
                ticking = false
            } else if !ticking {
                CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + interval)
                ticking = true
            }
            // ADR 0004 D87
            clock.watchKeys(ticking)
        }
    }

    // ADR 0005 D101
    private final class Confined: @unchecked Sendable {
        var worker: Worker?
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
        send(.watch(receipt, take: take, at: clock.now))
    }

    // ADR 0005 D228
    /// The next take's hotkey went down: watches in the focused element re-read and go on, every other watch ends.
    public func takeWillStart() {
        send(.takeWillStart)
    }

    // ADR 0005 D227
    /// Awaaz is about to write into pid's focused element: a paste, a rewrite, Undo Last Take or Put back.
    public func awaazWillWrite(pid: pid_t?) {
        send(.ownWrite(pid, at: clock.now))
    }

    var isFinished: Bool { inbox.withLock { $0.finished } }

    /// Ends every watch without a result and stops the thread. Safe to call more than once.
    public func stop() {
        send(.endAll(.stopped))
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
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
        CFRunLoopWakeUp(runLoop)
    }

    private func send(_ command: Command) {
        let runLoop: CFRunLoop? = inbox.withLock { inbox in
            guard !inbox.stopped else { return nil }
            inbox.commands.append(command)
            return inbox.runLoop
        }
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [self] in drain() }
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
        let worker = Worker(engine: engine, clock: clock, interval: interval)
        engine.system.handler = { [unowned worker] event in
            worker.engine.handle(event)
            worker.reschedule()
        }
        let timer = CFRunLoopTimerCreateWithHandler(
            kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + 1e9, interval, 0, 0
        ) { [unowned worker] _ in
            worker.engine.tick()
            worker.reschedule()
        }
        let runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddTimer(runLoop, timer, .commonModes)
        worker.timer = timer
        confined.worker = worker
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
        confined.worker = nil
        Log.watch.debug("field watcher thread finished")
    }

    // ADR 0005 D104
    private func drain() {
        let commands = inbox.withLock { inbox in
            defer { inbox.commands.removeAll() }
            return inbox.commands
        }
        guard let worker = confined.worker else { return }
        for command in commands {
            switch command {
            case .watch(let receipt, let take, let time):
                worker.engine.begin(receipt, take: take, at: time)
            case .takeWillStart:
                worker.engine.takeWillStart()
            case .ownWrite(let pid, let time):
                worker.engine.ownWrite(pid: pid, at: time)
            case .appTerminated(let pid):
                worker.engine.appTerminated(pid)
            case .endAll(let stop):
                worker.engine.endAll(stop)
            }
        }
        worker.reschedule()
    }

    // ADR 0005 D105
    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.withLock { observers in
            for name in [
                NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                NSWorkspace.sessionDidResignActiveNotification,
            ] {
                observers.append(
                    center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                        self?.send(.endAll(.systemAsleep))
                    })
            }
            observers.append(
                center.addObserver(
                    forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                    queue: nil
                ) { [weak self] notification in
                    let app =
                        notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication
                    guard let pid = app?.processIdentifier else { return }
                    self?.send(.appTerminated(pid))
                })
            observers.append(
                DistributedNotificationCenter.default().addObserver(
                    forName: Notification.Name("com.apple.screenIsLocked"), object: nil,
                    queue: nil
                ) { [weak self] _ in
                    self?.send(.endAll(.systemAsleep))
                })
        }
    }
}
