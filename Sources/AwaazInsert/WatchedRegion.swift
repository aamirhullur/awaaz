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
        let isInsertion = edit.removed == 0
        if isInsertion, own { close() }
        if !isInsertion, !isEdited, !range.isEmpty, edit.location == start, edit.end == end {
            return .replacedWhole
        }
        let continuesEdge =
            isInsertion
            && ((edit.location == end && isOpenAtEnd)
                || (edit.location == start && isOpenAtStart))
        if !continuesEdge {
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
        }
        range = start..<(end + edit.delta)
        isEdited = true
        isOpenAtStart = edit.location == start && edit.inserted == 0
        isOpenAtEnd = edit.end == end
        return .inside
    }

    private mutating func close() {
        isOpenAtStart = false
        isOpenAtEnd = false
    }
}
