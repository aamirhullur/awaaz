// ADR 0005 D69
struct FieldEdit: Sendable, Equatable {
    var location: Int
    var removed: Int
    var inserted: Int

    var delta: Int {
        inserted - removed
    }

    var end: Int {
        location + removed
    }
}
