// ADR 0011 D384
nonisolated struct LinesMoves {
    var moved = false
    var resized = false
    private var outside = false

    mutating func frame() {
        outside = outside || (moved && !resized)
        moved = false
        resized = false
    }

    mutating func report() -> LinesFollow.Mover {
        let mover: LinesFollow.Mover = outside || (moved && !resized) ? .nobody : .list
        outside = false
        moved = false
        return mover
    }
}
