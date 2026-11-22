import AppKit
import SwiftUI

extension Brand {
    nonisolated enum Today {
        static let pagePadding = EdgeInsets(top: 8, leading: 40, bottom: 40, trailing: 40)
        static let headline: SwiftUI.Font = Journal.title
        static let headlineTracking: CGFloat = Journal.titleTracking
        static let eyebrow: SwiftUI.Font = .system(
            size: 11.5, weight: .regular, design: .monospaced)
        static let figures: SwiftUI.Font = .system(size: 13, weight: .regular)

        static let traceHeight: CGFloat = 48
        static let traceBaseline: CGFloat = 36
        static let traceMargin = EdgeInsets(top: 2, leading: 0, bottom: 26, trailing: 0)
        static let hours: SwiftUI.Font = .system(size: 10.5, weight: .regular, design: .monospaced)
        static let hoursGap: CGFloat = 6
        // ADR 0011 D57
        static let hourLabelHalfWidth: CGFloat = 20
        static let burstMinWidth: CGFloat = 10
        static let burstPointsPerSecond: CGFloat = 2.2
        // ADR 0011 D58
        static let burstMaxWidth: CGFloat = 120
        static let burstMinHeight: CGFloat = 10
        static let burstHeightPerSecond: CGFloat = 0.6
        static let burstMaxHeight: CGFloat = 32
        static let burstHighlightStroke: CGFloat = 2
        static let burstDash: [CGFloat] = [2, 2.5]
        static let burstHitSlop: CGFloat = 4
        static let nowCaretSize = CGSize(width: 2.5, height: 22)
        static let nowCaretGap: CGFloat = 6

        static let sideColumnWidth: CGFloat = 250
        static let columnGap: CGFloat = 32
        static let twoColumnMinWidth: CGFloat = 620
        static let label: SwiftUI.Font = .system(size: 11, weight: .semibold)
        static let labelTracking: CGFloat = 0.66
        static let labelLink: SwiftUI.Font = .system(size: 11, weight: .medium)
        static let labelGap: CGFloat = 8

        static let timeColumnWidth: CGFloat = 60
        // ADR 0011 D59
        static let rowPadding: CGFloat = 10
        static let rowRadius: CGFloat = Journal.rowRadius
        // ADR 0011 D60
        static let rowLineSpacing: CGFloat = 3
        static let rowMeta: SwiftUI.Font = .system(size: 11.5, weight: .regular)
        static let actionsInset = EdgeInsets(top: 7, leading: 0, bottom: 0, trailing: 8)
        static let actionSize: CGFloat = 26
        static let actionsRadius: CGFloat = 8

        static let learnedPadding = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        static let learnedWashOpacity: Double = 0.12
        static let learnedWashRadius: CGFloat = 3
        static let learnedWashPadding: CGFloat = 2
        static let learnedArrow: SwiftUI.Font = .system(size: 10, weight: .medium)
        static let learnedOrigin: SwiftUI.Font = .system(size: 11.5, weight: .regular)

        static let weekTop: CGFloat = 22
        static let weekLabel: SwiftUI.Font = .system(size: 12.5, weight: .regular)
        static let weekValue: SwiftUI.Font = .system(
            size: 12.5, weight: .medium, design: .monospaced)
        static let weekRowPadding: CGFloat = 6
    }
}

extension Brand.Symbol {
    static let learnedArrow = "arrow.right"
    static let notLanded = "exclamationmark.circle.fill"
    static let openInTakes = "arrow.up.forward.square"
}
