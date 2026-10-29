import Darwin
import Foundation
import Synchronization

@testable import AwaazInsert

/// A text field in memory, edited by UTF-16 offsets the way Accessibility counts them. Every edit
/// leaves the caret after the inserted text, as typing does.
final class FakeField: WatchableField, Sendable {
    struct State {
        var units: [UInt16]
        var caret: Int?
        var isSecure = false
        var isComposing = false
        var isFocused = true
        var isInvalid = false
        var isFailing = false
        var classNames: [String] = []
        var countReads = 0
        var rangedReads = 0
    }

    let pid: pid_t
    private let state: Mutex<State>

    init(pid: pid_t = 42, text: String = "", caret: Int? = nil) {
        self.pid = pid
        state = Mutex(State(units: Array(text.utf16), caret: caret ?? text.utf16.count))
    }

    var text: String {
        state.withLock { String(decoding: $0.units, as: UTF16.self) }
    }

    var countReads: Int {
        state.withLock { $0.countReads }
    }

    var rangedReads: Int {
        state.withLock { $0.rangedReads }
    }

    func update(_ change: (inout State) -> Void) {
        state.withLock { change(&$0) }
    }

    /// Replaces `range` with `text` and leaves the caret after it.
    func replace(_ range: Range<Int>, with text: String) {
        state.withLock { state in
            let inserted = Array(text.utf16)
            state.units.replaceSubrange(range, with: inserted)
            state.caret = range.lowerBound + inserted.count
        }
    }

    func insert(_ text: String, at offset: Int) {
        replace(offset..<offset, with: text)
    }

    func delete(_ range: Range<Int>) {
        replace(range, with: "")
    }

    /// The UTF-16 range of the first `text` in the field.
    func range(of text: String) -> Range<Int>? {
        let wanted = Array(text.utf16)
        let units = state.withLock { $0.units }
        guard wanted.count <= units.count else { return nil }
        for start in 0...(units.count - wanted.count)
        where units[start..<(start + wanted.count)].elementsEqual(wanted) {
            return start..<(start + wanted.count)
        }
        return nil
    }

    func isSame(as other: any WatchableField) -> Bool {
        other === self
    }

    func characterCount() throws(FieldReadError) -> Int {
        let state = try readable()
        self.state.withLock { $0.countReads += 1 }
        return state.units.count
    }

    func string(in range: Range<Int>) throws(FieldReadError) -> String {
        let state = try readable()
        self.state.withLock { $0.rangedReads += 1 }
        guard range.lowerBound >= 0, range.upperBound <= state.units.count else { throw .failed }
        return String(decoding: state.units[range], as: UTF16.self)
    }

    func value() throws(FieldReadError) -> String {
        String(decoding: try readable().units, as: UTF16.self)
    }

    func selection() -> Range<Int>? {
        state.withLock { $0.caret.map { $0..<$0 } }
    }

    func isSecure() -> Bool {
        state.withLock { $0.isSecure }
    }

    func isComposing() -> Bool {
        state.withLock { $0.isComposing }
    }

    func isFocused() -> Bool {
        state.withLock { $0.isFocused }
    }

    func classNames() -> [String] {
        state.withLock { $0.classNames }
    }

    private func readable() throws(FieldReadError) -> State {
        let state = state.withLock { $0 }
        if state.isInvalid { throw .invalid }
        if state.isFailing { throw .failed }
        return state
    }
}

/// The focus and notifications as a test sets them; it never sends a notification by itself.
final class FakeWatchSystem: FieldWatchSystem {
    var focused: FakeField?
    var frontmost: pid_t? = 42
    var notifies = true
    var handler: ((FieldEvent) -> Void)?
    private(set) var holds = 0

    init(focused: FakeField?) {
        self.focused = focused
    }

    func focusedField() -> (any WatchableField)? {
        focused
    }

    func frontmostPID() -> pid_t? {
        frontmost
    }

    func observe(_ field: any WatchableField) -> Bool {
        holds += 1
        return notifies
    }

    func unobserve(_ field: any WatchableField) {
        holds -= 1
    }
}

/// A clock the test moves, with the time of the last key or mouse down and a key down counter.
/// A live clock reads the uptime clock instead.
final class FakeInputClock: InputClock, Sendable {
    private struct State {
        var now: Double
        var lastInput = -1000.0
        var keyDowns: UInt32 = 0
    }

    private let state: Mutex<State>
    private let live: Bool

    init(now: Double = 1000, live: Bool = false) {
        state = Mutex(State(now: now))
        self.live = live
    }

    var now: Double {
        live ? ProcessInfo.processInfo.systemUptime : state.withLock { $0.now }
    }

    func advance(by seconds: Double) {
        state.withLock { $0.now += seconds }
    }

    /// A key down now.
    func press() {
        let now = now
        state.withLock {
            $0.lastInput = now
            $0.keyDowns &+= 1
        }
    }

    /// A mouse down now.
    func click() {
        let now = now
        state.withLock { $0.lastInput = now }
    }

    func secondsSinceInput() -> Double {
        let now = now
        return state.withLock { now - $0.lastInput }
    }

    func keyDownCount() -> UInt32 {
        state.withLock { $0.keyDowns }
    }
}
