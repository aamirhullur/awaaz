import Synchronization

/// The ordered record of what the fakes saw, shared between them.
final class ActionLog: Sendable {
    private let entries = Mutex<[PasteAction]>([])

    var actions: [PasteAction] {
        entries.withLock { $0 }
    }

    func record(_ action: PasteAction) {
        entries.withLock { $0.append(action) }
    }
}
