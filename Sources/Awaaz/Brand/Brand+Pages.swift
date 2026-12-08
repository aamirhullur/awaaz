import SwiftUI

extension Brand.Window {
    static let profileListWidth: CGFloat = 220
    // ADR 0011 D47
    static let profileRowTitleMinWidth: CGFloat = 180
    static let appIconSize: CGFloat = 16
    // ADR 0011 D48
    static let tableHistoryLeadingColumnWidth: CGFloat = 120
    static let tableFiredColumnWidth: CGFloat = 44
    static let learnedChipHeight: CGFloat = 16
    static let tableArrowColumnWidth: CGFloat = 22
    static let pairArrowSize: CGFloat = 10
    static let pairTintOpacity: Double = 0.13
    static let pairTintInset: CGFloat = 2
    static let tabUnderlineHeight: CGFloat = 2
    static let tabGap: CGFloat = 20
    static let tabGapNarrow: CGFloat = 12
    static let searchFieldWidth: CGFloat = 190
    static let searchFieldNarrowWidth: CGFloat = 150
    static let instructionMinimumLines: Int = 3
    static let instructionMaximumLines: Int = 8
    static let cardGap: CGFloat = 14
    static let cardHeadingGap: CGFloat = 6
}

extension Brand.Symbol {
    static let pairArrow = "arrow.right"
}

extension Brand.Window {
    // ADR 0011 D49
    static let appsDetailMaxWidth: CGFloat = 560
    static let appsColumnGap: CGFloat = 28
    static let changeTintOpacity: Double = 0.14
    // ADR 0011 D50
    static let sampleLineSpacing: CGFloat = 7
    static let levelTrackHeight: CGFloat = 4
    static let levelKnobSize: CGFloat = 18
    static let levelKnobShadowRadius: CGFloat = 1.5
    static let levelKnobShadowOpacity: Double = 0.25
    static let levelKnobShadowOffset: CGFloat = 1
    static let levelKnobEdgeWidth: CGFloat = 0.5
}

extension Brand.Color {
    // ADR 0011 D51
    static let levelKnob: SwiftUI.Color = .white
}

extension Brand.Symbol {
    static let everyOtherApp = "asterisk"
}
