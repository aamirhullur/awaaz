import CoreGraphics
import SwiftUI

// ADR 0011 D404
nonisolated struct LineZoom: Equatable, Animatable {
    var week = 0.0
    var call = 0.0
    var row = 0.0
    var dim = 0.0

    var animatableData:
        AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>
    {
        get { AnimatablePair(AnimatablePair(week, call), AnimatablePair(row, dim)) }
        set {
            week = newValue.first.first
            call = newValue.first.second
            row = newValue.second.first
            dim = newValue.second.second
        }
    }
}

// ADR 0011 D404
nonisolated struct LineGeometry: Equatable {
    let width: CGFloat
    let zoom: LineZoom
    let dayHours: ClosedRange<Double>
    let weekHours: ClosedRange<Double>
    let callHours: ClosedRange<Double>?

    static let usualHours = 8.0...19.0

    static func between(_ from: CGFloat, _ to: CGFloat, _ share: Double) -> CGFloat {
        from + (to - from) * CGFloat(share)
    }

    static func between(_ from: Double, _ to: Double, _ share: Double) -> Double {
        from + (to - from) * share
    }

    static func unit(_ value: Double) -> Double { min(max(value, 0), 1) }

    // ADR 0011 D404
    static func hours(of marks: [Double]) -> ClosedRange<Double> {
        let first = min(usualHours.lowerBound, marks.min().map { $0.rounded(.down) } ?? 24)
        let last = max(usualHours.upperBound, marks.max().map { $0.rounded(.up) } ?? 0)
        return max(first, 0)...max(last, first + 1)
    }

    var shown: ClosedRange<Double> {
        let near =
            Self.between(
                dayHours.lowerBound, weekHours.lowerBound, zoom.week)...Self.between(
                dayHours.upperBound, weekHours.upperBound, zoom.week)
        guard let callHours, zoom.call > 0 else { return near }
        let from = near.upperBound - near.lowerBound
        let to = callHours.upperBound - callHours.lowerBound
        let left = callHours.lowerBound - near.lowerBound
        let right = near.upperBound - callHours.upperBound
        guard from > to, to > 0, left + right > 0 else { return callHours }
        let still = left / (left + right)
        let length = from * pow(to / from, zoom.call)
        let start = near.lowerBound + still * (from - length)
        return start...(start + length)
    }

    var left: CGFloat {
        Self.between(
            Self.between(Brand.Line.margin, Brand.Line.margin + Brand.Line.weekGutter, zoom.week),
            Brand.Line.margin + Brand.Line.laneGutter, zoom.call)
    }

    var right: CGFloat { width - Brand.Line.margin }

    func x(_ hour: Double) -> CGFloat {
        let shown = shown
        let share = (hour - shown.lowerBound) / (shown.upperBound - shown.lowerBound)
        return left + (right - left) * CGFloat(share)
    }

    func hour(at x: CGFloat) -> Double {
        let shown = shown
        guard right > left else { return shown.lowerBound }
        return shown.lowerBound
            + Double((x - left) / (right - left)) * (shown.upperBound - shown.lowerBound)
    }

    var rowHeight: CGFloat { Self.between(Brand.Line.dayRow, Brand.Line.weekRow, zoom.week) }

    func rowTop(_ index: Int) -> CGFloat {
        Self.between(
            CGFloat(Double(index) - zoom.row) * Brand.Line.dayHeight,
            Brand.Line.weekTop + CGFloat(index) * Brand.Line.weekRow, zoom.week)
    }

    func base(_ index: Int) -> CGFloat { rowTop(index) + rowHeight * Brand.Line.base }

    func weekRow(at y: CGFloat, of count: Int) -> Int {
        min(max(Int((y - Brand.Line.weekTop) / Brand.Line.weekRow), 0), max(count - 1, 0))
    }

    func laneY(_ person: Int, base: CGFloat) -> CGFloat {
        let height = Self.between(Brand.Line.callHeight, Brand.Line.weekCallHeight, zoom.week)
        let near = base + height * Brand.Line.callLane * (person == 0 ? -1 : 1)
        return Self.between(near, Self.lane(person), zoom.call)
    }

    private var callHalf: CGFloat {
        Self.between(Brand.Line.callHeight, Brand.Line.weekCallHeight, zoom.week) / 2
    }

    // ADR 0011 D404
    func callEdges(base: CGFloat, people: Int, near: Double) -> ClosedRange<CGFloat> {
        let half = callHalf
        let around = Brand.Line.laneGap / 2
        let top = Self.between(base - half, Self.lane(0) - around, near)
        let bottom = Self.between(base + half, Self.lane(max(people, 1) - 1) + around, near)
        return top...max(top, bottom)
    }

    // ADR 0011 D404
    func room(forRow index: Int, height: CGFloat) -> Double {
        guard zoom.week > 0 else { return 1 }
        let base = base(index)
        let half = callHalf
        let below = height - Brand.Line.hoursBottom - Brand.Line.titleGap - base - half
        return Self.unit(Double(min(below, base - half) / Brand.Line.rowFade))
    }

    static func lane(_ person: Int) -> CGFloat {
        Brand.Line.laneTop + CGFloat(min(person, Brand.Line.mostLanes - 1)) * Brand.Line.laneGap
    }

    func talkHalf(seconds: Double) -> CGFloat {
        let long = min(CGFloat(seconds) * Brand.Line.talkPerSecond, Brand.Line.talkMost)
        return (Brand.Line.talkLeast + long)
            * Self.between(1, Brand.Line.weekTalkScale, zoom.week)
    }

    static func callHeight(people: Int) -> CGFloat {
        CGFloat(min(max(people, 1), Brand.Line.mostLanes)) * Brand.Line.laneGap
            + Brand.Line.laneBottom + Brand.Line.laneTop / 2
    }

    // ADR 0011 D419
    static func sideDrop(height: CGFloat, in shown: CGRect?) -> CGFloat {
        guard let shown else { return 0 }
        let tooLong = height + Brand.Line.headTop + Brand.Line.pageBottom - shown.height
        return max(shown.minY + Brand.Line.headTop - max(tooLong, 0), 0)
    }

    static func weekHeight(days: Int) -> CGFloat {
        CGFloat(days) * Brand.Line.weekRow + Brand.Line.weekTop + Brand.Line.weekBottom
    }
}
