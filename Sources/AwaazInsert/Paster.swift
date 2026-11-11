import AwaazCore
import Foundation
import os

/// Inserts text at the caret by pasting: the pasteboard holds the text for the duration of a
/// Cmd+V and gets its previous contents back a moment later, or is left cleared when the
/// previous contents were concealed.
public struct Paster: Sendable {
    private let events: any KeyEventPosting
    private let pasteboard: any PasteboardWriting
    private let restoreDelay: Duration
    private let writes: (any OwnWriteObserving)?

    /// The production paster: CGEvent key strokes and the general pasteboard. `writes` hears of
    /// each paste just before its Cmd+V.
    public init(writes: (any OwnWriteObserving)? = nil) {
        self.init(
            events: SystemKeyEvents(), pasteboard: GeneralPasteboardWriter(), writes: writes)
    }

    /// A paster over the given seams; tests pass fakes and a short restore delay.
    public init(
        events: some KeyEventPosting, pasteboard: some PasteboardWriting,
        restoreDelay: Duration = .milliseconds(250), writes: (any OwnWriteObserving)? = nil
    ) {
        self.events = events
        self.pasteboard = pasteboard
        self.restoreDelay = restoreDelay
        self.writes = writes
    }

    /// Pastes the text into the focused field and returns the receipt. The context supplies
    /// the app and the caret the receipt records; pass it with the focus re-read at paste
    /// time. If the key stroke fails the text stays on the pasteboard and the error is thrown.
    /// What comes back afterwards is the previous contents, or nothing if they were concealed.
    public func paste(_ text: String, context: TakeContext) throws -> Receipt {
        let interval = Log.takes.beginInterval("insert")
        defer { Log.takes.endInterval("insert", interval) }
        let previous = pasteboard.contents().restorable
        let written = try write(.text(text), restoringOnFailure: previous)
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

    /// Leaves the text on the pasteboard for the person to paste themselves, marked transient
    /// and concealed so clipboard managers skip it, and as a take so a later paste puts it back.
    /// Nothing is restored afterwards. If the pasteboard refuses the text, the previous contents
    /// go back, or nothing if they were concealed, and the error is thrown.
    public func copy(_ text: String) throws {
        let previous = pasteboard.contents().restorable
        try write(.copiedTake(text), restoringOnFailure: previous)
        Log.insert.info("copied \(text.count) characters to the pasteboard")
    }

    /// Puts the text on the pasteboard as an ordinary copy, which clipboard managers keep. If
    /// the pasteboard refuses it, the previous contents go back, or nothing if they were
    /// concealed, and the error is thrown.
    public func copyAsText(_ text: String) throws {
        let previous = pasteboard.contents().restorable
        try write(
            PasteboardContents(items: [[PasteboardContents.stringType: Data(text.utf8)]]),
            restoringOnFailure: previous)
        Log.insert.info("copied \(text.count) characters to the pasteboard as text")
    }

    /// Writes `contents`; a rejected write has already cleared the pasteboard, so `previous` is
    /// put back before the error is thrown.
    @discardableResult
    private func write(
        _ contents: PasteboardContents, restoringOnFailure previous: PasteboardContents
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

    private func scheduleRestore(of previous: PasteboardContents, unlessMovedFrom written: Int) {
        let pasteboard = self.pasteboard
        let delay = restoreDelay
        Task { @MainActor in
            try? await Task.sleep(for: delay)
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
