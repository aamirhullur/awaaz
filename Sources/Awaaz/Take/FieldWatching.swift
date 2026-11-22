import AwaazCore
import AwaazInsert
import Foundation
import Synchronization

// ADR 0013 D78
nonisolated protocol FieldWatching: OwnWriteObserving {
    func watch(_ receipt: Receipt, take: UUID)
    // ADR 0009 D69
    func takeWillStart()
    func stop()
}

nonisolated extension FieldWatcher: FieldWatching {}

// ADR 0009 D70
nonisolated final class OwnWriteRelay: OwnWriteObserving {
    private let current = Mutex<(any FieldWatching)?>(nil)

    var watcher: (any FieldWatching)? {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    func awaazWillWrite(pid: pid_t?) {
        current.withLock { $0 }?.awaazWillWrite(pid: pid)
    }
}
