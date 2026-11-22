// ADR 0005 D106
struct FieldWindow: Sendable, Equatable {
    enum Change: Sendable, Equatable {
        case unchanged
        case shifted(by: Int)
        // ADR 0005 D107
        case edit(locations: ClosedRange<Int>, removed: Int, inserted: Int)
        // ADR 0005 D108
        case unresolved
    }

    var start: Int
    var units: [UInt16]
    // ADR 0005 D109
    var fieldCount: Int

    var end: Int {
        start + units.count
    }

    // ADR 0005 D110
    func span(forCount count: Int) -> Range<Int> {
        let delta = count - fieldCount
        let lower = max(0, min(start, start + delta))
        let upper = min(count, max(end, end + delta))
        return lower..<max(lower, upper)
    }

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
            // ADR 0005 D111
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
