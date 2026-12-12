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

    static func exitNow() -> Never {
        Logger.app.fault("store still busy after quit, exiting without exit handlers")
        CrashRelaunch.standDown()
        _exit(0)
    }
}
