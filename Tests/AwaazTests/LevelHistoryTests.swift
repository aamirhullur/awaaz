import Foundation
import Testing

@testable import Awaaz

@Suite struct LevelHistoryTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func anEmptyTakeIsADotAtTheCaret() {
        let points = LevelHistory().points(at: start, springs: true)
        #expect(points == [LevelHistory.Point(distance: 0, height: LevelHistory.silence)])
    }

    @Test func aBucketScrollsInOverEightyMilliseconds() throws {
        var history = LevelHistory()
        history.push([0.8], at: start)
        let arriving = history.points(at: start, springs: false)
        #expect(arriving.count == 1)
        let settled = history.points(at: start.addingTimeInterval(0.08), springs: false)
        #expect(settled.count == 2)
        let newest = try #require(settled.last)
        #expect(abs(newest.distance) < 1e-9)
        #expect(newest.height == 0.8)
        #expect(abs(settled[0].distance - 1) < 1e-9)
    }

    @Test func theNewestPointSpringsFromWhereItWas() throws {
        var history = LevelHistory()
        history.push([0.9], at: start)
        let early = try #require(
            history.points(at: start.addingTimeInterval(0.01), springs: true).last)
        #expect(early.height < 0.9)
        #expect(early.height > LevelHistory.silence)
        let late = try #require(history.points(at: start.addingTimeInterval(1), springs: true).last)
        #expect(abs(late.height - 0.9) < 0.001)
    }

    @Test func afterReleaseSilenceDrainsTheLine() throws {
        var history = LevelHistory()
        history.push(Array(repeating: 0.9, count: 40), at: start)
        let released = start.addingTimeInterval(4)
        history.release(at: released)
        let drained = history.points(at: released.addingTimeInterval(3.3), springs: false)
        #expect(drained.count <= LevelHistory.capacity + 1)
        #expect(drained.allSatisfy { $0.height == LevelHistory.silence })
        #expect(history.count == 40)
    }

    @Test func thePillSlotFollowsTheLineWithinItsBounds() {
        var history = LevelHistory()
        #expect(history.pillSlotWidth == 4)
        history.push(Array(repeating: 0.5, count: 10), at: start)
        #expect(history.pillSlotWidth == 11)
        history.push(Array(repeating: 0.5, count: 100), at: start)
        #expect(history.pillSlotWidth == 40)
    }

    @Test(arguments: [(0.0, UInt8(0)), (1.0, 255), (0.5, 128), (2.0, 255)])
    func storedLevelsAreFractionsOf255(height: Double, byte: UInt8) {
        #expect(LevelHistory.storedLevel(height) == byte)
    }

    @Test func tracePointsFollowTheBrandCurve() {
        #expect(abs(Brand.Panel.tracePoint(rms: 0) - LevelHistory.silence) < 1e-9)
        #expect(abs(Brand.Panel.tracePoint(rms: 0.316227766) - 1) < 1e-4)
        // -20 dB: 2 + 10 x 0.75 = 9.5 of 12 pt.
        #expect(abs(Brand.Panel.tracePoint(rms: 0.1) - 9.5 / 12) < 1e-4)
        // -30 dB sits halfway up the curve: 2 + 10 x 0.5 = 7 of 12 pt.
        #expect(abs(Brand.Panel.tracePoint(rms: 0.0316227766) - 7.0 / 12) < 1e-4)
    }
}
