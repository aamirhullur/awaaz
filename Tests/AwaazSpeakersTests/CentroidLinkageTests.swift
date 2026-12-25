import Foundation
import Testing

@testable import AwaazSpeakers

// ADR 0016 D4
@Suite struct CentroidLinkageTests {
    @Test(arguments: ["synth", "ties", "random"])
    func matchesFastclusterToTheBit(_ name: String) throws {
        let points = try Fixture.points("linkage-\(name).f64")
        let rows = try Fixture.doubles("linkage-\(name)-rows.f64")
        for linkage in [
            try CentroidLinkage.linkage(
                points.values, count: points.count, dimension: points.dimension),
            OrderedLinkage.linkage(points.values, count: points.count, dimension: points.dimension),
        ] {
            let linkage = try #require(linkage)
            #expect(linkage.count == (points.count - 1) * 4)
            #expect(linkage.map(\.bitPattern) == rows.map(\.bitPattern))
        }
    }

    // ADR 0016 D32
    @Test(arguments: OddPoints.all)
    func matchesTheOrderedSumsToTheBit(_ points: OddPoints) throws {
        #expect(
            (CloseRows(points.values, count: points.count, dimension: points.dimension) != nil)
                == points.bounded)
        let ordered = try #require(
            OrderedLinkage.linkage(points.values, count: points.count, dimension: points.dimension))
        let linkage = try #require(
            try CentroidLinkage.linkage(
                points.values, count: points.count, dimension: points.dimension))
        #expect(linkage.map(\.bitPattern) == ordered.map(\.bitPattern))
    }

    // ADR 0016 D32
    @Test func farPointsAreNoCandidates() throws {
        var random = SeededRandom(state: 11)
        let points = OddPoints.spread(200, 256, &random)
        let close = try #require(CloseRows(points, count: 200, dimension: 256))
        var found = 0
        close.firstCandidates { _, candidates in found += candidates.count }
        #expect(found < 400)
    }

    // ADR 0016 D32
    @Test(arguments: [1.0, 0x1p-40])
    func aCancelledTaskStopsTheLinkage(_ scale: Double) async throws {
        var random = SeededRandom(state: 5)
        let points = OddPoints.spread(40, 8, &random).map { $0 * scale }
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try CentroidLinkage.linkage(points, count: 40, dimension: 8)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    // ADR 0016 D32
    @Test func aCancelledClusteringNeverSplitsIntoSingles() async throws {
        let stopped = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try AHCClustering().cluster(
                embeddingFeatures: [[1, 0], [1, 0], [0, 1]], threshold: 0.6)
        }
        await #expect(throws: CancellationError.self) { try await stopped.value }
    }

    @Test func fewerThanTwoPointsMergeNothing() throws {
        let none = try CentroidLinkage.linkage([], count: 0, dimension: 3)
        let one = try CentroidLinkage.linkage([1, 2, 3], count: 1, dimension: 3)
        #expect(none == [])
        #expect(one == [])
    }

    @Test func twoPointsMergeAtTheirDistance() throws {
        let up = try CentroidLinkage.linkage([0, 0, 3, 4], count: 2, dimension: 2)
        let down = try CentroidLinkage.linkage([3, 4, 0, 0], count: 2, dimension: 2)
        #expect(up == [0, 1, 5, 2])
        #expect(down == [0, 1, 5, 2])
    }

    @Test func aMergedPairActsAsItsCentroid() throws {
        let linkage = try CentroidLinkage.linkage([0, 2, 10], count: 3, dimension: 1)
        #expect(linkage == [0, 1, 2, 2, 2, 3, 9, 3])
    }

    @Test func noDimensionOrAValueNotFiniteFails() throws {
        let flat = try CentroidLinkage.linkage([], count: 2, dimension: 0)
        let nan = try CentroidLinkage.linkage([0, .nan, 1, 1], count: 2, dimension: 2)
        let infinite = try CentroidLinkage.linkage([0, 1, .infinity, 1], count: 2, dimension: 2)
        #expect(flat == nil)
        #expect(nan == nil)
        #expect(infinite == nil)
    }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// ADR 0016 D32
struct OddPoints: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let values: [Double]
    let dimension: Int
    let bounded: Bool
    var count: Int { values.count / dimension }

    init(_ name: String, _ dimension: Int, bounded: Bool = true, _ values: [Double]) {
        testDescription = name
        self.values = values
        self.dimension = dimension
        self.bounded = bounded
    }

    static func spread(_ count: Int, _ dimension: Int, _ random: inout SeededRandom) -> [Double] {
        (0..<count).flatMap { _ in
            let row = (0..<dimension).map { _ in Double.random(in: -1...1, using: &random) }
            let length = row.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return row.map { $0 / length }
        }
    }

    static func near(
        _ count: Int, _ dimension: Int, by step: Double, _ random: inout SeededRandom
    ) -> [Double] {
        let center = spread(1, dimension, &random)
        return (0..<count).flatMap { _ in
            center.map { $0 + step * Double.random(in: -1...1, using: &random) }
        }
    }

    static func shells(_ count: Int, _ dimension: Int, _ random: inout SeededRandom) -> [Double] {
        let center = spread(1, dimension, &random)
        return center
            + (1..<count).flatMap { place in
                let away = spread(1, dimension, &random)
                let radius = 0.5 + Double(place % 7) * 1e-9
                return zip(center, away).map { $0 + radius * $1 }
            }
    }

    static let all: [OddPoints] = {
        var random = SeededRandom(state: 32)
        var all = [1, 2, 3, 17, 256].map {
            OddPoints("spread over \($0)", $0, spread(150, $0, &random))
        }
        for step in [1e-3, 1e-5, 1e-7, 1e-9, 1e-15] {
            all.append(
                OddPoints("within \(step) of each other", 256, near(90, 256, by: step, &random)))
        }
        all.append(OddPoints("almost one distance from the first", 64, shells(120, 64, &random)))
        let few = spread(40, 16, &random)
        var copies: [Double] = []
        for place in (0..<120).shuffled(using: &random) {
            let from = place % 40 * 16
            copies += few[from..<from + 16]
        }
        all.append(OddPoints("three of each", 16, copies))
        var same: [Double] = []
        for _ in 0..<70 { same += few[..<16] }
        all.append(OddPoints("all the same", 16, same))
        var lattice: [Double] = []
        for place in (0..<125).shuffled(using: &random) {
            lattice += [Double(place % 5), Double(place / 5 % 5), Double(place / 25)]
        }
        all.append(OddPoints("a lattice", 3, lattice))
        all.append(OddPoints("a far lattice", 3, lattice.map { $0 + 1000 }))
        var corners = [Double](repeating: 0, count: 64 * 64)
        for row in 0..<64 { corners[row * 65] = 1 }
        all.append(OddPoints("one distance apart", 64, corners))
        let plain = spread(80, 32, &random)
        for (name, scale, bounded) in [
            ("just inside the smallest", 0x1.1p-30, true),
            ("just under the smallest", 0x1p-31, false), ("tiny", 1e-30, false),
            ("too small to square", 1e-170, false), ("large", 1e15, true),
            ("just inside the largest", 0x1.fp59, true),
            ("just over the largest", 0x1p61, false), ("past single precision", 1e60, false),
            ("too large to square", 1e160, false),
        ] {
            all.append(OddPoints(name, 32, bounded: bounded, plain.map { $0 * scale }))
        }
        var mixed = plain
        for place in mixed.indices { mixed[place] *= pow(10, Double(place / 32 % 12) - 6) }
        all.append(OddPoints("norms from 1e-6 to 1e5", 32, mixed))
        all.append(OddPoints("one far away", 32, plain + spread(1, 32, &random).map { $0 * 1e9 }))
        all.append(OddPoints("one at zero", 32, plain + [Double](repeating: 0, count: 32)))
        all.append(
            OddPoints("nothing but zeros", 4, bounded: false, [Double](repeating: 0, count: 80)))
        all.append(OddPoints("two points", 32, spread(2, 32, &random)))
        all.append(OddPoints("the same two", 2, [1, 0, 1, 0]))
        all.append(OddPoints("the block's edge", 8, spread(65, 8, &random)))
        return all
    }()
}
