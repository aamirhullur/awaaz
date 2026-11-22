import Darwin

enum Ending: Equatable, Sendable, CustomStringConvertible {
    // ADR 0010 D77
    case exited(Int32)
    // ADR 0010 D78
    case signaled(Int32)

    // ADR 0012 D31
    static let stopSignals: Set<Int32> = [SIGTERM, SIGINT, SIGHUP]

    // ADR 0012 D32
    init(waitStatus status: Int32) {
        let signal = status & 0x7f
        self = signal == 0 ? .exited((status >> 8) & 0xff) : .signaled(signal)
    }

    // ADR 0012 D33
    var isIntentional: Bool {
        switch self {
        case .exited(let status): status == 0
        case .signaled(let signal): Self.stopSignals.contains(signal)
        }
    }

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
