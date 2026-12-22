import SwiftUI

// ADR 0017 D62
extension Brand {
    nonisolated enum CalendarCard {
        static let nextRadius: CGFloat = 8
        static let nextVerticalPadding: CGFloat = 11
        static let nextMinHeight: CGFloat = 78
        static let nextLine: CGFloat = 18
        static let title: SwiftUI.Font = .system(size: 15, weight: .semibold)
        static let account: SwiftUI.Font = .system(size: 11, weight: .semibold)
        static let small: SwiftUI.Font = .system(size: 11, weight: .regular)
        static let accountTop: CGFloat = 9
        static let square: CGFloat = 9
        static let squareRadius: CGFloat = 3
        static let squareGap: CGFloat = 9
        static let sourceGap: CGFloat = 6
        static let sourceWidth: CGFloat = 110
        static let rowHeight: CGFloat = 32
        static let shownRows = 8
        static let shownHeight: CGFloat = 265
        static let searchedRows = 12
        static let noteBottom: CGFloat = 11
        static let offName: Double = 0.6
        static let offSquare: Double = 0.3
        static let switched: Animation = .easeInOut(duration: 0.18)
        static let arrowColumn: CGFloat = 26
        // ADR 0017 D67
        static let afterShare: CGFloat = 1.35
        static let stepNumber: CGFloat = 20
        static let stepGap: CGFloat = 10
        static let stepPadding: CGFloat = 7
        static let stepDone: Animation = .easeInOut(duration: 0.2)
    }

    // ADR 0017 D64
    nonisolated enum Arrival {
        static let rise: CGFloat = 6
        static let lead: Double = 0.06
        static let stagger: Double = 0.04
        static let washFade: Animation = .easeOut(duration: 1.6).delay(0.2)

        static func row(_ index: Int) -> Animation {
            .timingCurve(0.23, 1, 0.32, 1, duration: 0.24).delay(lead + Double(index) * stagger)
        }
    }

    // ADR 0017 D64
    nonisolated enum WaitingWave {
        static let bars = 4
        static let barWidth: CGFloat = 2
        static let height: CGFloat = 12
        static let gap: CGFloat = 3
        static let rest: Double = 0.25
        static let period: Double = 1.1
        static let lag: Double = 0.12
        static let peak: Double = 0.3

        static func scale(of bar: Int, at time: Double) -> Double {
            let cycle = (time - Double(bar) * lag) / period
            let part = (cycle - cycle.rounded(.down)) / peak
            guard part < 2 else { return rest }
            let rise = UnitCurve.easeInOut.value(at: part < 1 ? part : 2 - part)
            return rest + (1 - rest) * rise
        }
    }
}

extension Brand.Symbol {
    static let becomes = "arrow.right"
}
