import AppKit
import SwiftUI

extension Brand {
    // ADR 0011 D376
    enum Meeting {
        static let capsuleHeight: CGFloat = 20
        static let itemPadding: CGFloat = 6
        static let itemGap: CGFloat = 5
        static let devGap: CGFloat = 4
        static let ink = Color.appearance(light: Color.srgb(0x1D1D1F), dark: Color.srgb(0xF2F2F4))
        static let reverseInk = Color.appearance(
            light: Color.srgb(0xFFFFFF), dark: Color.srgb(0x1C1C1E))
        static let dimmed: Double = 0.6
        static let highlight = Color.appearance(
            light: Color.srgb(0x000000, alpha: 0.11), dark: Color.srgb(0xFFFFFF, alpha: 0.18))
        static let highlightHeight: CGFloat = 22
        static let ring = (highlightHeight - capsuleHeight) / 2
        static let minutes: SwiftUI.Font = .system(size: 13, weight: .medium).monospacedDigit()
        static let dev: SwiftUI.Font = .system(size: 11, weight: .medium)

        static let width: CGFloat = 324
        static let radius: CGFloat = 12
        static let continuousReach: CGFloat = 1.53
        // ADR 0011 D381
        static let base: Double = 0.9
        static let padding: CGFloat = 12
        static let paddingVertical: CGFloat = 10
        static let headerGap: CGFloat = 7
        static let sectionGap: CGFloat = 9
        static let rowGap: CGFloat = 7
        // ADR 0011 D397
        static let speakerWidth: CGFloat = 62
        static let speakerGap: CGFloat = 6
        static let people: SwiftUI.Font = .system(size: 11.5)
        static let peopleGap: CGFloat = 3
        static let peopleShown = 8
        static let flagGap: CGFloat = 6
        static let appIconSize: CGFloat = 16
        static let linesHeight: CGFloat = 120
        static let linesEnd: CGFloat = 4
        // ADR 0011 D396
        static let unheardHeight: CGFloat = 34
        static let unheardInset: CGFloat = 4
        static let unheardRadius: CGFloat = 7
        static let unheardGlyph: SwiftUI.Font = .system(size: 13, weight: .medium)
        static let unheardSection = 0.5 + sectionGap + unheardHeight + sectionGap - 1
        // ADR 0011 D384
        static let edgeFade: CGFloat = 18
        static let latestSize: CGFloat = 26
        static let latestInset: CGFloat = 8
        static let latestShadowOpacity: Double = 0.14
        static let latestShadowRadius: CGFloat = 3
        static let latestGlyph: SwiftUI.Font = .system(size: 11, weight: .bold)
        static let latestClear: CGFloat = 8
        static let latestFade: Animation = .easeOut(duration: 0.1)
        static let fadeRamp: [(at: CGFloat, ink: Double)] = [
            (0, 0), (0.25, 0.16), (0.5, 0.5), (0.75, 0.84), (1, 1),
        ]
        nonisolated static let jumpSeconds = 0.3
        static let rowRise: CGFloat = 6
        nonisolated static let rowSeconds = 0.16
        static let rowMove: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: rowSeconds)
        static let title: SwiftUI.Font = .system(size: 13, weight: .semibold)
        static let state: SwiftUI.Font = .system(size: 13, weight: .medium).monospacedDigit()
        static let line: SwiftUI.Font = .system(size: 12.5)
        static let lineSpacing: CGFloat = 2
        static let speaker: SwiftUI.Font = .system(size: 11.5, weight: .medium)
        static let divider: SwiftUI.Font = .system(size: 11)
        static let keycap: SwiftUI.Font = .system(size: 9, weight: .semibold)
        static let keycapSize: CGFloat = 15
        static let keycapRadius: CGFloat = 4
        static let keycapGap: CGFloat = 2
        static let more: SwiftUI.Font = .system(size: 13, weight: .regular)

        static let tagRadius: CGFloat = 9
        static let tagHeight: CGFloat = 28
        static let tagPadding: CGFloat = 10
        static let tagGap: CGFloat = 6
        static let tag: SwiftUI.Font = .system(size: 12.5, weight: .medium)

        // ADR 0011 D386
        static let cardWidth: CGFloat = 336
        static let cardPaddingBottom: CGFloat = 11
        static let cardGap: CGFloat = 10
        static let cardTextGap: CGFloat = 2
        static let cardButtonGap: CGFloat = 8
        static let checkSize: CGFloat = 16
        static let cardDetail: SwiftUI.Font = .system(size: 12)
        static let savedHold: Duration = .seconds(8)
        // ADR 0011 D387
        static let askWidth: CGFloat = 432
        static let askIconSize: CGFloat = 32
        static let askRowGap: CGFloat = 10
        static let askHold: Duration = .seconds(15)
        static let askIconRadius: CGFloat = 8
        static let askFallbackGlyph: SwiftUI.Font = .system(size: 15, weight: .medium)
        static let askCheckSize: CGFloat = 14
        static let askCheckRadius: CGFloat = 4
        static let askCheckGap: CGFloat = 6
        static let askCheckEdge: CGFloat = 1.5
        static let askCheckMark: SwiftUI.Font = .system(size: 9, weight: .bold)

        static let hangGap: CGFloat = 6
        static let screenMargin: CGFloat = 8
        // ADR 0011 D377
        static let dropRise: CGFloat = 6
        static let liftRise: CGFloat = 8
        static let dropSeconds = 0.24
        static let fadeInSeconds = 0.12
        static let fadeOutSeconds = 0.11
        static let reducedSeconds = 0.15
        static let settle = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        // ADR 0011 D384
        nonisolated static let settleCurve = UnitCurve.bezier(
            startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
        // ADR 0011 D385
        static let turn = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)

        static func timing(_ curve: WindowMotion.Curve) -> CAMediaTimingFunction {
            switch curve {
            case .settle: settle
            case .turn: turn
            }
        }
    }
}

extension Brand.Symbol {
    static let meetingMark = "flag.fill"
    static let meetingMarkButton = "flag"
    static let meetingMenu = "ellipsis.circle"
    static let meetingLatest = "arrow.down"
    static let meetingFallbackApp = "phone.fill"
    static let meetingUnheard = "speaker.slash.fill"
    static let meetingOpenSettings = "arrow.up.forward"
    static let callService = "globe"
    static let meetingSaved = "checkmark.circle.fill"
}
