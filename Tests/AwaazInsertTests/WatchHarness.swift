import AwaazCore
import Foundation

@testable import AwaazInsert

/// A field watch engine over a fake field, a fake system and a fake clock, with the person's and
/// other software's edits as steps.
final class WatchHarness {
    let field: FakeField
    let system: FakeWatchSystem
    let clock = FakeInputClock()
    let engine: FieldWatchEngine
    let take = UUID()
    private let collected = Collected()

    private final class Collected {
        var results: [FieldWatchResult] = []
    }

    var results: [FieldWatchResult] {
        collected.results
    }

    init(text: String = "", notifies: Bool = true) {
        field = FakeField(text: text)
        system = FakeWatchSystem(focused: field)
        system.notifies = notifies
        let collected = collected
        engine = FieldWatchEngine(system: system, clock: clock) { collected.results.append($0) }
    }

    /// A receipt for `text` pasted at `offset`, as the paster writes it.
    func receipt(
        _ text: String, at offset: Int, bundleID: String? = "com.tinyspeck.slackmacgap"
    ) -> Receipt {
        Receipt(
            appName: "Slack", bundleID: bundleID, text: text,
            insertedAt: Date(timeIntervalSince1970: 100),
            anchorCaret: offset + text.utf16.count, pid: field.pid)
    }

    /// Pastes as Awaaz does: the own write is announced, Cmd+V lands, the watch begins and the
    /// field reports the change.
    @discardableResult
    func paste(
        _ text: String, at offset: Int? = nil, take: UUID? = nil,
        bundleID: String? = "com.tinyspeck.slackmacgap"
    ) -> Receipt {
        let offset = offset ?? field.text.utf16.count
        let receipt = receipt(text, at: offset, bundleID: bundleID)
        engine.ownWrite(pid: field.pid, at: clock.now)
        field.insert(text, at: offset)
        engine.begin(receipt, take: take ?? self.take, at: clock.now)
        notify()
        return receipt
    }

    /// The next take's hotkey goes down with another element focused, which ends every watch in
    /// this field.
    func takeStartsElsewhere() {
        system.focused = FakeField()
        engine.takeWillStart()
    }

    /// Enter sends the message: a key down, and the field empties.
    func send() {
        clock.press()
        field.delete(0..<field.text.utf16.count)
        notify()
    }

    /// The field reports a value change, if it reports anything.
    func notify() {
        if system.notifies {
            engine.handle(.valueChanged(field))
        }
    }

    /// The person presses a key that replaces `range` with `text`.
    func userReplaces(_ range: Range<Int>, with text: String) {
        clock.advance(by: 0.1)
        clock.press()
        field.replace(range, with: text)
        notify()
    }

    /// The person types `text` one key at a time from `offset`.
    func userTypes(_ text: String, at offset: Int) {
        var offset = offset
        for character in text {
            userReplaces(offset..<offset, with: String(character))
            offset += character.utf16.count
        }
    }

    /// The person deletes `range` with one key.
    func userDeletes(_ range: Range<Int>) {
        userReplaces(range, with: "")
    }

    /// Other software replaces `range` with `text`, with no key or mouse down.
    func appReplaces(_ range: Range<Int>, with text: String) {
        field.replace(range, with: text)
        notify()
    }

    /// Lets `seconds` pass in 250 ms polls.
    func wait(_ seconds: Double) {
        var left = seconds
        while left > 0.0001 {
            let step = min(0.25, left)
            clock.advance(by: step)
            engine.tick()
            left -= step
        }
    }

    /// The range of `text` in the field now.
    func range(of text: String) -> Range<Int> {
        field.range(of: text) ?? 0..<0
    }
}
