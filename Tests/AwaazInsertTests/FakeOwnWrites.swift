import AwaazInsert
import Darwin

/// Logs each own write it hears of.
final class FakeOwnWrites: OwnWriteObserving, Sendable {
    private let log: ActionLog

    init(log: ActionLog) {
        self.log = log
    }

    func awaazWillWrite(pid: pid_t?) {
        log.record(.ownWrite(pid))
    }
}
