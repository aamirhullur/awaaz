import AwaazInsert
import Synchronization

/// A focused field in memory: canned reads, and selections and writes logged, optionally refused.
final class FakeFieldEditor: FieldEditing, Sendable {
    struct State {
        var bundleID: String?
        var field: EditableField?
        var selects = true
        var replaces = true
    }

    private let state: Mutex<State>
    private let log: ActionLog

    init(bundleID: String?, field: EditableField?, log: ActionLog) {
        state = Mutex(State(bundleID: bundleID, field: field))
        self.log = log
    }

    func update(_ change: (inout State) -> Void) {
        state.withLock { change(&$0) }
    }

    func frontmostBundleID() -> String? {
        state.withLock { $0.bundleID }
    }

    func focusedField() -> EditableField? {
        state.withLock { $0.field }
    }

    func select(_ range: Range<Int>) -> Bool {
        guard state.withLock({ $0.selects }) else { return false }
        log.record(.select(range))
        return true
    }

    func replaceSelection(with text: String) -> Bool {
        guard state.withLock({ $0.replaces }) else { return false }
        log.record(.replaceSelection(text))
        return true
    }
}
