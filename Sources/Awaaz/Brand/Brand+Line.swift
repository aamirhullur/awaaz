import SwiftUI

extension Brand {
    // ADR 0011 D403
    nonisolated enum Line {
        static let dayHeight: CGFloat = 172
        static let dayRow: CGFloat = 148
        static let weekRow: CGFloat = 42
        static let weekTop: CGFloat = 6
        static let weekBottom: CGFloat = 34
        static let laneTop: CGFloat = 24
        static let laneGap: CGFloat = 36
        static let laneBottom: CGFloat = 26
        static let mostLanes = 6
        static let hoursBottom: CGFloat = 14
        static let base: CGFloat = 0.6
        static let rowFade: CGFloat = 12

        static let margin: CGFloat = 40
        static let weekGutter: CGFloat = 86
        static let laneGutter: CGFloat = 116
        static let laneLabelHeight: CGFloat = 24
        static let lanesFrom = 0.6

        static let stroke: CGFloat = 1.9
        static let laneStroke: CGFloat = 1.8
        static let farStroke: CGFloat = 1.4
        static let litStroke: CGFloat = 2.4
        static let quietStroke: CGFloat = 1.5
        static let dayWave: CGFloat = 19
        static let weekWave: CGFloat = 7
        static let laneWave: CGFloat = 12
        static let dayCallWave: CGFloat = 10
        static let weekCallWave: CGFloat = 4.4
        static let litGrowth: CGFloat = 1.3
        static let waveStep: CGFloat = 0.8
        static let waveEdge: CGFloat = 8
        static let callTightness: CGFloat = 1.3

        static let talkLeast: CGFloat = 6
        static let talkPerSecond: CGFloat = 0.9
        static let talkMost: CGFloat = 32
        static let weekTalkScale: CGFloat = 0.66
        static let touchGap: CGFloat = 2
        static let quietGap: CGFloat = 1.5

        static let callHeight: CGFloat = 64
        static let weekCallHeight: CGFloat = 26
        static let callRadius: CGFloat = 8
        static let callInset: CGFloat = 5
        static let callLane: CGFloat = 0.22
        static let titleGap: CGFloat = 8
        static let titleLeast: CGFloat = 40
        static let titleRoom: CGFloat = 120
        static let eventDash: [CGFloat] = [3, 3.5]

        static let caretWidth: CGFloat = 2.5
        static let caretHeight: CGFloat = 48
        static let weekCaretHeight: CGFloat = 24
        static let caretGap: CGFloat = 7
        static let missedDot: CGFloat = 6
        static let missedDotRise: CGFloat = 28
        static let hitDot: CGFloat = 7
        static let hitHalo: CGFloat = 18
        static let dimmed: Double = 0.34
        static let hourLabelLeast: CGFloat = 62
        static let hitSlop: CGFloat = 9

        static let hours: SwiftUI.Font = Today.hours
        static let title: SwiftUI.Font = .system(size: 11.5, weight: .medium)
        static let dayName: SwiftUI.Font = .system(size: 13, weight: .regular)
        static let dayNumber: SwiftUI.Font = .system(
            size: 11.5, weight: .regular, design: .monospaced)
        static let laneName: SwiftUI.Font = .system(size: 12.5, weight: .medium)

        static let crumb: SwiftUI.Font = .system(size: 13, weight: .regular)
        static let crumbHere: SwiftUI.Font = .system(size: 13, weight: .semibold)
        static let crumbPadding = EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
        static let crumbRadius: CGFloat = 6
        static let crumbArrow: SwiftUI.Font = .system(size: 9, weight: .semibold)

        static let headTop: CGFloat = 26
        static let headBottom: CGFloat = 20
        static let lead: SwiftUI.Font = .system(size: 13.5, weight: .regular)
        static let leadStrong: SwiftUI.Font = .system(size: 13.5, weight: .medium)
        static let leadGap: CGFloat = 4
        static let sideWidth: CGFloat = 270
        static let columnGap: CGFloat = 40
        static let twoColumnLeast: CGFloat = 820
        static let pageBottom: CGFloat = 100
        static let timeWidth: CGFloat = 68
        static let callTitle: SwiftUI.Font = .system(size: 17, weight: .semibold)
        static let callTitleTracking: CGFloat = -0.2
        static let kind: SwiftUI.Font = .system(size: 12, weight: .regular)
        static let kindWidth: CGFloat = 72
        static let picked: SwiftUI.Font = .system(size: 14, weight: .regular)
        static let tick: CGFloat = 16
        static let tickStroke: CGFloat = 1.5
        static let tickDrop: CGFloat = 3
        static let tickMark: SwiftUI.Font = .system(size: 8, weight: .bold)

        static let askHeight: CGFloat = 36
        static let askWidth: CGFloat = 400
        static let askBottom: CGFloat = 18
        static let askFont: SwiftUI.Font = .system(size: 14, weight: .medium)
        static let askMark: CGFloat = 20

        static let askShadowOpacity: Double = 0.14
        static let askShadowRadius: CGFloat = 14
        static let askShadowOffset: CGFloat = 5
        static let askFade: CGFloat = 96
        static let askCover: CGFloat = 0.45

        static let tipWidth: CGFloat = 340
        static let tipLines = 3
        static let tipGap: CGFloat = 6
        static let tipEdge: CGFloat = 12
        static let tipRadius: CGFloat = 9
        static let tipText: SwiftUI.Font = .system(size: 12.5, weight: .regular)

        static let entryGap: CGFloat = 26
        static let sayGap: CGFloat = 7
        static let saySlop: CGFloat = 6
        static let sideHeading: SwiftUI.Font = .system(size: 13, weight: .semibold)
        static let sideGap: CGFloat = 14
        static let sideText: SwiftUI.Font = .system(size: 13.5, weight: .regular)
        static let sideSection: CGFloat = 24
        static let chipPadding = EdgeInsets(top: 3, leading: 9, bottom: 3, trailing: 9)
        // ADR 0011 D410
        static let mostFound = 100
        static let findPause: Duration = .milliseconds(120)
        static let landing: TimeInterval = 3
        static let titleCrumb = 42
        static let titleCrumbNarrow = 22
        static let wideLeast: CGFloat = 980

        static let zoomIn: CGFloat = 1.18
        static let zoomOut: CGFloat = 0.85
        // ADR 0011 D404
        static let zoom: Animation = .spring(response: 0.42, dampingFraction: 1.0)
        static let gather = 20.0 * 60
        static let soon: TimeInterval = 3 * 60 * 60
    }
}

extension Brand.Symbol {
    static let crumb = "chevron.right"
    static let ticked = "checkmark"
}
