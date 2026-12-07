import Foundation

// ADR 0011 D385
nonisolated struct WindowMotion: Equatable {
    enum Phase: Equatable {
        case still
        case dropping(ends: TimeInterval)
        case lifting
    }

    struct Move: Equatable {
        let id: Int
        let seconds: TimeInterval
        var turns = false
    }

    private(set) var phase = Phase.still
    private var moves = 0

    mutating func drop(at now: TimeInterval, for seconds: TimeInterval) -> Move {
        phase = .dropping(ends: now + seconds)
        return next(seconds)
    }

    mutating func turn(at now: TimeInterval) -> Move? {
        guard case .dropping(let ends) = phase else { return nil }
        return next(max(ends - now, 0), turns: true)
    }

    mutating func stand() {
        phase = .still
        moves += 1
    }

    mutating func lift() {
        phase = .lifting
        moves += 1
    }

    mutating func lands(_ move: Move) -> Bool {
        guard move.id == moves, case .dropping = phase else { return false }
        phase = .still
        return true
    }

    private mutating func next(_ seconds: TimeInterval, turns: Bool = false) -> Move {
        moves += 1
        return Move(id: moves, seconds: seconds, turns: turns)
    }
}
