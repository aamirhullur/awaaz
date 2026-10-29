/// Where the pasted text sits in its field, followed through edits: an edit before it shifts it,
/// one inside it counts, one straddling an edge loses it. Typing right against an edge is outside
/// unless a deletion inside reached that edge first, as when the last word is deleted and typed
/// again.
struct WatchedRegion: Sendable, Equatable {
    /// What one edit did to the region.
    enum Effect: Sendable, Equatable {
        /// The edit was outside; the region moved by `shift` units.
        case outside(shift: Int)
        /// The edit was inside and the region now holds it.
        case inside
        /// The edit crossed an edge, so the region's text is no longer known.
        case straddles
        /// The unedited region was replaced or removed in one edit, as the target app's own Undo
        /// does to a paste.
        case replacedWhole
    }

    /// The region's UTF-16 range in the field.
    private(set) var range: Range<Int>
    /// Whether any edit landed inside.
    private(set) var isEdited = false
    /// Whether a deletion inside reached the start, so typing there next is inside.
    private(set) var isOpenAtStart = false
    /// Whether a deletion inside reached the end, or typing continued there after one.
    private(set) var isOpenAtEnd = false

    init(range: Range<Int>) {
        self.range = range
    }

    /// Follows one edit. With `own`, the edit is Awaaz's: text it inserts right against an edge
    /// is the next take's paste beside the region, never part of it, even where the person's
    /// typing there would be.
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
