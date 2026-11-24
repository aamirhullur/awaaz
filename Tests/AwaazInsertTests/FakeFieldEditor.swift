import AwaazInsert
import Synchronization

final class FakeFieldEditor: FieldEditing, Sendable {
    struct State {
        var bundleID: String?
        var field: EditableField?
        var selects = true
        var replaces = true
        var selectsAtOnce = true
        var selection: Range<Int>?
        var pending: Range<Int>?
        var watching: AsyncStream<Range<Int>?>.Continuation?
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
        state.withLock { state in
            state.field.map {
                var field = $0
                field.selection = state.selection
                return field
            }
        }
    }

    func select(_ range: Range<Int>) -> Bool {
        guard state.withLock({ $0.selects }) else { return false }
        log.record(.select(range))
        state.withLock { state in
            if state.selectsAtOnce {
                state.selection = range
                state.watching?.yield(range)
            } else {
                state.pending = range
            }
        }
        return true
    }

    func land() {
        state.withLock { state in
            state.selection = state.pending
            state.watching?.yield(state.pending)
        }
    }

    func selections() -> AsyncStream<Range<Int>?> {
        let (selections, changed) = AsyncStream<Range<Int>?>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        state.withLock { state in
            state.watching = changed
            changed.yield(state.selection)
        }
        return selections
    }

    func replaceSelection(with text: String) -> Bool {
        guard state.withLock({ $0.replaces }) else { return false }
        log.record(.replaceSelection(text))
        return true
    }
}
