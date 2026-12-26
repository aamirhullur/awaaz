import SwiftUI
import Synchronization

// ADR 0011 D288
nonisolated struct PreviewWordRenderer: TextRenderer {
    let words: [PreviewText.Word]
    let now: Date
    let primary: Color.Resolved
    let volatile: Color.Resolved
    let firm: Brand.Motion.WordMotion
    let arrive: Brand.Motion.WordMotion
    let settleOut: Brand.Motion.WordMotion
    let settleIn: Brand.Motion.WordMotion
    let dropped: Int
    let starts: [Int]
    let check: PreviewLineCheck
    let lineSpacing: CGFloat
    let displayScale: CGFloat

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        PreviewView.draws.add(1, ordering: .relaxed)
        check.compare(layout, with: starts)
        context.translateBy(x: 0, y: offset(of: layout))
        for line in layout {
            for run in line {
                guard let index = run[PreviewWordIndex.self]?.index, words.indices.contains(index)
                else {
                    context.draw(run)
                    continue
                }
                let word = words[index]
                let opacity = opacity(of: word)
                guard opacity > 0 else { continue }
                var copy = context
                copy.opacity = opacity
                copy.addFilter(.colorMultiply(Color(color(of: word))))
                copy.draw(run)
            }
        }
    }

    // ADR 0011 D427
    private func offset(of layout: Text.Layout) -> CGFloat {
        guard dropped > 0, layout.count > 1, let first = layout.first, let last = layout.last
        else { return 0 }
        let pitch =
            (last.typographicBounds.rect.minY - first.typographicBounds.rect.minY)
            / CGFloat(layout.count - 1)
        func height(_ lines: Int) -> CGFloat {
            let natural = CGFloat(lines) * pitch - lineSpacing
            return (natural * displayScale).rounded(.up) / displayScale
        }
        return height(layout.count) - height(layout.count + dropped) + CGFloat(dropped) * pitch
    }

    private func opacity(of word: PreviewText.Word) -> Double {
        var opacity = 1.0
        if let arriveStart = word.arriveStart {
            opacity *= arrive.progress(elapsed: now.timeIntervalSince(arriveStart))
        }
        if let appearStart = word.appearStart {
            opacity *= settleIn.progress(elapsed: now.timeIntervalSince(appearStart))
        }
        if let leaveStart = word.leaveStart {
            opacity *= 1 - settleOut.progress(elapsed: now.timeIntervalSince(leaveStart))
        }
        return opacity
    }

    private func color(of word: PreviewText.Word) -> Color.Resolved {
        if word.isVolatile { return volatile }
        guard let firmStart = word.firmStart else { return primary }
        let progress = Float(firm.progress(elapsed: now.timeIntervalSince(firmStart)))
        return Color.Resolved(
            red: volatile.red + (primary.red - volatile.red) * progress,
            green: volatile.green + (primary.green - volatile.green) * progress,
            blue: volatile.blue + (primary.blue - volatile.blue) * progress,
            opacity: volatile.opacity + (primary.opacity - volatile.opacity) * progress)
    }
}
