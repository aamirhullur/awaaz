import AppKit
import SwiftUI

// The Today page: the heading with its caret, the day trace, the
// list of recent takes, the words learned and the week.
extension Brand {
    /// Today page geometry, type and motion.
    nonisolated enum Today {
        /// The page's padding from the window's sides, and from the toolbar: the page margin
        /// and the page header's top, as every page has them.
        static let pagePadding = EdgeInsets(top: 8, leading: 40, bottom: 40, trailing: 40)
        /// The heading, every page's title: the Takes page's day.
        static let headline: SwiftUI.Font = Journal.title
        static let headlineTracking: CGFloat = Journal.titleTracking
        /// The times in the list, in SF Mono.
        static let eyebrow: SwiftUI.Font = .system(
            size: 11.5, weight: .regular, design: .monospaced)
        /// The numbers line under the heading.
        static let figures: SwiftUI.Font = .system(size: 13, weight: .regular)

        /// The trace's height; the line sits `traceBaseline` from its top.
        static let traceHeight: CGFloat = 48
        /// Where the line runs, from the trace's top: bursts rise above it.
        static let traceBaseline: CGFloat = 36
        /// Space above and below the trace; above, 24 pt with the page header's own 22.
        static let traceMargin = EdgeInsets(top: 2, leading: 0, bottom: 26, trailing: 0)
        /// The hour labels under the trace, in SF Mono.
        static let hours: SwiftUI.Font = .system(size: 10.5, weight: .regular, design: .monospaced)
        /// Between the trace and its hour labels.
        static let hoursGap: CGFloat = 6
        /// Half the widest hour label, to keep the end labels inside the trace.
        static let hourLabelHalfWidth: CGFloat = 20
        /// The narrowest burst; longer takes add `burstPointsPerSecond`.
        static let burstMinWidth: CGFloat = 10
        /// Burst width per second spoken.
        static let burstPointsPerSecond: CGFloat = 2.2
        /// The widest burst, so one long take does not cover an hour.
        static let burstMaxWidth: CGFloat = 120
        /// The lowest burst's slot; longer takes add `burstHeightPerSecond`.
        static let burstMinHeight: CGFloat = 10
        /// Burst slot height per second spoken.
        static let burstHeightPerSecond: CGFloat = 0.6
        /// The tallest burst's slot.
        static let burstMaxHeight: CGFloat = 32
        /// The highlighted burst's stroke.
        static let burstHighlightStroke: CGFloat = 2
        /// A burst that did not land is drawn dashed.
        static let burstDash: [CGFloat] = [2, 2.5]
        /// The clickable room around a burst.
        static let burstHitSlop: CGFloat = 4
        /// The now caret on the trace.
        static let nowCaretSize = CGSize(width: 2.5, height: 22)
        /// Where the line stops short of the now caret.
        static let nowCaretGap: CGFloat = 6

        /// The right column: the words learned and the week.
        static let sideColumnWidth: CGFloat = 250
        /// Between the list and the right column.
        static let columnGap: CGFloat = 32
        /// The narrowest page that keeps two columns; narrower stacks them.
        static let twoColumnMinWidth: CGFloat = 620
        /// A section label: 11 pt semibold capitals.
        static let label: SwiftUI.Font = .system(size: 11, weight: .semibold)
        /// The section label's tracking, 6 percent of 11 pt.
        static let labelTracking: CGFloat = 0.66
        /// The link at the end of a section label.
        static let labelLink: SwiftUI.Font = .system(size: 11, weight: .medium)
        /// Between a section label and what it heads.
        static let labelGap: CGFloat = 8

        /// The time column of a take's row.
        static let timeColumnWidth: CGFloat = 60
        /// A row's inner padding; the row bleeds by as much so its text lines up with the label.
        static let rowPadding: CGFloat = 10
        /// A row's corner radius, a Takes row's.
        static let rowRadius: CGFloat = Journal.rowRadius
        /// Added to a row's 13 pt lines, for the mockup's 1.45 leading.
        static let rowLineSpacing: CGFloat = 3
        /// The meta line under a row's text.
        static let rowMeta: SwiftUI.Font = .system(size: 11.5, weight: .regular)
        /// The hover actions' card, at a row's top trailing corner.
        static let actionsInset = EdgeInsets(top: 7, leading: 0, bottom: 0, trailing: 8)
        /// One hover action button.
        static let actionSize: CGFloat = 26
        /// The hover actions' card corner radius.
        static let actionsRadius: CGFloat = 8

        /// A learned word's card padding.
        static let learnedPadding = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        /// A learned word's heard and written sides, drawn on a 12 percent wash of their color.
        static let learnedWashOpacity: Double = 0.12
        /// The wash's corner radius.
        static let learnedWashRadius: CGFloat = 3
        /// The wash's horizontal padding.
        static let learnedWashPadding: CGFloat = 2
        /// The arrow between the two sides.
        static let learnedArrow: SwiftUI.Font = .system(size: 10, weight: .medium)
        /// The line under a learned word.
        static let learnedOrigin: SwiftUI.Font = .system(size: 11.5, weight: .regular)

        /// Above the This week list.
        static let weekTop: CGFloat = 22
        /// A This week line.
        static let weekLabel: SwiftUI.Font = .system(size: 12.5, weight: .regular)
        /// A This week value, in SF Mono.
        static let weekValue: SwiftUI.Font = .system(
            size: 12.5, weight: .medium, design: .monospaced)
        /// A This week line's vertical padding.
        static let weekRowPadding: CGFloat = 6
    }
}

extension Brand.Symbol {
    /// The arrow between a learned word's heard and written sides.
    static let learnedArrow = "arrow.right"
    /// A take that did not land, on its row.
    static let notLanded = "exclamationmark.circle.fill"
    /// Open a take in the Takes page, from its row on Today.
    static let openInTakes = "arrow.up.forward.square"
}
