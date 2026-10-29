import AppKit
import AwaazCore
import Foundation
import Synchronization
import os

/// Watches each paste's region in the field it landed in until the person is done with it, then
/// reports what the region became. Everything runs on its own thread and run loop, like the
/// hotkey tap: one Accessibility call can block for 0.2 s and the main thread never makes one.
/// Calls from the app only queue a command and return. A watch per paste: a message dictated in
/// several takes has one for each take in its element, and they end together when it is sent.
public final class FieldWatcher: OwnWriteObserving, Sendable {
    /// What the app asks of the watcher thread.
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
    }

    /// The parts that live on the watcher thread.
    private final class Worker {
        let engine: FieldWatchEngine
        var timer: CFRunLoopTimer?
        var ticking = false
        let interval: Double

        init(engine: FieldWatchEngine, interval: Double) {
            self.engine = engine
            self.interval = interval
        }

        /// Runs the poll only while something is read back or watched.
        func reschedule() {
            guard let timer else { return }
            if engine.isIdle {
                CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + 1e9)
                ticking = false
            } else if !ticking {
                CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + interval)
                ticking = true
            }
        }
    }

    /// The worker, set and read only on the watcher thread, which is what makes the unchecked
    /// conformance sound.
    private final class Confined: @unchecked Sendable {
        var worker: Worker?
    }

    /// How often the watcher polls apps that send no notifications.
    static let pollInterval = 0.25

    private let inbox = Mutex(Inbox())
    private let confined = Confined()
    private let makeSystem: @Sendable () -> any FieldWatchSystem
    private let clock: any InputClock
    private let interval: Double
    private let onResult: @MainActor @Sendable (FieldWatchResult) -> Void
    private let workspaceObservers = Mutex<[any NSObjectProtocol]>([])

    /// The production watcher: the Accessibility API, the session's input state, and the
    /// workspace's sleep, lock and quit notifications. `onResult` gets each result on the main
    /// actor.
    public convenience init(onResult: @escaping @MainActor @Sendable (FieldWatchResult) -> Void) {
        self.init(
            system: { AccessibilityWatchSystem() }, clock: SystemInputClock(),
            interval: Self.pollInterval, onResult: onResult)
        observeWorkspace()
    }

    /// A watcher over the given seams; `system` is called once, on the watcher thread.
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

    /// Starts watching the paste `receipt` records; call right after the paste, from any thread.
    /// The element focused now is held, read back once the paste shows, and watched only if the
    /// text is found where it should be.
    public func watch(_ receipt: Receipt, take: UUID) {
        send(.watch(receipt, take: take, at: clock.now))
    }

    /// The next take's hotkey went down: before that take's paste lands, the watches in the
    /// focused element read their regions once more and go on, and every other watch ends with
    /// what its region holds now.
    public func takeWillStart() {
        send(.takeWillStart)
    }

    /// Awaaz is about to write into `pid`'s focused element: a paste, a rewrite over a selection,
    /// Undo Last Take or Put back. The paster and the undoer call it when given the watcher.
    public func awaazWillWrite(pid: pid_t?) {
        send(.ownWrite(pid, at: clock.now))
    }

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
        let onResult = onResult
        let engine = FieldWatchEngine(system: makeSystem(), clock: clock) { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { onResult(result) }
            }
        }
        let worker = Worker(engine: engine, interval: interval)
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
        CFRunLoopTimerInvalidate(timer)
        confined.worker = nil
        Log.watch.debug("field watcher thread finished")
    }

    /// Runs every queued command, on the watcher thread.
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

    /// Ends watches without a result when the Mac sleeps, its screens sleep or lock, the session
    /// switches to another user, or the watched app quits.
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
