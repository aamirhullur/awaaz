import SwiftUI

extension Brand {
    nonisolated enum Meetings {
        static let previewLines = 2
        // ADR 0011 D423
        static let rowTitle: SwiftUI.Font = .system(size: 15, weight: .medium)
        static let rowLine: SwiftUI.Font = .system(size: 13)
        static let liveDot: CGFloat = 6
        static let liveLabel: SwiftUI.Font = .system(size: 10.5, weight: .medium)
        static let speaker: SwiftUI.Font = .system(size: 12, weight: .semibold)
        static let turnPadding: CGFloat = 9
        static let titleNarrowestScale: CGFloat = 0.7
        static let emptyBodyWidth: CGFloat = 400
        static let foundOpacity: Double = 0.22
        // ADR 0011 D371
        static let followSlack: CGFloat = 24
        static let renameWidth: CGFloat = 260
        static let nameWash: CGFloat = 4
        static let nameWashRadius: CGFloat = 4
        static let nameReach: CGFloat = 4
        // ADR 0011 D402
        static let suggestionWidth: CGFloat = 160
    }
}

extension Brand.Symbol {
    static let meetings = "person.2"
}
