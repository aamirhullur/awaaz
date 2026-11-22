import Synchronization

final class ActionLog: Sendable {
    private let entries = Mutex<[PasteAction]>([])

    var actions: [PasteAction] {
        entries.withLock { $0 }
    }

    func record(_ action: PasteAction) {
        entries.withLock { $0.append(action) }
    }
}
