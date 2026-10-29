import AwaazInsert
import Synchronization

/// Records posted strokes instead of sending them, optionally failing.
final class FakeKeyEvents: KeyEventPosting, Sendable {
    private let failing = Mutex(false)
    private let log: ActionLog

    init(log: ActionLog) {
        self.log = log
    }

    func post(_ stroke: KeyStroke) throws {
        if failing.withLock({ $0 }) {
            throw PasteFailure.keyEventUnavailable(stroke)
        }
        log.record(.post(stroke))
    }

    func fail() {
        failing.withLock { $0 = true }
    }
}
