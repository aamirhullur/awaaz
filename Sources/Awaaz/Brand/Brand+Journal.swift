import SwiftUI

// The Takes page as a journal: one column, every take in full,
// and the selected take open where it sits.
extension Brand {
    /// Journal geometry and type.
    nonisolated enum Journal {
        /// The time and fingerprint column at the start of a row.
        static let timeColumnWidth: CGFloat = 74
        /// Between the time column and the take.
        static let columnGap: CGFloat = 14
        /// A row's side padding; the list insets its rows by the page margin less this, so a
        /// take's time lines up with the page header.
        static let rowPadding: CGFloat = 14
        /// A row's top and bottom padding.
        static let rowVerticalPadding: CGFloat = 12
        /// The corner radius of a row's wash and of the open take's card.
        static let rowRadius: CGFloat = Radius.md
        /// Kept clear after a take's text, which otherwise runs the row's width, so the hover
        /// actions at the top trailing corner never cover its first line.
        static let actionsGutter: CGFloat = 84
        /// Added to a closed take's 15 pt lines, for the 22 pt leading the open text has.
        static let textLineSpacing: CGFloat = 4
        /// Above and below a closed take's text, so it sits where the open text does.
        static let textInset: CGFloat = 2
        /// The day in the page's header: SF Pro Display at 26 pt semibold, as the mock sets it.
        static let title: SwiftUI.Font = .system(size: 26, weight: .semibold)
        /// The day's tracking, -2.5 percent of 26 pt.
        static let titleTracking: CGFloat = -0.65
        /// Between the day and the line under it.
        static let subtitleGap: CGFloat = 6
        /// Under the header's content, over its hairline.
        static let headerBottom: CGFloat = 16
        /// The header's search field.
        static let searchWidth: CGFloat = 210
        /// The search field in a window too narrow for the wide one.
        static let searchNarrowWidth: CGFloat = 150
        /// A later day's name over its takes: 13 pt semibold.
        static let dayHeading: SwiftUI.Font = .system(size: 13, weight: .semibold)
        /// What the open take heard: its label and the well's inner padding.
        static let heardPadding = EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        /// The well's corner radius.
        static let heardRadius: CGFloat = 8
        /// The play button, a disc.
        static let playSize: CGFloat = 28
        /// The play glyph's point size.
        static let playGlyph: CGFloat = 10
        /// The player's waveform height.
        static let waveformHeight: CGFloat = 20
        /// The playhead on the waveform.
        static let playheadWidth: CGFloat = 1.5
        /// The filter button's chevron.
        static let chevron: SwiftUI.Font = .system(size: 9, weight: .semibold)
        /// Between the parts of an open take: text, what it heard, player and actions.
        static let partGap: CGFloat = 14
        /// The time at the start of a row and the quiet rule's words, in SF Mono.
        static let time: SwiftUI.Font = Today.eyebrow
        /// The line under a take's text.
        static let meta: SwiftUI.Font = Today.rowMeta
        /// The quiet rule's words: 11 pt SF Mono.
        static let quiet: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
        /// The quiet rule's height, kept under a day header's so it never reads as a take.
        static let quietHeight: CGFloat = 22
        /// The quiet rule's dashes.
        static let quietDash: [CGFloat] = [3, 3]
        /// The card shadow's vertical offset.
        static let cardShadowOffset: CGFloat = 2
        /// The bar of commands on several selected takes: its corner radius.
        static let selectionBarRadius: CGFloat = 12
        /// The bar's distance from the page's bottom.
        static let selectionBarBottom: CGFloat = 18
        /// The bar's shadow radius.
        static let selectionBarShadowRadius: CGFloat = 22
        /// The bar's shadow opacity of black, heavy enough to show on the dark page.
        static let selectionBarShadowOpacity: Double = 0.4
    }
}

extension Brand.Symbol {
    /// The chevron on the header's filter button.
    static let filterChevron = "chevron.down"
    /// Fix a word, on a take's row and under its open text.
    static let fixAWord = "pencil"
}
