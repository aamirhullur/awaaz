import Foundation
import SwiftUI

// ADR 0011 D290
nonisolated struct LevelHistory: Equatable {
    // ADR 0011 D291
    struct Point: Equatable {
        let distance: Double
        let height: Double
    }

    static let silence = Double(Brand.Panel.traceMinPointHeight / Brand.Panel.traceHeight)
    // ADR 0011 D292
    static let bucketSeconds = 0.08
    static let capacity = Brand.Panel.traceBuckets

    private(set) var buckets: [Double] = []
    private(set) var count = 0
    private(set) var releasedAt: Date?
    private var lag: Double = 0
    private var lagSince = Date.distantPast
    private var springFrom = silence
    private var springVelocity: Double = 0
    private var springSince = Date.distantPast

    init() {}

    init(settled heights: [Double]) {
        buckets = Array(heights.suffix(Self.capacity))
        count = heights.count
        springFrom = heights.last ?? Self.silence
    }

    // ADR 0011 D293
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

    mutating func release(at now: Date) {
        guard releasedAt == nil else { return }
        lag = currentLag(at: now)
        lagSince = now
        releasedAt = now
    }

    mutating func reset() {
        self = LevelHistory()
    }

    func points(at now: Date, springs: Bool) -> [Point] {
        let position = scrollPosition(at: now)
        // ADR 0011 D294
        let newest = releasedAt == nil ? count - 1 : Int(position.rounded(.up))
        let oldest = max(-1, newest - Self.capacity)
        var points: [Point] = []
        points.reserveCapacity(newest - oldest + 1)
        // ADR 0011 D295
        for index in oldest...newest {
            let distance = position - Double(index + 1)
            guard distance > -1 else { continue }
            points.append(
                Point(distance: distance, height: height(of: index, at: now, springs: springs)))
        }
        return points
    }

    var pillSlotWidth: CGFloat {
        min(
            max(CGFloat(count + 1), Brand.Panel.traceSlotMinWidth), Brand.Panel.traceSlotMaxWidth)
    }

    static func storedLevel(_ height: Double) -> UInt8 {
        UInt8((min(max(height, 0), 1) * 255).rounded())
    }

    var levelPercent: Int {
        let newest = buckets.last ?? Self.silence
        return Int(((newest - Self.silence) / (1 - Self.silence) * 100).rounded())
    }

    private func scrollPosition(at now: Date) -> Double {
        let arrived = Double(count) - currentLag(at: releasedAt ?? now)
        guard let releasedAt else { return arrived }
        return arrived + max(0, now.timeIntervalSince(releasedAt)) / Self.bucketSeconds
    }

    private func currentLag(at now: Date) -> Double {
        max(0, lag - max(0, now.timeIntervalSince(lagSince)) / Self.bucketSeconds)
    }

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
