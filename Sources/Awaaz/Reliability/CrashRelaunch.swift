import Darwin
import Foundation
import Synchronization
import os

/// A crash costs seconds, not the app. At launch the app starts AwaazRelaunch from
/// Contents/Helpers, a process of its own that waits for this one to end and reads its exit
/// status from the kernel: a crash (SIGSEGV, SIGABRT from an uncaught exception, SIGTRAP from a
/// Swift trap, a SIGKILL, a nonzero exit) opens the app again, at most three times in two
/// minutes; an exit status of 0 (a Quit, a logout, a restart, a shutdown) and a SIGTERM (the
/// scripts' pkill, launchd at logout) never do (2026-10-04: Awaaz Dev crashed several times in
/// an evening and stayed gone until the missing menu bar icon gave it away).
///
/// Nothing changes inside the app: no signal handler, so a crash crashes exactly as before and
/// macOS writes its report. The helper rather than a LaunchAgent with KeepAlive, which would
/// start the binary outside Launch Services, restart it after every pkill and throttle it to a
/// start every 10 s.
nonisolated enum CrashRelaunch {
    /// The helper's pid once started; 0 before, and after it is stood down.
    private static let helper = Atomic<pid_t>(0)
    private static let started = Atomic<Bool>(false)
    private static let logger = Logger(subsystem: Logger.subsystem, category: "watchdog")

    /// Starts the helper; once.
    static func start() {
        guard !started.exchange(true, ordering: .relaxed) else { return }
        let bundle = Bundle.main.bundleURL.path(percentEncoded: false)
        let tool = Bundle.main.bundleURL.appending(path: "Contents/Helpers/AwaazRelaunch")
            .path(percentEncoded: false)
        guard FileManager.default.isExecutableFile(atPath: tool) else {
            logger.error("no relaunch helper at \(tool, privacy: .public), crashes stay closed")
            return
        }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // A session of its own, out of the app's process group; no descriptor of the app's; and
        // default signal handling, so the SIGTERM that stands it down always ends it.
        posix_spawnattr_setflags(
            &attributes,
            Int16(
                POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF
                    | POSIX_SPAWN_SETSIGMASK))
        var every = sigset_t()
        sigfillset(&every)
        posix_spawnattr_setsigdefault(&attributes, &every)
        var none = sigset_t()
        sigemptyset(&none)
        posix_spawnattr_setsigmask(&attributes, &none)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for descriptor: Int32 in 0...2 {
            posix_spawn_file_actions_addopen(
                &actions, descriptor, "/dev/null", descriptor == 0 ? O_RDONLY : O_WRONLY, 0)
        }
        let arguments = [tool, bundle].map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        var pid: pid_t = 0
        let error = posix_spawn(&pid, tool, &actions, &attributes, arguments, environ)
        guard error == 0 else {
            let reason = String(cString: strerror(error))
            logger.error("could not start the relaunch helper: \(reason, privacy: .public)")
            return
        }
        helper.store(pid, ordering: .releasing)
    }

    /// Sends the helper away, so the end that follows is never taken for a crash: a Quit, which
    /// can still crash on its way out, and the watchdog's freeze restart, which opens the app
    /// itself. Lock free, for the watchdog calls it with the main thread stuck.
    static func standDown() {
        let pid = helper.exchange(0, ordering: .acquiringAndReleasing)
        if pid > 0 {
            kill(pid, SIGTERM)
        }
    }
}
