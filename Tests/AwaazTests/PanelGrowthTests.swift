import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D390
@Suite struct PanelGrowthTests {
    @Test(arguments: [true, false])
    func reduceMotionTablePicksReducedGrow(opening: Bool) {
        let growth = Brand.Motion.Growth.panel(opening: opening, reduceMotion: true)
        #expect(growth.width == Brand.Motion.Reduced.panelGrow)
        #expect(growth.height == Brand.Motion.Reduced.panelGrow)
        #expect(growth.words == Brand.Motion.Reduced.panelGrow)
    }

    // ADR 0011 D390
    @Test func thePillWidensBeforeItGrowsTaller() {
        #expect(
            Brand.Motion.Growth.panel(opening: true, reduceMotion: false)
                == Brand.Motion.CardOpen.growth)
        var growing = 0
        var widthAhead = 0
        for ms in 0...600 {
            let elapsed = Double(ms) / 1000
            let width = Brand.Motion.CardOpen.width.progress(at: elapsed)
            let height = Brand.Motion.CardOpen.height.progress(at: elapsed)
            guard height > 0.1, height < 0.9 else { continue }
            growing += 1
            #expect(width >= height - 0.03, "at \(ms) ms width \(width), height \(height)")
            if width > height + 0.04 { widthAhead += 1 }
        }
        #expect(growing > 0, "the height never moved")
        #expect(widthAhead > 0, "no moment had the width ahead of the height")
    }

    // ADR 0011 D395
    @Test func theWordsAreGoneBeforeAnEdgeReachesThem() {
        #expect(
            Brand.Motion.Growth.panel(opening: false, reduceMotion: false)
                == Brand.Motion.CardClose.growth)
        let card = Double(Brand.Panel.cardWidth)
        let pill = Double(
            2 * Brand.Panel.paddingHorizontal + Brand.Panel.indicatorSymbolSize
                + Brand.Panel.indicatorGap)
        let lines = 2 * Double(Brand.Font.Leading.previewText)
        let bottom = Double(Brand.Panel.captionRowHeight)
        let tall = Double(Brand.Panel.textTop) + lines + bottom
        let left = Double(Brand.Panel.paddingHorizontal)
        let right = card - left
        let top = bottom + lines
        var cuts = 0
        for ms in 0...600 {
            let close = Brand.Motion.CardClose.frame(at: Double(ms) / 1000)
            let edges = [
                ("right edge", close.width, card - (card - pill) * close.width, left, right),
                ("top edge", close.height, tall - (tall - bottom) * close.height, bottom, top),
                ("text's own top", close.height, top - lines * close.height, bottom, top),
            ]
            for (edge, moved, at, low, high) in edges where moved < 0.999 && low < at && at < high {
                cuts += 1
                #expect(
                    close.words < 0.1,
                    "at \(ms) ms the \(edge) cuts the text at \(at) pt, words at \(close.words)")
            }
        }
        #expect(cuts > 0, "no edge crossed the text")
    }
}
