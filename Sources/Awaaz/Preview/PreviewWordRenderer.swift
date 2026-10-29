import SwiftUI

/// Draws the preview text word by word: each word's color between volatileText and textPrimary
/// (textFirm) and its opacity as it arrives live (textArrive) or leaves and arrives in a settle
/// (textSettle), read from `now`. The text is laid out in white and each word is tinted with a
/// color multiply, so wrapping never changes.
nonisolated struct PreviewWordRenderer: TextRenderer {
    let words: [PreviewText.Word]
    let now: Date
    let primary: Color.Resolved
    let volatile: Color.Resolved
    let firm: Brand.Motion.WordMotion
    let arrive: Brand.Motion.WordMotion
    let settleOut: Brand.Motion.WordMotion
    let settleIn: Brand.Motion.WordMotion

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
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
