import AwaazCore
import Foundation

@testable import AwaazInsert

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

    func receipt(
        _ text: String, at offset: Int, bundleID: String? = "com.tinyspeck.slackmacgap"
    ) -> Receipt {
        Receipt(
            appName: "Slack", bundleID: bundleID, text: text,
            insertedAt: Date(timeIntervalSince1970: 100),
            anchorCaret: offset + text.utf16.count, pid: field.pid)
    }

    // ADR 0013 D203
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

    // ADR 0005 D183
    func takeStartsElsewhere() {
        system.focused = FakeField()
        engine.takeWillStart()
    }

    // ADR 0013 D204
    func send() {
        clock.press()
        field.delete(0..<field.text.utf16.count)
        notify()
    }

    func notify() {
        if system.notifies {
            engine.handle(.valueChanged(field))
        }
    }

    func userReplaces(_ range: Range<Int>, with text: String) {
        clock.advance(by: 0.1)
        clock.press()
        field.replace(range, with: text)
        notify()
    }

    func userTypes(_ text: String, at offset: Int) {
        var offset = offset
        for character in text {
            userReplaces(offset..<offset, with: String(character))
            offset += character.utf16.count
        }
    }

    func userDeletes(_ range: Range<Int>) {
        userReplaces(range, with: "")
    }

    // ADR 0013 D205
    func appReplaces(_ range: Range<Int>, with text: String) {
        field.replace(range, with: text)
        notify()
    }

    func wait(_ seconds: Double) {
        var left = seconds
        while left > 0.0001 {
            let step = min(0.25, left)
            clock.advance(by: step)
            engine.tick()
            left -= step
        }
    }

    func range(of text: String) -> Range<Int> {
        field.range(of: text) ?? 0..<0
    }
}
