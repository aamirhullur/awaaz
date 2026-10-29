import AwaazStore
import Foundation

/// What "did not land" means for a stored take: its text never went into a field, so the Takes
/// page marks it and offers Paste again.
///
/// The rule reads only the record: a take did not land when it has no paste receipt and its
/// final text has something in it. A receipt is written only when the Cmd+V was posted into
/// an editable, non-secure field, so its absence covers every take that ended on the clipboard
/// (no field was focused, or the paste failed), in a password field (refused), or held in
/// Awaaz Dev's lab with pasting off; the store does not keep which of these it was. Cancelled
/// takes and takes in which nothing was heard never reach the store, so they cannot be
/// misses; a blank final text is excluded anyway, as there is nothing to paste. Raw and
/// rewrite takes count like any other: they paste the same way. Paste again writes a receipt,
/// so a take it lands stops being a miss. `TakeStore.stats` counts misses by the same rule.
enum MissedTake {
    /// Whether `record` did not land.
    static func didNotLand(_ record: TakeRecord) -> Bool {
        TakeStats.didNotLand(finalText: record.finalText, hasReceipt: record.receipt != nil)
    }

    /// How many of `rows` did not land and started on the same day as `day`, in `calendar`.
    static func count(
        in rows: [HistoryRow], on day: Date, calendar: Calendar = .current
    ) -> Int {
        rows.count { $0.didNotLand && calendar.isDate($0.startedAt, inSameDayAs: day) }
    }
}
