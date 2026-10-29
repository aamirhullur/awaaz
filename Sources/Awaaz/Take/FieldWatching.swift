import AwaazCore
import AwaazInsert
import Foundation
import Synchronization

/// What learning from fixes asks of the field watcher, one seam so tests drive a whole fix with a
/// fake and never touch Accessibility. `FieldWatcher` is the real one.
nonisolated protocol FieldWatching: OwnWriteObserving {
    /// Starts watching the paste `receipt` records, for take `take`.
    func watch(_ receipt: Receipt, take: UUID)
    /// The next take's hotkey went down: the watches in the focused element go on, every other
    /// watch ends with what its region holds now.
    func takeWillStart()
    /// Ends every watch without a result, for good.
    func stop()
}

nonisolated extension FieldWatcher: FieldWatching {}

/// Hands Awaaz's own writes to whichever watcher runs now. The paster and the undoer are made
/// once and hold this, while the watcher itself is made when learning is turned on and stopped
/// when it is turned off; with no watcher the writes go nowhere.
nonisolated final class OwnWriteRelay: OwnWriteObserving {
    private let current = Mutex<(any FieldWatching)?>(nil)

    /// The watcher the writes go to, nil while learning is off.
    var watcher: (any FieldWatching)? {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    func awaazWillWrite(pid: pid_t?) {
        current.withLock { $0 }?.awaazWillWrite(pid: pid)
    }
}
