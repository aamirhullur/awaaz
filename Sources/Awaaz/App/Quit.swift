import AppKit
import AwaazCore
import AwaazStore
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

    static func close(
        _ opening: @escaping @MainActor () async -> TakeStore?, clock: any Clock<Duration>
    ) async -> Bool {
        let (closed, done) = AsyncStream<Bool>.makeStream()
        Task { @MainActor in
            guard let store = await opening() else {
                done.yield(true)
                return done.finish()
            }
            done.yield(await Quit.closing(store))
            done.finish()
        }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                for await value in closed { return value }
                return false
            }
            group.addTask { @MainActor in
                try? await clock.sleep(for: Quit.storeClose)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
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
