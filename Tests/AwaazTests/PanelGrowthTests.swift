import SwiftUI
import Testing

@testable import Awaaz

// ADR 0011 D390
@Suite struct PanelGrowthTests {
    @Test(arguments: [true, false])
    func reduceMotionMovesBothSidesTogether(opening: Bool) {
        let growth = Brand.Motion.Growth.panel(opening: opening, reduceMotion: true)
        #expect(growth.width == Brand.Motion.Reduced.panelGrow)
        #expect(growth.height == Brand.Motion.Reduced.panelGrow)
        #expect(growth.words == Brand.Motion.Reduced.panelGrow)
    }
}
