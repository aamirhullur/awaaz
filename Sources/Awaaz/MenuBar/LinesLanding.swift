import SwiftUI

// ADR 0011 D384
nonisolated struct LinesLanding: Equatable {
    enum Kind: Equatable {
        case catchUp
        case jump

        var seconds: TimeInterval {
            switch self {
            case .catchUp: Brand.Meeting.rowSeconds
            case .jump: Brand.Meeting.jumpSeconds
            }
        }
    }

    struct Flight: Equatable {
        var target: CGFloat
        var at: CGFloat
        let start: TimeInterval
        let ends: TimeInterval
        var last: TimeInterval
    }

    var reduceMotion = false
    private var isArmed = false
    private var isTouched = false
    private var flight: Flight?
    private var bottom: CGFloat?

    var isFlying: Bool { flight != nil }

    mutating func follow(_ on: Bool, bottom: CGFloat?) {
        if on, !isArmed {
            self.bottom = bottom
        }
        isArmed = on
        if !on {
            flight = nil
        }
    }

    mutating func hold() {
        flight = nil
    }

    mutating func touch(_ touching: Bool) {
        isTouched = touching
        if touching {
            flight = nil
        }
    }

    mutating func land(_ kind: Kind, at offset: CGFloat, bottom: CGFloat, now: TimeInterval) {
        isArmed = true
        self.bottom = bottom
        if kind == .jump {
            isTouched = false
        }
        guard !isTouched else { return }
        go(kind, at: offset, to: bottom, now: now)
    }

    mutating func resized(at offset: CGFloat, bottom new: CGFloat, now: TimeInterval) {
        let old = bottom ?? new
        bottom = new
        guard isArmed else { return }
        if var flight {
            guard abs(offset - flight.at) < 1 || offset >= new - 1 else {
                follow(false, bottom: new)
                return
            }
            flight.at = offset
            flight.target = new
            self.flight = flight
            return
        }
        guard offset >= min(old, new) - 1 else {
            isArmed = false
            return
        }
        guard !isTouched else { return }
        go(.catchUp, at: offset, to: new, now: now)
    }

    mutating func hurry() {
        guard var flight else { return }
        flight = Flight(
            target: flight.target, at: flight.at, start: flight.start, ends: flight.start,
            last: flight.last)
        self.flight = flight
    }

    mutating func frame(at offset: CGFloat, now: TimeInterval) -> CGFloat? {
        guard var flight else { return nil }
        if abs(offset - flight.at) >= 1 {
            guard let bottom, offset >= bottom - 1 else {
                follow(false, bottom: offset)
                return nil
            }
            flight.at = offset
        }
        guard now < flight.ends else {
            self.flight = nil
            return flight.target
        }
        let span = flight.ends - flight.start
        let before = Brand.Meeting.settleCurve.value(at: (flight.last - flight.start) / span)
        let after = Brand.Meeting.settleCurve.value(at: (now - flight.start) / span)
        guard before < 1 else {
            self.flight = nil
            return flight.target
        }
        let share = CGFloat((after - before) / (1 - before))
        flight.at += (flight.target - flight.at) * max(0, share)
        flight.last = max(flight.last, now)
        self.flight = flight
        return flight.at
    }

    private mutating func go(
        _ kind: Kind, at offset: CGFloat, to target: CGFloat, now: TimeInterval
    ) {
        if var flight {
            flight.target = target
            self.flight = flight
            return
        }
        guard abs(target - offset) >= 0.5 else { return }
        let seconds = reduceMotion ? 0 : kind.seconds
        flight = Flight(target: target, at: offset, start: now, ends: now + seconds, last: now)
    }
}
