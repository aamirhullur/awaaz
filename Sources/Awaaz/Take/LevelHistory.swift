import Foundation
import SwiftUI

/// The trace's data: the last 40 buckets of this take as point heights, how many buckets the take
/// has produced, and the moments the trace needs to scroll and spring from a clock rather than a
/// timer. After release no more buckets arrive; silence scrolls in at the same pace instead, so
/// the shape drains into the caret.
nonisolated struct LevelHistory: Equatable {
    /// One point: how far left of the slot's right edge it sits, in points (fractional while it
    /// scrolls), and its height as a fraction of the slot.
    struct Point: Equatable {
        let distance: Double
        let height: Double
    }

    /// Point height at silence, as a fraction of the slot.
    static let silence = Double(Brand.Panel.traceMinPointHeight / Brand.Panel.traceHeight)
    /// Seconds one bucket takes to scroll one point.
    static let bucketSeconds = 0.08
    /// Buckets kept and drawn.
    static let capacity = Brand.Panel.traceBuckets

    /// Point heights, oldest first, at most `capacity` long.
    private(set) var buckets: [Double] = []
    /// Buckets this take has produced.
    private(set) var count = 0
    /// When capture stopped, if it has.
    private(set) var releasedAt: Date?
    /// Buckets not yet scrolled in when the last bucket arrived, and when that was.
    private var lag: Double = 0
    private var lagSince = Date.distantPast
    /// The newest point's spring: its start height and velocity, and when it started.
    private var springFrom = silence
    private var springVelocity: Double = 0
    private var springSince = Date.distantPast

    init() {}

    /// A history already holding `heights`, fully scrolled in; for the static preview demos.
    init(settled heights: [Double]) {
        buckets = Array(heights.suffix(Self.capacity))
        count = heights.count
        springFrom = heights.last ?? Self.silence
    }

    /// Adds buckets that just arrived. The scroll picks up from where it is on screen and the
    /// newest point springs from the height it shows now, so bursts never jump.
    mutating func push(_ heights: [Double], at now: Date) {
        guard !heights.isEmpty, releasedAt == nil else { return }
        let shown = newestHeight(at: now, springs: true)
        springVelocity = newestVelocity(at: now)
        springFrom = shown
        springSince = now
        lag = currentLag(at: now) + Double(heights.count)
        lagSince = now
        buckets.append(contentsOf: heights)
        if buckets.count > Self.capacity {
            buckets.removeFirst(buckets.count - Self.capacity)
        }
        count += heights.count
    }

    /// Capture stopped: from now on silence scrolls in.
    mutating func release(at now: Date) {
        guard releasedAt == nil else { return }
        lag = currentLag(at: now)
        lagSince = now
        releasedAt = now
    }

    /// Back to an empty trace for the next take.
    mutating func reset() {
        self = LevelHistory()
    }

    /// The trace at `now`, oldest point first, clipped to `capacity` points; `springs` is false
    /// under reduced motion, where the newest point takes its level at once.
    func points(at now: Date, springs: Bool) -> [Point] {
        let position = scrollPosition(at: now)
        // Live, only produced buckets are drawn; after release silence follows them in.
        let newest = releasedAt == nil ? count - 1 : Int(position.rounded(.up))
        let oldest = max(-1, newest - Self.capacity)
        var points: [Point] = []
        points.reserveCapacity(newest - oldest + 1)
        // Index -1 is the resting point the line starts from, so an empty take is a dot. A point
        // up to one bucket right of the edge is kept so the line reaches the edge as it scrolls.
        for index in oldest...newest {
            let distance = position - Double(index + 1)
            guard distance > -1 else { continue }
            points.append(
                Point(distance: distance, height: height(of: index, at: now, springs: springs)))
        }
        return points
    }

    /// The pill's slot width in points: as wide as the line the take has produced, from the
    /// minimum to the maximum slot.
    var pillSlotWidth: CGFloat {
        min(
            max(CGFloat(count + 1), Brand.Panel.traceSlotMinWidth), Brand.Panel.traceSlotMaxWidth)
    }

    /// A trace height as the byte the store keeps: the fraction of the slot times 255.
    static func storedLevel(_ height: Double) -> UInt8 {
        UInt8((min(max(height, 0), 1) * 255).rounded())
    }

    /// The newest point's height as a percentage, for VoiceOver.
    var levelPercent: Int {
        let newest = buckets.last ?? Self.silence
        return Int(((newest - Self.silence) / (1 - Self.silence) * 100).rounded())
    }

    // MARK: Clock

    /// How many buckets have scrolled in at `now`: behind the arrivals by the lag while live,
    /// then advancing one bucket per 80 ms of silence after release.
    private func scrollPosition(at now: Date) -> Double {
        let arrived = Double(count) - currentLag(at: releasedAt ?? now)
        guard let releasedAt else { return arrived }
        return arrived + max(0, now.timeIntervalSince(releasedAt)) / Self.bucketSeconds
    }

    private func currentLag(at now: Date) -> Double {
        max(0, lag - max(0, now.timeIntervalSince(lagSince)) / Self.bucketSeconds)
    }

    /// The height of absolute bucket `index`: silence before the take and after release, the
    /// spring for the newest bucket, the stored height otherwise.
    private func height(of index: Int, at now: Date, springs: Bool) -> Double {
        guard index >= 0, index < count else { return Self.silence }
        if index == count - 1 {
            return newestHeight(at: now, springs: springs)
        }
        let stored = index - (count - buckets.count)
        return buckets.indices.contains(stored) ? buckets[stored] : Self.silence
    }

    private func newestHeight(at now: Date, springs: Bool) -> Double {
        guard let target = buckets.last else { return Self.silence }
        guard springs else { return target }
        let elapsed = max(0, now.timeIntervalSince(springSince))
        return springFrom
            + Brand.Motion.traceLevel.value(
                target: target - springFrom, initialVelocity: springVelocity, time: elapsed)
    }

    private func newestVelocity(at now: Date) -> Double {
        guard let target = buckets.last else { return 0 }
        let elapsed = max(0, now.timeIntervalSince(springSince))
        return Brand.Motion.traceLevel.velocity(
            target: target - springFrom, initialVelocity: springVelocity, time: elapsed)
    }
}
