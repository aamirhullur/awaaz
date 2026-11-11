import AwaazInsert
import Synchronization

/// A pasteboard in memory that logs every read and write.
final class FakePasteboard: PasteboardWriting, Sendable {
    private struct State {
        var contents: PasteboardContents
        var changeCount: Int
        var rejectsWrites = false
        var rejectsNextWrite = false
    }

    private let state: Mutex<State>
    private let log: ActionLog

    init(contents: PasteboardContents, changeCount: Int, log: ActionLog) {
        state = Mutex(State(contents: contents, changeCount: changeCount))
        self.log = log
    }

    var changeCount: Int {
        state.withLock { $0.changeCount }
    }

    var current: PasteboardContents {
        state.withLock { $0.contents }
    }

    func contents() -> PasteboardContents {
        log.record(.snapshot)
        return state.withLock { $0.contents }
    }

    func write(_ contents: PasteboardContents) throws -> Int {
        try state.withLock { state in
            guard !state.rejectsWrites else {
                throw PasteFailure.pasteboardRejected(itemCount: contents.items.count)
            }
            if state.rejectsNextWrite {
                state.rejectsNextWrite = false
                state.contents = PasteboardContents(items: [])
                state.changeCount += 1
                throw PasteFailure.pasteboardRejected(itemCount: contents.items.count)
            }
            state.contents = contents
            state.changeCount += 1
            log.record(.write(contents))
            return state.changeCount
        }
    }

    /// Pretends another app wrote to the pasteboard.
    func writeFromElsewhere(_ contents: PasteboardContents) {
        state.withLock { state in
            state.contents = contents
            state.changeCount += 1
        }
    }

    func rejectWrites() {
        state.withLock { $0.rejectsWrites = true }
    }

    /// Rejects one write the way the general pasteboard does: cleared first, then refused.
    func rejectNextWrite() {
        state.withLock { $0.rejectsNextWrite = true }
    }
}
