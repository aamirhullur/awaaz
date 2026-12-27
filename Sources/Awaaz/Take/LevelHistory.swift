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
        let newest = newestIndex(at: position)
        let oldest = oldestIndex(at: position)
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

    // ADR 0011 D442
    func glide(from now: Date, springs: Bool) -> Glide {
        let start = scrollPosition(at: now)
        let end = releasedAt == nil ? Double(count) : Double(count + Self.capacity + 1)
        let scroll = max(0, end - start) * Self.bucketSeconds
        let spring = Self.springSeconds - now.timeIntervalSince(springSince)
        let settled = springs && !buckets.isEmpty ? max(0, spring) : 0
        let passes = stride(from: start.rounded(.up), through: end, by: 1).flatMap { bucket in
            let pass = (bucket - start) * Self.bucketSeconds
            return [pass - Self.passSeconds, pass + Self.passSeconds]
        }
        let moments = Set(stride(from: 0, to: settled, by: Self.springStep))
            .union(passes.filter { $0 > 0 && $0 < scroll })
            .union([0, settled, scroll]).sorted()
        let frames = moments.map { points(at: now.addingTimeInterval($0), springs: springs) }
        let oldest = moments.map { oldestIndex(at: scrollPosition(at: now.addingTimeInterval($0))) }
        let first = oldest.min() ?? -1
        let ends = zip(oldest, frames).map { $0 - first + $1.count }
        let length = max(1, ends.max() ?? 1)
        return Glide(
            moments: moments,
            frames: zip(oldest, frames).map { oldest, frame in
                let hidden = Point(distance: -3, height: Self.silence)
                let before = Array(repeating: frame.first ?? hidden, count: oldest - first)
                let after = Array(
                    repeating: frame.last ?? hidden, count: length - before.count - frame.count)
                return before + frame + after
            })
    }

    // ADR 0011 D442
    func continues(_ earlier: LevelHistory) -> Bool {
        count >= earlier.count && (earlier.releasedAt == nil || earlier.releasedAt == releasedAt)
    }

    // ADR 0011 D442
    struct Glide: Equatable {
        let moments: [Double]
        let frames: [[Point]]

        var duration: Double { moments.last ?? 0 }
    }

    private static let springSeconds = 0.25
    private static let springStep = 1.0 / 240
    private static let passSeconds = 0.0001

    private func oldestIndex(at position: Double) -> Int {
        max(-1, newestIndex(at: position) - Self.capacity)
    }

    private func newestIndex(at position: Double) -> Int {
        releasedAt == nil ? count - 1 : Int(position.rounded(.up))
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
