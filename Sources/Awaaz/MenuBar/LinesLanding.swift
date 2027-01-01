import SwiftUI

// ADR 0011 D384
nonisolated struct LinesLanding: Equatable {
    struct Flight: Equatable {
        var target: CGFloat
        let start: TimeInterval
        var ends: TimeInterval
        var last: TimeInterval

        func progress(at now: TimeInterval) -> Double {
            Brand.Meeting.settleCurve.value(at: (now - start) / (ends - start))
        }
    }

    var reduceMotion = false {
        didSet {
            if reduceMotion { flight?.ends = -.infinity }
        }
    }
    private var isArmed = false
    private var flight: Flight?
    private var bottom: CGFloat?

    var isFlying: Bool { flight != nil }

    mutating func follow(_ on: Bool, bottom: CGFloat?) {
        if !on {
            flight = nil
        } else if !isArmed {
            self.bottom = bottom
        }
        isArmed = on
    }

    mutating func hold() {
        flight = nil
    }

    mutating func land(
        over seconds: TimeInterval, at offset: CGFloat, bottom: CGFloat, now: TimeInterval
    ) {
        isArmed = true
        self.bottom = bottom
        guard flight == nil else {
            flight?.target = bottom
            return
        }
        guard abs(bottom - offset) >= 0.5 else { return }
        flight = Flight(
            target: bottom, start: now, ends: now + (reduceMotion ? 0 : seconds), last: now)
    }

    mutating func resized(at offset: CGFloat, bottom new: CGFloat, now: TimeInterval) {
        let old = bottom ?? new
        bottom = new
        guard isArmed, isFlying || offset >= min(old, new) - 1 else { return }
        land(over: Brand.Meeting.rowSeconds, at: offset, bottom: new, now: now)
    }

    mutating func frame(at offset: CGFloat, now: TimeInterval) -> CGFloat? {
        guard let flight else { return nil }
        guard now < flight.ends, flight.progress(at: flight.last) < 1 else {
            self.flight = nil
            return flight.target
        }
        let before = flight.progress(at: flight.last)
        let share = CGFloat((flight.progress(at: now) - before) / (1 - before))
        self.flight?.last = max(flight.last, now)
        return offset + (flight.target - offset) * max(0, share)
    }
}
