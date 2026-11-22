import SwiftUI

extension Brand {
    nonisolated enum Journal {
        static let timeColumnWidth: CGFloat = 74
        static let columnGap: CGFloat = 14
        // ADR 0011 D37
        static let rowPadding: CGFloat = 14
        static let rowVerticalPadding: CGFloat = 12
        static let rowRadius: CGFloat = Radius.md
        // ADR 0011 D38
        static let actionsGutter: CGFloat = 84
        // ADR 0011 D39
        static let textLineSpacing: CGFloat = 4
        // ADR 0011 D40
        static let textInset: CGFloat = 2
        static let title: SwiftUI.Font = .system(size: 26, weight: .semibold)
        static let titleTracking: CGFloat = -0.65
        static let subtitleGap: CGFloat = 6
        static let headerBottom: CGFloat = 16
        static let searchWidth: CGFloat = 210
        static let searchNarrowWidth: CGFloat = 150
        static let dayHeading: SwiftUI.Font = .system(size: 13, weight: .semibold)
        static let heardPadding = EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        static let heardRadius: CGFloat = 8
        static let playSize: CGFloat = 28
        static let playGlyph: CGFloat = 10
        static let waveformHeight: CGFloat = 20
        static let playheadWidth: CGFloat = 1.5
        static let chevron: SwiftUI.Font = .system(size: 9, weight: .semibold)
        static let partGap: CGFloat = 14
        static let time: SwiftUI.Font = Today.eyebrow
        static let meta: SwiftUI.Font = Today.rowMeta
        static let quiet: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
        // ADR 0011 D41
        static let quietHeight: CGFloat = 22
        static let quietDash: [CGFloat] = [3, 3]
        static let cardShadowOffset: CGFloat = 2
        static let selectionBarRadius: CGFloat = 12
        static let selectionBarBottom: CGFloat = 18
        static let selectionBarShadowRadius: CGFloat = 22
        // ADR 0011 D42
        static let selectionBarShadowOpacity: Double = 0.4
    }
}

extension Brand.Symbol {
    static let filterChevron = "chevron.down"
    static let fixAWord = "pencil"
}
