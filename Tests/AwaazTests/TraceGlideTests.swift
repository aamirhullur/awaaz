import Foundation
import Testing

@testable import Awaaz

// ADR 0011 D442
@Suite struct TraceGlideTests {
    enum Take: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case start, talking, silence, loud, late, missing, burst, stalled, released, shortTake

        var testDescription: String { rawValue }

        var arrivals: [(at: Double, heights: [Double])] {
            func steady(_ count: Int, _ height: (Int) -> Double) -> [(Double, [Double])] {
                (0..<count).map { (Double($0) * 0.08, [height($0)]) }
            }
            func voice(_ index: Int) -> Double { 0.17 + 0.8 * abs(sin(Double(index) * 1.7)) }
            switch self {
            case .start: return steady(6, voice)
            case .talking, .released: return steady(60, voice)
            case .silence: return steady(50) { _ in LevelHistory.silence }
            case .loud: return steady(50) { $0 % 2 == 0 ? 1 : LevelHistory.silence }
            case .late:
                return steady(50, voice).enumerated().map { index, step in
                    (step.0 + (index % 3 == 0 ? 0.055 : 0), step.1)
                }
            case .missing: return steady(60, voice).filter { !(20..<24).contains(Int($0.0 / 0.08)) }
            case .burst:
                return steady(20, voice) + [(1.75, (0..<9).map(voice)), (1.76, [1]), (1.9, [0.2])]
            case .stalled: return steady(20, voice) + [(3, (0..<17).map(voice)), (3.08, [0.9])]
            case .shortTake: return steady(4, voice)
            }
        }

        var releasedAfter: Double? { self == .released || self == .shortTake ? 0.03 : nil }
    }

    struct Gap {
        var x = 0.0
        var y = 0.0
        var unmatched = 0
    }

    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let rate = 960.0

    static func line(_ glide: LevelHistory.Glide, at moment: Double) -> [LevelHistory.Point] {
        guard let next = glide.moments.firstIndex(where: { $0 >= moment }) else {
            return glide.frames[glide.frames.count - 1]
        }
        guard next > 0 else { return glide.frames[0] }
        let from = glide.moments[next - 1]
        let part = (moment - from) / (glide.moments[next] - from)
        return zip(glide.frames[next - 1], glide.frames[next]).map {
            LevelHistory.Point(
                distance: $0.distance + ($1.distance - $0.distance) * part,
                height: $0.height + ($1.height - $0.height) * part)
        }
    }

    static func gap(_ levels: LevelHistory, from: Double, to: Double, springs: Bool) -> Gap {
        let glide = levels.glide(from: start.addingTimeInterval(from), springs: springs)
        var gap = Gap()
        for step in 0...Int((to - from) * rate) {
            let moment = Double(step) / rate
            let old = levels.points(at: start.addingTimeInterval(from + moment), springs: springs)
            let new = line(glide, at: moment)
            for point in old {
                let near = new.min {
                    abs($0.distance - point.distance) < abs($1.distance - point.distance)
                }
                guard let near, abs(near.distance - point.distance) < 0.25 else {
                    gap.unmatched += 1
                    continue
                }
                gap.x = max(gap.x, abs(near.distance - point.distance))
                gap.y = max(
                    gap.y, abs(near.height - point.height) * Double(Brand.Panel.traceHeight))
            }
        }
        return gap
    }

    @Test(arguments: Take.allCases, [true, false])
    func theGlideIsTheClocksLine(_ take: Take, springs: Bool) {
        var levels = LevelHistory()
        var worst = Gap()
        func measure(from: Double, to: Double) {
            let found = Self.gap(levels, from: from, to: to, springs: springs)
            worst.x = max(worst.x, found.x)
            worst.y = max(worst.y, found.y)
            worst.unmatched += found.unmatched
        }
        let arrivals = take.arrivals
        for (index, arrival) in arrivals.enumerated() {
            levels.push(arrival.heights, at: Self.start.addingTimeInterval(arrival.at))
            let last = index == arrivals.count - 1
            let end = last ? arrival.at + (take.releasedAfter ?? 1) : arrivals[index + 1].at
            measure(from: arrival.at, to: end)
            if last, take.releasedAfter != nil {
                levels.release(at: Self.start.addingTimeInterval(end))
                measure(from: end, to: end + 5)
            }
        }
        print("glide gap \(take) springs \(springs): x \(worst.x) pt, y \(worst.y) pt")
        #expect(worst.unmatched == 0)
        #expect(worst.x < 0.001)
        #expect(worst.y < 0.1)
    }

    @Test func theLineNeverRunsBackwards() {
        for take in Take.allCases {
            var levels = LevelHistory()
            var before: LevelHistory.Point?
            for (index, arrival) in take.arrivals.enumerated() {
                let now = Self.start.addingTimeInterval(arrival.at)
                levels.push(arrival.heights, at: now)
                let glide = levels.glide(from: now, springs: true)
                for (one, two) in zip(glide.frames, glide.frames.dropFirst()) {
                    #expect(zip(one, two).allSatisfy { $0.distance <= $1.distance }, "\(take)")
                }
                let next =
                    index + 1 < take.arrivals.count ? take.arrivals[index + 1].at : arrival.at + 1
                if let before {
                    let same = glide.frames[0][glide.frames[0].count - 1 - arrival.heights.count]
                    #expect(abs(same.distance - before.distance) < 1e-6, "\(take) jumped")
                }
                before = Self.line(glide, at: next - arrival.at).last
            }
        }
    }

    @Test func aGlideIsSmall() {
        var levels = LevelHistory()
        for index in 0..<100 {
            levels.push([0.5], at: Self.start.addingTimeInterval(Double(index) * 0.08))
        }
        let live = levels.glide(from: Self.start.addingTimeInterval(8), springs: true)
        #expect(live.frames.count <= 64)
        #expect(Set(live.frames.map(\.count)) == [LevelHistory.capacity + 1])
    }

    @Test func anEmptyTakeStandsStill() {
        let glide = LevelHistory().glide(from: Self.start, springs: true)
        #expect(glide.duration == 0)
        #expect(
            glide.frames == [[LevelHistory.Point(distance: 0, height: LevelHistory.silence)]])
    }
}
