import AppKit
import AwaazCore
import AwaazStore
import Synchronization
import os

// ADR 0012 D73
enum Quit {
    nonisolated static let storeClose: Duration = .seconds(3)

    static func answer(
        _ quit: (@MainActor () async -> Bool)?, reply: @escaping @MainActor (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        guard let quit else { return .terminateNow }
        Task {
            reply(await quit())
        }
        return .terminateLater
    }

    private nonisolated final class First: Sendable {
        private let waiting: Mutex<CheckedContinuation<Bool, Never>?>

        init(_ continuation: CheckedContinuation<Bool, Never>) {
            waiting = Mutex(continuation)
        }

        func resume(_ value: Bool) {
            let continuation = waiting.withLock { waiting in
                defer { waiting = nil }
                return waiting
            }
            continuation?.resume(returning: value)
        }
    }

    static func close(
        _ opening: @escaping @MainActor () async -> TakeStore?, clock: any Clock<Duration>
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            let first = First(continuation)
            let bound = Task { @MainActor in
                try? await clock.sleep(for: Quit.storeClose)
                first.resume(false)
            }
            Task { @MainActor in
                if let store = await opening() {
                    first.resume(await Quit.closing(store))
                } else {
                    first.resume(true)
                }
                bound.cancel()
            }
        }
    }

    private nonisolated static func closing(_ store: TakeStore) async -> Bool {
        await Blocking.run {
            do {
                try store.close()
                return true
            } catch {
                Logger.app.error("store not closed at quit: \(error)")
                return false
            }
        }
    }

    static func reply(to sender: NSApplication) -> NSApplication.TerminateReply {
        answer(AppDelegate.quit) { closed in
            guard closed else { exitNow() }
            sender.reply(toApplicationShouldTerminate: true)
        }
    }

    static func exitNow() -> Never {
        Logger.app.fault("store still busy after quit, exiting without exit handlers")
        cutOff(0)
    }

    // ADR 0012 D74
    nonisolated struct Ending: Sendable, Equatable {
        let code: Int32
        let closed: Bool
    }

    struct Headless {
        let quit: @MainActor () async -> Bool
        let ending: Task<Ending, Never>
    }

    static func headless(
        _ job: @escaping @MainActor (HeadlessStore) async -> Int32,
        store: HeadlessStore = HeadlessStore(), clock: any Clock<Duration> = ContinuousClock()
    ) -> Headless {
        let close: @MainActor () async -> Bool = {
            await Quit.close({ await store.opened }, clock: clock)
        }
        // ADR 0002 D4
        let ending = Task(priority: .userInitiated) {
            let code = await job(store)
            return Ending(code: code, closed: await close())
        }
        return Headless(quit: close, ending: ending)
    }

    static func run(_ job: @escaping @MainActor (HeadlessStore) async -> Int32) {
        let started = headless(job)
        AppDelegate.quit = started.quit
        Task {
            let ending = await started.ending.value
            guard ending.closed else {
                Logger.app.fault(
                    "store still busy after a headless job, exiting without exit handlers")
                cutOff(ending.code)
            }
            end(ending.code)
        }
    }

    nonisolated static func end(_ code: Int32) -> Never {
        exit(code)
    }

    nonisolated static func cutOff(_ code: Int32) -> Never {
        CrashRelaunch.standDown()
        _exit(code)
    }
}
