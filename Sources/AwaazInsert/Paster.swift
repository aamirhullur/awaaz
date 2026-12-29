import AwaazCore
import Foundation
import os

// ADR 0005 D247
/// Inserts text at the caret by pasting.
public struct Paster: Sendable {
    private let events: any KeyEventPosting
    private let pasteboard: any PasteboardWriting
    private let copyPasteboard: any PasteboardWriting
    private let restoreDelay: Duration
    private let clock: any Clock<Duration>
    private let writes: (any OwnWriteObserving)?
    private let owed = Owed()

    // ADR 0005 D247
    @MainActor private final class Owed {
        var restore: (contents: PasteboardContents, written: Int)?

        nonisolated init() {}
    }

    /// The production paster: CGEvent key strokes and the general pasteboard; writes hears of each paste before its Cmd+V.
    public init(writes: (any OwnWriteObserving)? = nil) {
        self.init(
            events: SystemKeyEvents(), pasteboard: GeneralPasteboardWriter(), writes: writes)
    }

    /// A paster over the given seams; tests pass fakes, a short restore delay or a test clock.
    public init(
        events: some KeyEventPosting, pasteboard: some PasteboardWriting,
        restoreDelay: Duration = .milliseconds(250), clock: any Clock<Duration> = ContinuousClock(),
        writes: (any OwnWriteObserving)? = nil, copyPasteboard: (any PasteboardWriting)? = nil
    ) {
        self.events = events
        self.pasteboard = pasteboard
        self.copyPasteboard = copyPasteboard ?? pasteboard
        self.restoreDelay = restoreDelay
        self.clock = clock
        self.writes = writes
    }

    // ADR 0005 D246
    /// Pastes the text into the focused field and returns the receipt.
    @MainActor public func paste(_ text: String, context: TakeContext) throws -> Receipt {
        let interval = Log.takes.beginInterval("insert")
        defer { Log.takes.endInterval("insert", interval) }
        let previous = contentsToRestore()
        let written = try write(.text(text), to: pasteboard, restoringOnFailure: previous)
        writes?.awaazWillWrite(pid: context.focus?.pid)
        try events.post(.commandV)
        let insertedAt = Date.now
        scheduleRestore(of: previous, unlessMovedFrom: written)
        Log.insert.info("pasted \(text.count) characters into \(context.appName ?? "unknown app")")
        return Receipt(
            appName: context.appName,
            bundleID: context.appBundleID,
            text: text,
            insertedAt: insertedAt,
            anchorCaret: context.focus?.caret.map { $0 + text.utf16.count },
            pid: context.focus?.pid)
    }

    // ADR 0005 D245
    /// Leaves the text on the pasteboard for the person to paste themselves.
    public func copy(_ text: String) throws {
        let previous = copyPasteboard.contents().restorable
        try write(.copiedTake(text), to: copyPasteboard, restoringOnFailure: previous)
        Log.insert.info("copied \(text.count) characters to the pasteboard")
    }

    // ADR 0005 D244
    /// Puts the text on the pasteboard as an ordinary copy, which clipboard managers keep.
    public func copyAsText(_ text: String) throws {
        let previous = copyPasteboard.contents().restorable
        try write(
            PasteboardContents(items: [[PasteboardContents.stringType: Data(text.utf8)]]),
            to: copyPasteboard, restoringOnFailure: previous)
        Log.insert.info("copied \(text.count) characters to the pasteboard as text")
    }

    // ADR 0005 D247
    @MainActor private func contentsToRestore() -> PasteboardContents {
        let found = pasteboard.contents().restorable
        guard let waiting = owed.restore, pasteboard.changeCount == waiting.written else {
            return found
        }
        return waiting.contents
    }

    // ADR 0005 D143
    @discardableResult
    private func write(
        _ contents: PasteboardContents, to pasteboard: any PasteboardWriting,
        restoringOnFailure previous: PasteboardContents
    ) throws -> Int {
        do {
            return try pasteboard.write(contents)
        } catch {
            do {
                try pasteboard.write(previous)
            } catch {
                Log.insert.error("pasteboard not put back after a refused write: \(error)")
            }
            throw error
        }
    }

    @MainActor private func scheduleRestore(
        of previous: PasteboardContents, unlessMovedFrom written: Int
    ) {
        owed.restore = (previous, written)
        let owed = owed
        let pasteboard = self.pasteboard
        let delay = restoreDelay
        let clock = clock
        Task { @MainActor in
            try? await clock.sleep(for: delay)
            if owed.restore?.written == written { owed.restore = nil }
            guard pasteboard.changeCount == written else {
                Log.insert.notice("pasteboard changed during the paste, leaving it alone")
                return
            }
            do {
                try pasteboard.write(previous)
            } catch {
                Log.insert.error("restoring the pasteboard failed: \(error)")
            }
        }
    }
}
