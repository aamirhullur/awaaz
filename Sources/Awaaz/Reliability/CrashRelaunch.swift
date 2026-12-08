import Darwin
import Foundation
import Synchronization
import os

// ADR 0012 D13
nonisolated enum CrashRelaunch {
    private static let helper = Atomic<pid_t>(0)
    private static let started = Atomic<Bool>(false)
    private static let logger = Logger(subsystem: Logger.subsystem, category: "watchdog")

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
        // ADR 0012 D14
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
        defer { for argument in arguments { free(argument) } }
        var pid: pid_t = 0
        let error = posix_spawn(&pid, tool, &actions, &attributes, arguments, environ)
        guard error == 0 else {
            let reason = String(cString: strerror(error))
            logger.error("could not start the relaunch helper: \(reason, privacy: .public)")
            return
        }
        helper.store(pid, ordering: .releasing)
    }

    // ADR 0012 D15
    static func standDown() {
        let pid = helper.exchange(0, ordering: .acquiringAndReleasing)
        if pid > 0 {
            kill(pid, SIGTERM)
        }
    }
}
