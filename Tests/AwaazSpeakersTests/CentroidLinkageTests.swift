import Testing

@testable import AwaazSpeakers

// ADR 0016 D4
@Suite struct CentroidLinkageTests {
    @Test(arguments: ["synth", "ties", "random"])
    func matchesFastclusterToTheBit(_ name: String) throws {
        let points = try Fixture.points("linkage-\(name).f64")
        let rows = try Fixture.doubles("linkage-\(name)-rows.f64")
        let linkage = try #require(
            CentroidLinkage.linkage(points.values, count: points.count, dimension: points.dimension)
        )
        #expect(linkage.count == (points.count - 1) * 4)
        #expect(linkage.map(\.bitPattern) == rows.map(\.bitPattern))
    }

    @Test func fewerThanTwoPointsMergeNothing() {
        #expect(CentroidLinkage.linkage([], count: 0, dimension: 3) == [])
        #expect(CentroidLinkage.linkage([1, 2, 3], count: 1, dimension: 3) == [])
    }

    @Test func twoPointsMergeAtTheirDistance() {
        #expect(CentroidLinkage.linkage([0, 0, 3, 4], count: 2, dimension: 2) == [0, 1, 5, 2])
        #expect(CentroidLinkage.linkage([3, 4, 0, 0], count: 2, dimension: 2) == [0, 1, 5, 2])
    }

    @Test func aMergedPairActsAsItsCentroid() {
        let linkage = CentroidLinkage.linkage([0, 2, 10], count: 3, dimension: 1)
        #expect(linkage == [0, 1, 2, 2, 2, 3, 9, 3])
    }

    @Test func noDimensionOrAValueNotFiniteFails() {
        #expect(CentroidLinkage.linkage([], count: 2, dimension: 0) == nil)
        #expect(CentroidLinkage.linkage([0, .nan, 1, 1], count: 2, dimension: 2) == nil)
        #expect(CentroidLinkage.linkage([0, 1, .infinity, 1], count: 2, dimension: 2) == nil)
    }
}
