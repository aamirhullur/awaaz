// ADR 0005 D159
struct WatchedRegion: Sendable, Equatable {
    enum Effect: Sendable, Equatable {
        case outside(shift: Int)
        case inside
        case straddles
        // ADR 0005 D160
        case replacedWhole
    }

    // ADR 0005 D161
    private(set) var range: Range<Int>
    private(set) var isEdited = false
    // ADR 0005 D162
    private(set) var isOpenAtStart = false
    // ADR 0005 D163
    private(set) var isOpenAtEnd = false

    init(range: Range<Int>) {
        self.range = range
    }

    // ADR 0005 D164
    mutating func apply(_ edit: FieldEdit, own: Bool = false) -> Effect {
        let start = range.lowerBound
        let end = range.upperBound
        if edit.removed == 0 {
            if own { close() }
            return insert(edit, start: start, end: end)
        }
        if !isEdited, !range.isEmpty, edit.location == start, edit.end == end {
            return .replacedWhole
        }
        if edit.end <= start {
            range = (start + edit.delta)..<(end + edit.delta)
            close()
            return .outside(shift: edit.delta)
        }
        if edit.location >= end {
            close()
            return .outside(shift: 0)
        }
        guard edit.location >= start, edit.end <= end else { return .straddles }
        range = start..<(end + edit.delta)
        isEdited = true
        isOpenAtStart = edit.location == start && edit.inserted == 0
        isOpenAtEnd = edit.end == end
        return .inside
    }

    private mutating func insert(_ edit: FieldEdit, start: Int, end: Int) -> Effect {
        let atStart = edit.location == start
        let atEnd = edit.location == end
        if (atEnd && isOpenAtEnd) || (atStart && isOpenAtStart) {
            range = start..<(end + edit.inserted)
            isEdited = true
            isOpenAtEnd = atEnd
            isOpenAtStart = false
            return .inside
        }
        if edit.location <= start {
            range = (start + edit.inserted)..<(end + edit.inserted)
            close()
            return .outside(shift: edit.inserted)
        }
        if edit.location >= end {
            close()
            return .outside(shift: 0)
        }
        range = start..<(end + edit.inserted)
        isEdited = true
        close()
        return .inside
    }

    private mutating func close() {
        isOpenAtStart = false
        isOpenAtEnd = false
    }
}
