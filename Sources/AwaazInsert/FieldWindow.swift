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
        func holds(from lower: Int, to upper: Int) -> Bool {
            slice(lower, upper)?.elementsEqual(units) ?? false
        }
        let delta = count - fieldCount
        let inPlace = holds(from: start, to: end)
        if delta == 0, inPlace { return .unchanged }
        if delta != 0 {
            // ADR 0005 D111
            let isBefore = start > 0 && holds(from: start + delta, to: end + delta)
            switch (inPlace && end < fieldCount, isBefore) {
            case (true, false): return .unchanged
            case (false, true): return .shifted(by: delta)
            case (true, true): return .unresolved
            case (false, false): break
            }
        }
        guard let new = slice(start, end + delta) else { return .unresolved }
        let shortest = min(units.count, new.count)
        let prefix = Self.common(units, new, limit: shortest)
        let suffix = Self.common(units.reversed(), new.reversed(), limit: shortest - prefix)
        let same = prefix + suffix
        let fullSuffix = Self.common(units.reversed(), new.reversed(), limit: shortest)
        let leastPrefix = Self.common(units, new, limit: shortest - fullSuffix)
        let earliest = leastPrefix + fullSuffix == same ? leastPrefix : prefix
        return .edit(
            locations: (start + earliest)...(start + prefix), removed: units.count - same,
            inserted: new.count - same)
    }

    private static func common(
        _ a: some Sequence<UInt16>, _ b: some Sequence<UInt16>, limit: Int
    ) -> Int {
        zip(a, b).prefix(limit).prefix { $0 == $1 }.count
    }
}
