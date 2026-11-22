import Darwin
import Synchronization

// ADR 0005 D144
final class SeenProcesses: Sendable {
    private let pids = Mutex(Set<pid_t>())

    func firstSighting(of pid: pid_t) -> Bool {
        pids.withLock { $0.insert(pid).inserted }
    }
}
