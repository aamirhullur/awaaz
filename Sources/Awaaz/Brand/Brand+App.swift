import SwiftUI

// ADR 0011 D2
extension Brand.Panel {
    // ADR 0011 D3
    static func shadowOpacity(dark: Bool) -> Double {
        dark ? 0.60 : 0.26
    }
    // ADR 0011 D4
    static func contactShadowOpacity(dark: Bool) -> Double {
        dark ? 0.35 : 0.12
    }
    static let contactShadowRadius: CGFloat = 2
    static let contactShadowOffset: CGFloat = 1
    // ADR 0011 D5
    static func outerEdge(dark: Bool, increasedContrast: Bool) -> Color {
        .black.opacity(
            increasedContrast ? (dark ? 0.8 : 0.4) : (dark ? outerEdgeDark : outerEdgeLight))
    }
    static func innerEdge(dark: Bool, increasedContrast: Bool) -> Color {
        .white.opacity(
            increasedContrast ? (dark ? 0.35 : 0.8) : (dark ? innerEdgeDark : innerEdgeLight))
    }
    // ADR 0011 D6
    static let outerEdgeLight: Double = 0.18
    // ADR 0011 D7
    static let outerEdgeDark: Double = 0.5
    // ADR 0011 D8
    static let innerEdgeLight: Double = 0.5
    // ADR 0011 D9
    static let innerEdgeDark: Double = 0.14

    static let edgeWidth: CGFloat = 1
    static let previewTextMaxSize: CGFloat = 17

    static let lockBadgeSize: CGFloat = 16
    static let lockBadgeGlyphSize: CGFloat = 8
    // ADR 0011 D10
    static let lockBadgeRing: CGFloat = 1.5
    static let lockBadgeOverhang: CGFloat = 8
    static let lockBadgeTrailing: CGFloat = 6
    static let lockBadgeScale: CGFloat = 0.9
}

extension Brand.Motion {
    // ADR 0011 D11
    static let hintReveal: Animation = .easeOut(duration: 0.16).delay(0.2)

    // ADR 0011 D12

    // ADR 0011 D13
    static let stepChange: Animation = .spring(response: 0.32, dampingFraction: 1.0)
    // ADR 0011 D14
    static let fade: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    // ADR 0011 D15
    static let lockBadge: Animation = fade
    // ADR 0011 D16
    static let dayChange: Animation = .spring(response: 0.24, dampingFraction: 1.0)
    static let rowChange: Animation = .spring(response: 0.24, dampingFraction: 1.0)
    static let fixMark: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: fixMarkDuration)
    static let fixMarkDuration: TimeInterval = 0.25
    static let easeOutControlPoints: (Float, Float, Float, Float) = (0.23, 1, 0.32, 1)
}

extension Brand.Motion {
    // ADR 0011 D390
    struct Growth: Equatable {
        let width: Animation
        let height: Animation
        // ADR 0011 D395
        let words: Animation

        static func panel(opening: Bool, reduceMotion: Bool) -> Growth {
            guard !reduceMotion else { return Reduced.panelGrowth }
            return opening ? panelOpen : panelClose
        }
    }

    static let panelOpen = CardOpen.growth
    static let panelClose = CardClose.growth

    struct Move {
        let spring: Spring
        let delay: Double

        var animation: Animation {
            let move = Animation.spring(spring)
            return delay > 0 ? move.delay(delay) : move
        }

        func progress(at elapsed: Double) -> Double {
            min(1, max(0, spring.value(target: 1.0, time: max(0, elapsed - delay))))
        }
    }

    // ADR 0011 D390
    enum CardOpen {
        static let width = Move(spring: Spring(response: 0.23, dampingRatio: 1.0), delay: 0)
        static let height = Move(spring: panelGrowSpring, delay: 0)
        static let growth = Growth(
            width: width.animation, height: height.animation, words: fade.delay(0.1))
    }

    // ADR 0011 D395
    enum CardClose {
        struct Frame {
            let width: Double
            let height: Double
            let words: Double
        }

        static let wait = 0.06
        static let width = Move(spring: Spring(response: 0.20, dampingRatio: 1.0), delay: wait)
        static let height = Move(spring: Spring(response: 0.24, dampingRatio: 1.0), delay: wait)
        static let words = Move(spring: contentOut, delay: 0)
        static let growth = Growth(
            width: width.animation, height: height.animation, words: words.animation)

        static func frame(at elapsed: Double) -> Frame {
            Frame(
                width: width.progress(at: elapsed), height: height.progress(at: elapsed),
                words: 1 - words.progress(at: elapsed))
        }
    }
}

extension Brand.Motion.Reduced {
    static let panelGrowth = Brand.Motion.Growth(
        width: panelGrow, height: panelGrow, words: panelGrow)
    static let stepChange: Animation = .easeInOut(duration: 0.15)
    static let dayChange: Animation = .easeInOut(duration: 0.15)
    static let rowChange: Animation = .easeInOut(duration: 0.15)
}

extension Brand.Symbol {
    static let lock = "lock.fill"
    static let copyRaw = "doc.plaintext"
    static let copied = "checkmark"
    static let add = "plus"
    static let remove = "minus"
    static let previousDay = "chevron.left"
    static let nextDay = "chevron.right"
    static let undoLastTake = "arrow.uturn.backward"
    static let apps = "square.grid.2x2"
    static let privacy = "checkmark.shield"
    static let fix = "pencil"
    static let takeHeadset = "headphones"
    // ADR 0011 D17
    static let takeMicrophone = "mic"
}

extension Brand.Font {
    // ADR 0011 D18
    static let pageTitle: SwiftUI.Font = .system(size: 15, weight: .semibold)
    static let takeText: SwiftUI.Font = .system(size: Size.takeText, weight: .regular)
    static let detailApp: SwiftUI.Font = .system(size: 12, weight: .semibold)
    static let fixPopover: SwiftUI.Font = .system(size: 12, weight: .regular)
    static let fixBar: SwiftUI.Font = .system(size: 12, weight: .medium)
    static let fixBarSymbol: SwiftUI.Font = .system(size: 13, weight: .regular)
    static let monoMeta: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
    static let learnedChip: SwiftUI.Font = .system(size: 10, weight: .medium)
    static let healthCount: SwiftUI.Font = .system(size: 12, weight: .semibold)

    enum Size {
        static let previewText: CGFloat = 15
        static let panelCaption: CGFloat = 11
        static let takeText: CGFloat = 15
    }
}

extension Brand.Font.Leading {
    static let takeText: CGFloat = 22
}

extension Brand {
    nonisolated enum FixBar {
        // ADR 0011 D19
        static let height: CGFloat = 28
        static let leadingPadding: CGFloat = 8
        static let trailingPadding: CGFloat = 10
        static let symbolGap: CGFloat = 6
        // ADR 0011 D20
        static let arrowWidth: CGFloat = 14
        static let arrowHeight: CGFloat = 7
        // ADR 0011 D21
        static let gap: CGFloat = 2
        static let margin: CGFloat = Spacing.sm
        // ADR 0011 D22
        static let arrowInset: CGFloat = height / 2 + arrowWidth / 2
        static let showScale: CGFloat = 0.96
        static let pressedOpacity: Double = 0.6
        static let shadowMargin: CGFloat = Panel.shadowRadius + Panel.shadowOffset
    }

    enum MenuBar {
        static let iconSize: CGFloat = 18
        static let symbolSize: CGFloat = 14
        // ADR 0011 D23
        nonisolated static let takeLineWidth: CGFloat = 210
    }

    enum Window {
        // ADR 0011 D24
        static let mainDefaultSize = CGSize(width: 980, height: 680)
        static let mainMinimumSize = CGSize(width: 760, height: 520)
        static let factSymbolSize: CGFloat = 16
        static let factSymbolColumn: CGFloat = 20
        static let dayArrowSize: CGFloat = 28
        static let disabledArrowOpacity: Double = 0.3
        static let fixPopoverWidth: CGFloat = 300
        static let fixLabelWidth: CGFloat = 58
        // ADR 0011 D25
        static let permissionRowHeight: CGFloat = 48
        static let permissionSymbolSize: CGFloat = 20
        static let downloadBarWidth: CGFloat = 72
        // ADR 0011 D26
        static let downloadPercentWidth: CGFloat = 32
        static let historyRowHeight: CGFloat = 56
        static let emptyMarkSize: CGFloat = 24
        static let playButtonSize: CGFloat = 24
        static let audioTimeSize: CGFloat = 11
        static let chipHeight: CGFloat = 20
        static let chipCountOpacity: Double = 0.7
        static let fingerprintSize = CGSize(width: 34, height: 12)
        static let quietFingerprintOpacity: Double = 0.6
        static let highlightOpacity: Double = 0.14
    }
}
