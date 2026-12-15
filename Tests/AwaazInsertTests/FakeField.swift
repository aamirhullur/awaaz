import AwaazCore
import Darwin
import Foundation
import Synchronization

@testable import AwaazInsert

// ADR 0013 D199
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
        var writeAfterCount: (range: Range<Int>, text: String)?

        mutating func replace(_ range: Range<Int>, with text: String) {
            let inserted = Array(text.utf16)
            units.replaceSubrange(range, with: inserted)
            caret = range.lowerBound + inserted.count
        }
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

    func replace(_ range: Range<Int>, with text: String) {
        state.withLock { $0.replace(range, with: text) }
    }

    // ADR 0013 D441
    func replaceAfterNextCount(_ range: Range<Int>, with text: String) {
        state.withLock { $0.writeAfterCount = (range, text) }
    }

    func insert(_ text: String, at offset: Int) {
        replace(offset..<offset, with: text)
    }

    func delete(_ range: Range<Int>) {
        replace(range, with: "")
    }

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
        self.state.withLock { state in
            state.countReads += 1
            if let write = state.writeAfterCount {
                state.writeAfterCount = nil
                state.replace(write.range, with: write.text)
            }
        }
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

// ADR 0005 D168
final class FakeInputClock: InputClock, Sendable {
    private struct State {
        var now: Double
        var lastClick = -Double.infinity
    }

    let keys = PersonKeys()
    private let state: Mutex<State>

    init(now: Double = 1000) {
        state = Mutex(State(now: now))
    }

    var now: Double {
        state.withLock { $0.now }
    }

    func advance(by seconds: Double) {
        state.withLock { $0.now += seconds }
    }

    func press() {
        keys.keyDown(userData: 0, at: now)
    }

    func click() {
        let now = now
        state.withLock { $0.lastClick = now }
    }

    func lastInput() -> Double {
        max(keys.lastDown, state.withLock { $0.lastClick })
    }

    func keyDownCount() -> UInt32 {
        keys.downs
    }

    func watchKeys(_ watched: Bool) {
        keys.watch(watched)
    }
}
