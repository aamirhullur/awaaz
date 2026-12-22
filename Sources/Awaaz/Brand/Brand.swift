import AppKit
import SwiftUI

public enum Brand {

    public enum Color {
        public static let background = dynamic(light: 0xF4F2EE, dark: 0x1B1A18)
        public static let surface = dynamic(light: 0xFBFAF8, dark: 0x232220)
        public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x2D2B28)
        public static let textPrimary = dynamic(light: 0x1C1B18, dark: 0xF1EFEA)
        public static let textSecondary = dynamic(light: 0x5B5852, dark: 0xB1ADA5)
        public static let textTertiary = dynamic(light: 0x6F6A62, dark: 0x97928A)
        public static let volatileText = dynamic(light: 0x75706A, dark: 0x9A958D)
        // ADR 0011 D61
        public static let accent = dynamic(light: 0xAC4E1A, dark: 0xE39A55)
        public static let listening = dynamic(light: 0xCF701A, dark: 0xF0A94A)
        public static let writing = dynamic(light: 0x3F6BA8, dark: 0x8DB0E8)
        public static let success = dynamic(light: 0x26784A, dark: 0x63C58C)
        public static let danger = dynamic(light: 0xC33D34, dark: 0xEA6F66)
        public static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x1B1A18)
        public static let separator = dynamic(light: 0xD9D6D0, dark: 0x3A3835)
        public static let well = dynamic(light: 0xF2EFEA, dark: 0x2A2826)

        private static func dynamic(light: UInt32, dark: UInt32) -> SwiftUI.Color {
            appearance(light: srgb(light), dark: srgb(dark))
        }

        // ADR 0011 D62
        nonisolated static func appearance(light: NSColor, dark: NSColor) -> SwiftUI.Color {
            SwiftUI.Color(
                nsColor: NSColor(name: nil) { appearance in
                    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                })
        }

        nonisolated static func srgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
        }
    }

    public enum Font {
        public static let previewText: SwiftUI.Font = .system(size: 15, weight: .regular)
        public static let panelCaption: SwiftUI.Font = .system(size: 11, weight: .medium)
        public static let panelHint: SwiftUI.Font = .system(size: 11, weight: .regular)
        public static let menu: SwiftUI.Font = .system(size: 13, weight: .regular)
        public static let settingsBody: SwiftUI.Font = .system(size: 13, weight: .regular)
        public static let settingsEmphasis: SwiftUI.Font = .system(size: 13, weight: .medium)
        public static let settingsSection: SwiftUI.Font = .system(size: 13, weight: .semibold)
        public static let historyRow: SwiftUI.Font = .system(size: 13, weight: .regular)
        public static let historyMeta: SwiftUI.Font = .system(size: 11, weight: .regular)
        public static let title: SwiftUI.Font = .system(size: 20, weight: .semibold)
        public static let emptyTitle: SwiftUI.Font = .system(size: 15, weight: .semibold)
        public static let mono: SwiftUI.Font = .system(
            size: 12, weight: .regular, design: .monospaced)
        public static let wordmark: SwiftUI.Font = .system(
            size: 28, weight: .semibold, design: .default)

        public enum Tracking {
            public static let previewText: CGFloat = 0
            public static let panelCaption: CGFloat = 0.2
            public static let historyMeta: CGFloat = 0.1
            public static let title: CGFloat = -0.2
            public static let wordmark: CGFloat = -0.84
        }

        public enum Leading {
            public static let previewText: CGFloat = 20
            public static let panelCaption: CGFloat = 14
            public static let settingsBody: CGFloat = 16
            public static let historyRow: CGFloat = 17
            public static let title: CGFloat = 24
            public static let mono: CGFloat = 16
        }
    }

    // ADR 0011 D63
    public nonisolated enum Spacing {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 12
        public static let lg: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
        public static let xxxl: CGFloat = 40
    }

    // ADR 0011 D64
    public nonisolated enum Radius {
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 6
        public static let md: CGFloat = 10
        public static let lg: CGFloat = 16
        public static let pill: CGFloat = 999
    }

    public nonisolated enum Motion {
        public struct WordMotion: Sendable, Equatable {
            public let curve: UnitCurve
            // ADR 0011 D65
            public let duration: Double
            // ADR 0011 D66
            public let stagger: Double

            public func progress(elapsed: Double) -> Double {
                guard elapsed > 0 else { return 0 }
                guard elapsed < duration else { return 1 }
                return curve.value(at: elapsed / duration)
            }
        }

        // ADR 0011 D67
        public static let panelShow: Animation = .spring(response: 0.32, dampingFraction: 1.0)
        public static let panelHide: Animation = .spring(response: 0.24, dampingFraction: 1.0)
        // ADR 0011 D68
        public static let panelGrow: Animation = .spring(response: 0.28, dampingFraction: 1.0)
        public static let stateSwap: Animation = .spring(stateSwapSpring)
        public static let stateSwapSpring = Spring(response: 0.22, dampingRatio: 1.0)
        // ADR 0011 D69
        public static let rowSwap = RowSwap(
            removal: .eased(.easeOut, duration: 0.09), insertion: .spring(stateSwapSpring),
            insertionDelay: 0.06, rise: Brand.Spacing.xs, blur: 2)
        // ADR 0011 D70
        public static let trace: Animation = .linear(duration: 0.08)
        // ADR 0011 D71
        public static let traceLevel = Spring(response: 0.10, dampingRatio: 0.90)
        // ADR 0011 D72
        public static let textFirm = WordMotion(curve: .easeOut, duration: 0.12, stagger: 0.018)
        // ADR 0011 D73
        public static let textArrive = WordMotion(curve: .easeOut, duration: 0.14, stagger: 0.02)
        // ADR 0011 D74
        public static let textSettleOut = WordMotion(
            curve: .easeInOut, duration: 0.15, stagger: 0.022)
        // ADR 0011 D75
        public static let textSettleIn = WordMotion(
            curve: .easeInOut, duration: 0.15, stagger: 0.028)
        // ADR 0011 D76
        public static let dispatch = Spring(response: 0.24, dampingRatio: 1.0)
        // ADR 0011 D391
        public static let contentOut = Spring(response: 0.09, dampingRatio: 1.0)
        // ADR 0011 D77
        public static let standAside: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
        public static let dragSettle: Animation = .spring(response: 0.30, dampingFraction: 1.0)
        public static let permissionGranted: Animation = .spring(
            response: 0.30, dampingFraction: 1.0)
        // ADR 0011 D78
        public static let caretBlink: Animation = .linear(duration: 0.5)

        // ADR 0011 D79
        public enum Reduced {
            public static let panelShow: Animation = .easeInOut(duration: 0.15)
            public static let panelHide: Animation = .easeInOut(duration: 0.15)
            // ADR 0011 D80
            public static let panelGrow: Animation = .easeInOut(duration: 0.12)
            public static let stateSwap: Animation = .easeInOut(duration: 0.15)
            public static let rowSwap = RowSwap(
                removal: .eased(.easeOut, duration: 0.09),
                insertion: .eased(.easeInOut, duration: 0.15), insertionDelay: 0.06, rise: 0,
                blur: 0)
            // ADR 0011 D81
            public static let trace: Animation = .linear(duration: 0.08)
            public static let textFirm = WordMotion(curve: .easeInOut, duration: 0.15, stagger: 0)
            public static let textArrive = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            public static let textSettleOut = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            public static let textSettleIn = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            public static let dispatch: Animation = .easeInOut(duration: 0.15)
            public static let dragSettle: Animation = .easeInOut(duration: 0.15)
            public static let permissionGranted: Animation = .easeInOut(duration: 0.15)
            // ADR 0011 D82
            public static let caretBlink: Animation? = nil
        }

        public static func rowTransition(reduceMotion: Bool) -> AnyTransition {
            (reduceMotion ? Reduced.rowSwap : rowSwap).transition
        }

        // ADR 0011 D414
        public static var pageTransition: AnyTransition {
            .asymmetric(insertion: .opacity.animation(stateSwap), removal: .identity)
        }

        public static func animation(
            _ standard: Animation, _ reduced: Animation, reduceMotion: Bool
        ) -> Animation {
            reduceMotion ? reduced : standard
        }
    }

    public nonisolated enum Timing {
        // ADR 0011 D83
        public static let armedShowDelay: Duration = .milliseconds(150)
        public static let insertedHold: Duration = .milliseconds(420)
        // ADR 0011 D392
        public static let dispatchHold: Duration = .milliseconds(350)
        // ADR 0011 D391
        public static let dispatchLead: Duration = .milliseconds(70)
        public static let dispatch: Duration = .milliseconds(240)
        public static let clipboardHold: Duration = .milliseconds(2500)
        public static let errorHold: Duration = .milliseconds(3000)
        public static let nothingHeardHold: Duration = .milliseconds(600)
        // ADR 0011 D84
        public static let copiedHold: Duration = .milliseconds(1000)
        // ADR 0011 D85
        public static let caretBlink: Duration = .milliseconds(500)
        public static let meterBucket: Duration = .milliseconds(80)
    }

    public nonisolated enum Panel {
        // ADR 0011 D86
        public static let asideOpacity: Double = 0.18
        // ADR 0011 D87
        public static let carryActionsWidth: CGFloat = 94
        public static let carryDoneSlop: CGFloat = 4
        public static let carryRingWidth: CGFloat = 2
        public static let carryRingRadius: CGFloat = 6
        public static let cardWidth: CGFloat = 480
        // ADR 0011 D88
        public static let pillHeight: CGFloat = 32
        public static let paddingHorizontal: CGFloat = 14
        public static let textTop: CGFloat = 12
        // ADR 0011 D89
        public static let captionRowHeight: CGFloat = 32
        public static let indicatorGap: CGFloat = 6
        public static let maxVisibleLines: Int = 5
        public static let hintMaxWidthFraction: CGFloat = 0.55
        public static let bottomInset: CGFloat = 24
        public static let edgeMargin: CGFloat = 8
        public static let screenMargin: CGFloat = 32
        // ADR 0011 D90
        public static let cornerRadius: CGFloat = Radius.lg
        public static let shadowRadius: CGFloat = 24
        public static let shadowOffset: CGFloat = 8
        public static let showScale: CGFloat = 0.96
        public static let showBlur: CGFloat = 6
        public static let dispatchScale: CGFloat = 0.12
        public static let traceHeight: CGFloat = 12
        public static let traceSlotMinWidth: CGFloat = 4
        // ADR 0011 D91
        public static let traceSlotMaxWidth: CGFloat = 40
        public static let traceStroke: CGFloat = 1.5
        public static let traceBuckets: Int = 40
        public static let traceMinPointHeight: CGFloat = 2
        public static let traceFloorDecibels: Float = -50
        public static let traceCeilingDecibels: Float = -10
        public static let caretGap: CGFloat = 3
        public static let caretWidth: CGFloat = 2
        public static let caretRadius: CGFloat = 1
        public static let indicatorSymbolSize: CGFloat = 14

        // ADR 0011 D92
        public static func tracePoint(rms: Float) -> Double {
            let decibels = 20 * log10(max(rms, 1e-6))
            let unit = min(
                max(
                    (decibels - traceFloorDecibels) / (traceCeilingDecibels - traceFloorDecibels),
                    0), 1)
            let height = traceMinPointHeight + (traceHeight - traceMinPointHeight) * CGFloat(unit)
            return Double(height / traceHeight)
        }
    }

    public enum Symbol {
        public static let menuBarIdle = "menubar"
        public static let menuBarListening = "menubar-listening"
        public static let menuBarWriting = "menubar-writing"
        public static let menuBarPaused = "menubar-paused"
        public static let menuBarError = "exclamationmark.triangle"
        public static let menuBarAttention = "exclamationmark.circle"
        public static let microphone = "mic.fill"
        public static let microphonePaused = "mic.slash"
        public static let accessibility = "accessibility"
        public static let speechAssets = "waveform"
        public static let englishModel = "arrow.down.circle"
        public static let writing = "ellipsis"
        public static let granted = "checkmark.circle.fill"
        public static let clipboard = "doc.on.clipboard.fill"
        public static let error = "exclamationmark.triangle.fill"
        public static let history = "clock"
        public static let settingsGeneral = "gearshape"
        public static let settingsMicrophone = "mic"
        public static let settingsModels = "cpu"
        public static let settingsHistory = "clock"
        public static let settingsVocabulary = "character.book.closed"
        public static let copy = "doc.on.doc"
        public static let play = "play.fill"
        public static let pause = "pause.fill"
        // ADR 0011 D398
        public static let record = "record.circle"
        public static let stopRecording = "stop.circle"
        public static let export = "square.and.arrow.up"
        public static let delete = "trash"
        public static let search = "magnifyingglass"
        public static let rawMode = "text.quote"
        public static let rewriteMode = "arrow.triangle.2.circlepath"
        public static let resetPreview = "rectangle.bottomthird.inset.filled"
    }
}
