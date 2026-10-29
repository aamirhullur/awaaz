import SwiftUI

// The window's shell: the sidebar with the wordmark and the mini
// pill (.side, .brand, .ni, .mini) and the page header every page opens with (.ph, .eyebrow,
// .h1).
extension Brand {
    /// The window's sidebar.
    enum Sidebar {
        /// The sidebar's width, fixed.
        static let width: CGFloat = 206
        /// The sidebar's inset from its edges, under the toolbar.
        static let padding = EdgeInsets(top: 0, leading: 10, bottom: 12, trailing: 10)
        /// The wordmark beside the mark: SF Pro Display at 19 pt semibold.
        static let wordmark: SwiftUI.Font = .system(size: 19, weight: .semibold)
        /// The wordmark's tracking, -3 percent of 19 pt, as the brand sets the name.
        static let wordmarkTracking: CGFloat = -0.57
        /// The mark before the wordmark.
        static let markSize: CGFloat = 20
        /// Between the mark and the word.
        static let markGap: CGFloat = 7
        /// The wordmark's inset: in line with the rows' icons, and room under it.
        static let wordmarkPadding = EdgeInsets(top: 0, leading: 8, bottom: 16, trailing: 8)
        /// DEV after the wordmark in Awaaz Dev: 9.5 pt SF Mono semibold in the slate blue of
        /// the Dev icon's tile, on a capsule of the same blue at a low opacity.
        static let tag: SwiftUI.Font = .system(size: 9.5, weight: .semibold, design: .monospaced)
        static let tagTracking: CGFloat = 0.5
        static let tagPadding = EdgeInsets(top: 2, leading: 5, bottom: 2, trailing: 5)
        static let tagFillOpacity: Double = 0.14
        /// The count beside Today: 11 pt SF Mono, in the missed color.
        static let badge: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
        /// A row's height, the mock's .ni.
        static let rowHeight: CGFloat = 30
        /// Between two rows.
        static let rowGap: CGFloat = 1
        /// A row's side padding.
        static let rowPadding: CGFloat = 9
        /// Between a row's symbol and its title.
        static let rowSymbolGap: CGFloat = 9
        /// The column a row's symbol sits in.
        static let rowSymbolWidth: CGFloat = 16
        /// A row's symbol: 14 pt regular, in textSecondary.
        static let rowSymbol: SwiftUI.Font = .system(size: 14, weight: .regular)
        /// A row's title: 13 pt, medium on the page in front.
        static let rowTitle: SwiftUI.Font = .system(size: 13, weight: .regular)
        /// A row's corner radius.
        static let rowRadius: CGFloat = 7
        /// The bottom list's height: Privacy and Settings.
        static let bottomListHeight: CGFloat = 2 * (rowHeight + rowGap)
    }

    /// The mini pill at the bottom of the sidebar, the pill you see when you speak, small.
    enum MiniPill {
        /// The pill's inset round its content.
        static let padding = EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 12)
        /// Between the trace and the two lines.
        static let gap: CGFloat = 9
        /// The trace's slot; the caret follows it, as in the preview's pill.
        static let traceWidth: CGFloat = 24
        /// Ready or Paused.
        static let title: SwiftUI.Font = .system(size: 12, weight: .medium)
        /// Hold Fn.
        static let hint: SwiftUI.Font = .system(size: 10.5, weight: .regular)
        /// Space above the pill, under the bottom rows.
        static let top: CGFloat = 10
        /// The well colored ring round the pill's hairline.
        static let ringWidth: CGFloat = 3
        /// The pill's hairline.
        static let edgeWidth: CGFloat = 0.5
        /// The soft shadow under the pill.
        static let shadowRadius: CGFloat = 12
        /// The shadow's drop.
        static let shadowOffset: CGFloat = 4
        /// The shadow's opacity, black.
        static let shadowOpacity: Double = 0.06
        /// The pill's scale while pressed; none under Reduce Motion.
        static let pressedScale: CGFloat = 0.98
        /// The press, ease-out over 120 ms.
        static let press: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
        /// The levels a ready pill shows: quiet, a short burst, quiet into the caret.
        static let readyLevels: [Double] = [
            0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.3, 0.75, 0.2, 0.9, 0.35, 0.6, 0.15, 0.17, 0.17,
            0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17,
        ]
    }

    /// The header every page of the window opens with: the title, an optional line under it,
    /// and the page's actions at the trailing end.
    enum PageHeader {
        /// The title, SF Pro Display at 26 pt semibold, tight like the wordmark.
        static let title: SwiftUI.Font = Today.headline
        /// The title's tracking, -2.5 percent of 26 pt.
        static let titleTracking: CGFloat = Today.headlineTracking
        /// The line under the title.
        static let subtitle: SwiftUI.Font = Today.figures
        /// Between the title and the line under it.
        static let subtitleGap: CGFloat = Journal.subtitleGap
        /// Between the title block and the actions, and between two actions.
        static let actionsGap: CGFloat = Spacing.sm
        /// Under the header, before the page's content.
        static let bottom: CGFloat = 22
        /// Above the header, under the window's toolbar.
        static let top: CGFloat = Spacing.sm
    }
}

extension Brand.Window {
    /// What a plain List keeps clear at its sides on its own, taken off its rows' inset.
    static let listMargin: CGFloat = 8
    /// A page's margin from the sidebar's hairline and the window's right edge, the mock's
    /// 40 pt, which the header and the page's content share.
    static let pageMargin: CGFloat = 40
    /// How far the Apps page's profile list insets its rows, so the list moves left by as much
    /// and its rows line up with the header.
    static let profileListInset: CGFloat = 10
}

extension Brand.Symbol {
    /// The Today page in the window's sidebar: the sun on the horizon.
    static let today = "sun.horizon"
    /// The Keys tab of Settings.
    static let settingsKeys = "keyboard"
}
