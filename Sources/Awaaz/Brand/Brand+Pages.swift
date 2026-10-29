import SwiftUI

// Geometry for the Settings, Apps and Dictionary pages of the one window.
extension Brand.Window {
    /// The profile list on the Apps page, the mock's.
    static let profileListWidth: CGFloat = 220
    /// The narrowest a profile row's title and detail get beside their control before the
    /// control moves under them.
    static let profileRowTitleMinWidth: CGFloat = 180
    /// An app's icon in a take's detail and on the Apps page, and the stand-in square when the
    /// app is not installed.
    static let appIconSize: CGFloat = 16
    /// The Heard column beside Added and Fired, narrower so Written as keeps its room.
    static let tableHistoryLeadingColumnWidth: CGFloat = 120
    /// The Dictionary's Fired column.
    static let tableFiredColumnWidth: CGFloat = 44
    /// The Learned chip in a Dictionary row.
    static let learnedChipHeight: CGFloat = 16
    /// The Dictionary's arrow column between heard and written.
    static let tableArrowColumnWidth: CGFloat = 22
    /// The arrow between heard and written words, in a Dictionary row and its summary.
    static let pairArrowSize: CGFloat = 10
    /// The tint behind heard and written words, of their amber and blue.
    static let pairTintOpacity: Double = 0.13
    /// How far the tint reaches past a heard or written word on each side.
    static let pairTintInset: CGFloat = 2
    /// The underline under the Dictionary's tab in front.
    static let tabUnderlineHeight: CGFloat = 2
    /// Space between the Dictionary's tabs.
    static let tabGap: CGFloat = 20
    /// The Dictionary's search field in the page header, the mock's .search.
    static let searchFieldWidth: CGFloat = 190
    /// The Dictionary's search field where the full width would wrap the title, as beside Add
    /// a snippet in the narrowest window.
    static let searchFieldNarrowWidth: CGFloat = 150
    /// The Extra instruction field's shortest height, three lines.
    static let instructionMinimumLines: Int = 3
    /// The Extra instruction field's tallest height before it scrolls.
    static let instructionMaximumLines: Int = 8
    /// Space between two grouped cards, and above each group on the Privacy page.
    static let cardGap: CGFloat = 14
    /// Space between a group's heading and its card.
    static let cardHeadingGap: CGFloat = 6
}

extension Brand.Symbol {
    /// The arrow from a heard word to what is written for it, on the Dictionary page.
    static let pairArrow = "arrow.right"
}

// The Apps page's level slider and sample take, and sample take.
extension Brand.Window {
    /// The widest the Apps page's settings column grows, so the slider and the sample stay a
    /// readable measure in a wide window.
    static let appsDetailMaxWidth: CGFloat = 560
    /// Space between the profile list and the selected profile's settings.
    static let appsColumnGap: CGFloat = 28
    /// The tint behind a word the sample marks as removed or added, over the word's own colour.
    static let changeTintOpacity: Double = 0.14
    /// Extra space between the sample take's lines, so the tinted words do not touch.
    static let sampleLineSpacing: CGFloat = 7
    /// The level slider's track.
    static let levelTrackHeight: CGFloat = 4
    /// The level slider's knob.
    static let levelKnobSize: CGFloat = 18
    /// The blur of the shadow under the level slider's knob.
    static let levelKnobShadowRadius: CGFloat = 1.5
    /// How dark the shadow under the level slider's knob is.
    static let levelKnobShadowOpacity: Double = 0.25
    /// How far the shadow under the level slider's knob drops.
    static let levelKnobShadowOffset: CGFloat = 1
    /// The hairline round the level slider's knob.
    static let levelKnobEdgeWidth: CGFloat = 0.5
}

extension Brand.Color {
    /// The level slider's knob, white in both appearances as a system slider's knob is.
    static let levelKnob: SwiftUI.Color = .white
}

extension Brand.Symbol {
    /// The Apps page's Everything else row, standing in for every app without a profile.
    static let everyOtherApp = "asterisk"
}
