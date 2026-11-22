import SwiftUI

extension Brand {
    enum Sidebar {
        static let width: CGFloat = 206
        static let padding = EdgeInsets(top: 0, leading: 10, bottom: 12, trailing: 10)
        static let wordmark: SwiftUI.Font = .system(size: 19, weight: .semibold)
        static let wordmarkTracking: CGFloat = -0.57
        static let markSize: CGFloat = 20
        static let markGap: CGFloat = 7
        // ADR 0011 D52
        static let wordmarkPadding = EdgeInsets(top: 0, leading: 8, bottom: 16, trailing: 8)
        // ADR 0011 D53
        static let tag: SwiftUI.Font = .system(size: 9.5, weight: .semibold, design: .monospaced)
        static let tagTracking: CGFloat = 0.5
        static let tagPadding = EdgeInsets(top: 2, leading: 5, bottom: 2, trailing: 5)
        static let tagFillOpacity: Double = 0.14
        static let badge: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
        static let rowHeight: CGFloat = 30
        static let rowGap: CGFloat = 1
        static let rowPadding: CGFloat = 9
        static let rowSymbolGap: CGFloat = 9
        static let rowSymbolWidth: CGFloat = 16
        static let rowSymbol: SwiftUI.Font = .system(size: 14, weight: .regular)
        static let rowTitle: SwiftUI.Font = .system(size: 13, weight: .regular)
        static let rowRadius: CGFloat = 7
        static let bottomListHeight: CGFloat = 2 * (rowHeight + rowGap)
    }

    enum MiniPill {
        static let padding = EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 12)
        static let gap: CGFloat = 9
        static let traceWidth: CGFloat = 24
        static let title: SwiftUI.Font = .system(size: 12, weight: .medium)
        static let hint: SwiftUI.Font = .system(size: 10.5, weight: .regular)
        static let top: CGFloat = 10
        static let ringWidth: CGFloat = 3
        static let edgeWidth: CGFloat = 0.5
        static let shadowRadius: CGFloat = 12
        static let shadowOffset: CGFloat = 4
        static let shadowOpacity: Double = 0.06
        // ADR 0011 D54
        static let pressedScale: CGFloat = 0.98
        static let press: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
        static let readyLevels: [Double] = [
            0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.3, 0.75, 0.2, 0.9, 0.35, 0.6, 0.15, 0.17, 0.17,
            0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17, 0.17,
        ]
    }

    enum PageHeader {
        static let title: SwiftUI.Font = Today.headline
        static let titleTracking: CGFloat = Today.headlineTracking
        static let subtitle: SwiftUI.Font = Today.figures
        static let subtitleGap: CGFloat = Journal.subtitleGap
        static let actionsGap: CGFloat = Spacing.sm
        static let bottom: CGFloat = 22
        static let top: CGFloat = Spacing.sm
    }
}

extension Brand.Window {
    // ADR 0011 D55
    static let listMargin: CGFloat = 8
    static let pageMargin: CGFloat = 40
    // ADR 0011 D56
    static let profileListInset: CGFloat = 10
}

extension Brand.Symbol {
    static let today = "sun.horizon"
    static let settingsKeys = "keyboard"
}
