import SwiftUI

// ADR 0011 D309
nonisolated enum TracePath {
    // ADR 0011 D310
    static func trace(
        _ points: [LevelHistory.Point], in size: CGSize, spacing: CGFloat = 1
    )
        -> Path
    {
        let right = size.width - Brand.Panel.traceStroke / 2
        return polyline(
            points.map { point in
                CGPoint(
                    x: right - CGFloat(point.distance) * spacing,
                    y: y(for: point.height, slotHeight: size.height))
            })
    }

    static func fingerprint(_ levels: [UInt8], in size: CGSize) -> Path {
        let inset = Brand.Panel.traceStroke / 2
        let heights = resample(levels, to: max(2, Int(size.width.rounded())))
        let span = size.width - 2 * inset
        let step = heights.count > 1 ? span / CGFloat(heights.count - 1) : 0
        return polyline(
            heights.enumerated().map { index, height in
                CGPoint(
                    x: inset + CGFloat(index) * step,
                    y: y(for: height, slotHeight: size.height))
            })
    }

    // ADR 0011 D311
    static func resample(_ levels: [UInt8], to count: Int) -> [Double] {
        guard !levels.isEmpty, count > 0 else {
            return Array(repeating: LevelHistory.silence, count: max(count, 0))
        }
        return (0..<count).map { index in
            let start = min(index * levels.count / count, levels.count - 1)
            let end = min(max(start + 1, (index + 1) * levels.count / count), levels.count)
            let covered = levels[start..<end]
            let mean = Double(covered.reduce(0) { $0 + Int($1) }) / Double(covered.count)
            return max(mean / 255, LevelHistory.silence)
        }
    }

    // ADR 0011 D312
    static func y(for height: Double, slotHeight: CGFloat) -> CGFloat {
        slotHeight + 1 - CGFloat(height) * slotHeight
    }

    private static func polyline(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.x - 0.5, y: first.y))
            return path
        }
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }
}
