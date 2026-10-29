/// The last-known text around the watched region: a span of the field, in UTF-16 units, and the
/// field's length when it was read. Comparing it with a fresh read of the same place tells what one
/// edit did without reading the whole field.
struct FieldWindow: Sendable, Equatable {
    /// What changed between the window and a fresh read.
    enum Change: Sendable, Equatable {
        /// Nothing inside the window changed.
        case unchanged
        /// An edit before the window moved it by `shift` units.
        case shifted(by: Int)
        /// One edit inside the window, at a location anywhere in `locations` (repeated letters
        /// make that ambiguous) removing and inserting the given numbers of units.
        case edit(locations: ClosedRange<Int>, removed: Int, inserted: Int)
        /// More than one edit, or one too large to place: the region is lost.
        case unresolved
    }

    /// Where the window starts in the field.
    var start: Int
    /// The window's text.
    var units: [UInt16]
    /// The field's length in UTF-16 units when the window was read.
    var fieldCount: Int

    /// Where the window ends in the field.
    var end: Int {
        start + units.count
    }

    /// The span to read after the field's length became `count`: wide enough to find the
    /// window whether an edit moved it, left it, or changed it.
    func span(forCount count: Int) -> Range<Int> {
        let delta = count - fieldCount
        let lower = max(0, min(start, start + delta))
        let upper = min(count, max(end, end + delta))
        return lower..<max(lower, upper)
    }

    /// What one edit did, given the field's new length and a fresh read of
    /// `span(forCount: count)` starting at `spanStart`.
    func change(toCount count: Int, read: [UInt16], at spanStart: Int) -> Change {
        func slice(_ lower: Int, _ upper: Int) -> ArraySlice<UInt16>? {
            guard lower >= spanStart, upper <= spanStart + read.count, lower <= upper else {
                return nil
            }
            return read[(lower - spanStart)..<(upper - spanStart)]
        }
        let delta = count - fieldCount
        let inPlace = slice(start, end).map { $0.elementsEqual(units) } ?? false
        if delta == 0 {
            if inPlace { return .unchanged }
        } else {
            // A window that reaches the field's end or start has nothing beyond it there: an
            // edit that seems to be past that edge is at it, and goes through the diff below.
            let after = inPlace && end < fieldCount
            let moved = slice(start + delta, end + delta).map { $0.elementsEqual(units) } ?? false
            let before = moved && start > 0
            switch (after, before) {
            case (true, false): return .unchanged
            case (false, true): return .shifted(by: delta)
            case (true, true): return .unresolved
            case (false, false): break
            }
        }
        guard let now = slice(start, end + delta) else { return .unresolved }
        let new = Array(now)
        let limit = min(units.count, new.count)
        let prefix = Self.commonPrefix(units, new, limit: limit)
        let suffix = Self.commonSuffix(units, new, limit: limit - prefix)
        let removed = units.count - prefix - suffix
        let inserted = new.count - prefix - suffix
        let suffixFirst = Self.commonSuffix(units, new, limit: limit)
        let prefixAfter = Self.commonPrefix(units, new, limit: limit - suffixFirst)
        let earliest =
            prefixAfter + suffixFirst == prefix + suffix ? start + prefixAfter : start + prefix
        return .edit(
            locations: earliest...(start + prefix), removed: removed, inserted: inserted)
    }

    private static func commonPrefix(_ a: [UInt16], _ b: [UInt16], limit: Int) -> Int {
        var count = 0
        while count < limit, a[count] == b[count] {
            count += 1
        }
        return count
    }

    private static func commonSuffix(_ a: [UInt16], _ b: [UInt16], limit: Int) -> Int {
        var count = 0
        while count < limit, a[a.count - 1 - count] == b[b.count - 1 - count] {
            count += 1
        }
        return count
    }
}
