import GRDB
import Synchronization

// ADR 0016 D16
package final class MeetingSortingCompletion: Sendable {
    private let cancelled = Atomic<Bool>(false)

    package init() {}

    package func cancel() {
        cancelled.store(true, ordering: .sequentiallyConsistent)
    }

    func protect(_ db: Database) throws {
        try check()
        db.add(transactionObserver: Commit(completion: self), extent: .nextTransaction)
    }

    private func check() throws {
        if cancelled.load(ordering: .sequentiallyConsistent) {
            throw CancellationError()
        }
    }
    private final class Commit: TransactionObserver {
        private let completion: MeetingSortingCompletion

        init(completion: MeetingSortingCompletion) {
            self.completion = completion
        }

        func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { true }
        func databaseDidChange(with event: DatabaseEvent) {}
        func databaseWillCommit() throws { try completion.check() }
        func databaseDidCommit(_ db: Database) {}
        func databaseDidRollback(_ db: Database) {}
    }
}
