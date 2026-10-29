import Darwin

/// How the app ended, read from its wait status.
enum Ending: Equatable, Sendable, CustomStringConvertible {
    /// It called exit with this status: 0 for a Quit, a logout, a restart or a shutdown.
    case exited(Int32)
    /// A signal ended it: a crash (SIGSEGV, SIGBUS, SIGILL, SIGTRAP from a Swift trap, SIGABRT
    /// from an uncaught exception), a kill, or a request to stop.
    case signaled(Int32)

    /// The signals a person or a script sends to stop the app: SIGTERM is what script/run.sh and
    /// script/release.sh send with pkill before they open a new build, and what launchd sends at
    /// logout; SIGINT and SIGHUP come from a terminal.
    static let stopSignals: Set<Int32> = [SIGTERM, SIGINT, SIGHUP]

    /// The ending a wait status describes, decoded as the <sys/wait.h> macros do, which Swift
    /// does not import.
    init(waitStatus status: Int32) {
        let signal = status & 0x7f
        self = signal == 0 ? .exited((status >> 8) & 0xff) : .signaled(signal)
    }

    /// Whether it ended on purpose: a clean exit, or a signal sent to stop it. Anything else, a
    /// SIGKILL from the kernel short of memory included, is a crash.
    var isIntentional: Bool {
        switch self {
        case .exited(let status): status == 0
        case .signaled(let signal): Self.stopSignals.contains(signal)
        }
    }

    /// For the log: exit status 1, signal 11 (SIGSEGV).
    var description: String {
        switch self {
        case .exited(let status): "exit status \(status)"
        case .signaled(let signal):
            Self.signalNames[signal].map { "signal \(signal) (\($0))" } ?? "signal \(signal)"
        }
    }

    private static let signalNames: [Int32: String] = [
        SIGHUP: "SIGHUP", SIGINT: "SIGINT", SIGQUIT: "SIGQUIT", SIGILL: "SIGILL",
        SIGTRAP: "SIGTRAP", SIGABRT: "SIGABRT", SIGFPE: "SIGFPE", SIGKILL: "SIGKILL",
        SIGBUS: "SIGBUS", SIGSEGV: "SIGSEGV", SIGSYS: "SIGSYS", SIGPIPE: "SIGPIPE",
        SIGTERM: "SIGTERM", SIGXCPU: "SIGXCPU",
    ]
}
