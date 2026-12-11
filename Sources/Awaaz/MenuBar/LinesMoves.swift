// ADR 0011 D384
nonisolated struct LinesMoves: Equatable {
    private var isOpen = false
    private var moved = false
    private var resized = false
    private var outside = false

    mutating func open() {
        isOpen = true
    }

    mutating func move() {
        if isOpen {
            moved = true
        }
    }

    mutating func resize() {
        if isOpen {
            resized = true
        }
    }

    mutating func frame() {
        if moved, !resized {
            outside = true
        }
        moved = false
        resized = false
    }

    mutating func report(flying: Bool) -> LinesFollow.Mover? {
        guard isOpen else { return nil }
        let mover: LinesFollow.Mover = outside || (moved && !resized) ? .nobody : .list
        outside = false
        moved = false
        if !flying {
            self = LinesMoves()
        }
        return mover
    }
}
