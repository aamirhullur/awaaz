import Darwin
import Synchronization

/// The processes whose accessibility tree has already been switched on, so it happens once each.
final class SeenProcesses: Sendable {
    private let pids = Mutex(Set<pid_t>())

    /// Records the process and says whether this was its first sighting.
    func firstSighting(of pid: pid_t) -> Bool {
        pids.withLock { $0.insert(pid).inserted }
    }
}
