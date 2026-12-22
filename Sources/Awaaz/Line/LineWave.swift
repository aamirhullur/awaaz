import SwiftUI

// ADR 0011 D403
nonisolated enum LineWave {
    static func noise(_ x: Double) -> Double {
        let whole = x.rounded(.down)
        let part = x - whole
        let ease = part * part * (3 - 2 * part)
        return scatter(whole) + (scatter(whole + 1) - scatter(whole)) * ease
    }

    private static func scatter(_ value: Double) -> Double {
        let wide = sin(value * 127.1) * 43758.5453
        return wide - wide.rounded(.down)
    }

    static func path(
        from start: CGFloat, to end: CGFloat, base: CGFloat, height: CGFloat, seed: Double,
        tightness: CGFloat = 1, strength: ((CGFloat) -> Double)? = nil
    ) -> Path {
        var path = Path()
        let length = max(end - start, Brand.Line.waveStep * 4)
        var phase = 0.0
        var along: CGFloat = 0
        while along <= length {
            let edge = Double(
                min(1, along / Brand.Line.waveEdge, (length - along) / Brand.Line.waveEdge))
            let soft = edge * edge * (3 - 2 * edge)
            let loud = strength?(start + along) ?? noise(seed * 13 + Double(along) * 0.09)
            let rise = Double(height) * soft * (0.28 + 0.85 * loud)
            phase +=
                Double(Brand.Line.waveStep * tightness)
                * (0.72 + 0.4 * noise(seed * 7 + Double(along) * 0.05))
            let point = CGPoint(x: start + along, y: base - CGFloat(rise * sin(phase)))
            if along == 0 { path.move(to: point) } else { path.addLine(to: point) }
            along += Brand.Line.waveStep
        }
        return path
    }

    static func loudness(_ levels: [UInt8], at share: Double) -> Double {
        guard let loudest = levels.max(), loudest > 0 else { return 0.5 }
        let index = min(max(Int(share * Double(levels.count)), 0), levels.count - 1)
        return Double(levels[index]) / Double(loudest)
    }
}
