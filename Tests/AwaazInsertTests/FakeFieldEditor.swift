import ApplicationServices
import AwaazTestSupport
import Foundation
import Synchronization

@testable import AwaazInsert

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
        var asks = 0
        var mainThreadAsks = 0
        var swiftPoolAsks = 0
        var ownAsksOffMain = 0
        var reads = 0
        var afterRead: (count: Int, change: @Sendable (inout State) -> Void)?
        var onSelect: (@Sendable (inout State) -> Void)?
        var replacedIn: [FieldElement?] = []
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

    var asks: Int { state.withLock { $0.asks } }

    var mainThreadAsks: Int { state.withLock { $0.mainThreadAsks } }

    // ADR 0012 D65
    var swiftPoolAsks: Int { state.withLock { $0.swiftPoolAsks } }

    var ownAsksOffMain: Int { state.withLock { $0.ownAsksOffMain } }

    var replacedIn: [FieldElement?] { state.withLock { $0.replacedIn } }

    private func noteAsk(of element: FieldElement?) {
        let onMain = pthread_main_np() != 0
        let onPool = onSwiftPool
        var pid: pid_t = 0
        let isOwn =
            element.map { AXUIElementGetPid($0.element, &pid) == .success } == true
            && pid == getpid()
        state.withLock { state in
            state.asks += 1
            if onMain { state.mainThreadAsks += 1 }
            if onPool { state.swiftPoolAsks += 1 }
            if isOwn, !onMain { state.ownAsksOffMain += 1 }
        }
    }

    private var focused: FieldElement? {
        state.withLock { $0.field?.element }
    }

    func frontmostBundleID() -> String? {
        state.withLock { $0.bundleID }
    }

    func focusedField() -> EditableField? {
        noteAsk(of: focused)
        return state.withLock { state in
            let read = state.field.map {
                var field = $0
                field.selection = state.selection
                return field
            }
            state.reads += 1
            if let after = state.afterRead, after.count == state.reads {
                after.change(&state)
            }
            return read
        }
    }

    func select(_ range: Range<Int>, in field: FieldElement) -> Bool {
        noteAsk(of: field)
        guard state.withLock({ $0.selects }) else { return false }
        log.record(.select(range))
        state.withLock { state in
            state.onSelect?(&state)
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

    func selections(of field: FieldElement) -> AsyncStream<Range<Int>?> {
        noteAsk(of: field)
        let (selections, changed) = AsyncStream<Range<Int>?>.makeStream(
            bufferingPolicy: .bufferingNewest(1))
        state.withLock { state in
            state.watching = changed
            changed.yield(state.selection)
        }
        return selections
    }

    func replaceSelection(with text: String, in field: FieldElement) -> Bool {
        noteAsk(of: field)
        guard state.withLock({ $0.replaces }) else { return false }
        log.record(.replaceSelection(text))
        state.withLock { $0.replacedIn.append(field) }
        return true
    }
}
