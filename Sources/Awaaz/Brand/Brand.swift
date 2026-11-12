import AppKit
import SwiftUI

/// Design tokens for awaaz: every color, type size, spacing and motion the views draw with.
public enum Brand {

    /// Semantic colors, each a dynamic light and dark pair resolved by the current appearance.
    public enum Color {
        /// Window background, the paper everything sits on.
        public static let background = dynamic(light: 0xF4F2EE, dark: 0x1B1A18)
        /// Cards, rows and the sidebar list.
        public static let surface = dynamic(light: 0xFBFAF8, dark: 0x232220)
        /// The preview panel's solid fallback and popovers.
        public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x2D2B28)
        /// Committed preview text and body copy.
        public static let textPrimary = dynamic(light: 0x1C1B18, dark: 0xF1EFEA)
        /// Captions, descriptions and section headers.
        public static let textSecondary = dynamic(light: 0x5B5852, dark: 0xB1ADA5)
        /// Timestamps, hints and the microphone name.
        public static let textTertiary = dynamic(light: 0x6F6A62, dark: 0x97928A)
        /// Preview words the recogniser may still change.
        public static let volatileText = dynamic(light: 0x75706A, dark: 0x9A958D)
        /// Brand-owned highlights only; standard controls keep the system accent.
        public static let accent = dynamic(light: 0xAC4E1A, dark: 0xE39A55)
        /// Meter bars and the armed and listening indicator.
        public static let listening = dynamic(light: 0xCF701A, dark: 0xF0A94A)
        /// The blinking caret and dots while the writer runs.
        public static let writing = dynamic(light: 0x3F6BA8, dark: 0x8DB0E8)
        /// Inserted checkmark and Granted.
        public static let success = dynamic(light: 0x26784A, dark: 0x63C58C)
        /// Error captions and Delete.
        public static let danger = dynamic(light: 0xC33D34, dark: 0xEA6F66)
        /// Text on accent, success, danger or writing fills.
        public static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x1B1A18)
        /// Hairlines and the panel edge under increased contrast.
        public static let separator = dynamic(light: 0xD9D6D0, dark: 0x3A3835)
        /// A recessed well on the page, such as the Dictionary's learning summary.
        public static let well = dynamic(light: 0xF2EFEA, dark: 0x2A2826)

        /// Builds a SwiftUI color from a light and a dark sRGB hex value.
        private static func dynamic(light: UInt32, dark: UInt32) -> SwiftUI.Color {
            appearance(light: srgb(light), dark: srgb(dark))
        }

        /// A color that follows the appearance, the one way every dynamic color is made.
        /// AppKit resolves it on whichever thread reads it, an accessibility query off the main
        /// thread included, so the provider is nonisolated and holds only the two colors: a main
        /// actor provider traps off the main thread (2026-10-28: Awaaz crashed twice that way).
        nonisolated static func appearance(light: NSColor, dark: NSColor) -> SwiftUI.Color {
            SwiftUI.Color(
                nsColor: NSColor(name: nil) { appearance in
                    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                })
        }

        /// Converts a 24-bit sRGB hex value to an NSColor.
        nonisolated static func srgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha)
        }
    }

    /// The type scale. Tracking and leading live in Brand.Font.Tracking and Brand.Font.Leading.
    public enum Font {
        /// Live words in the preview panel: 15 pt regular.
        public static let previewText: SwiftUI.Font = .system(size: 15, weight: .regular)
        /// The panel caption (Listening, Writing, Inserted): 11 pt medium.
        public static let panelCaption: SwiftUI.Font = .system(size: 11, weight: .medium)
        /// The panel hint (microphone name): 11 pt regular.
        public static let panelHint: SwiftUI.Font = .system(size: 11, weight: .regular)
        /// Menu bar menu items; the system draws menus, this exists for parity.
        public static let menu: SwiftUI.Font = .system(size: 13, weight: .regular)
        /// Form rows and descriptions: 13 pt regular.
        public static let settingsBody: SwiftUI.Font = .system(size: 13, weight: .regular)
        /// Row titles that need emphasis, such as permission names: 13 pt medium.
        public static let settingsEmphasis: SwiftUI.Font = .system(size: 13, weight: .medium)
        /// Section headers in grouped forms: 13 pt semibold.
        public static let settingsSection: SwiftUI.Font = .system(size: 13, weight: .semibold)
        /// History row text: 13 pt regular, clamped to two lines.
        public static let historyRow: SwiftUI.Font = .system(size: 13, weight: .regular)
        /// History meta line (time, app, duration, mode): 11 pt regular.
        public static let historyMeta: SwiftUI.Font = .system(size: 11, weight: .regular)
        /// Window headings such as the permissions title: 20 pt semibold.
        public static let title: SwiftUI.Font = .system(size: 20, weight: .semibold)
        /// Empty-state titles: 15 pt semibold.
        public static let emptyTitle: SwiftUI.Font = .system(size: 15, weight: .semibold)
        /// Machine-literal text (raw transcript, timings): 12 pt SF Mono.
        public static let mono: SwiftUI.Font = .system(
            size: 12, weight: .regular, design: .monospaced)
        /// The wordmark: 28 pt SF Pro Display semibold, tracked at -3 percent.
        public static let wordmark: SwiftUI.Font = .system(
            size: 28, weight: .semibold, design: .default)

        /// Tracking adjustments in points on top of the system table.
        public enum Tracking {
            /// Preview text keeps the system tracking.
            public static let previewText: CGFloat = 0
            /// Small captions open up slightly for legibility.
            public static let panelCaption: CGFloat = 0.2
            /// History meta opens up slightly.
            public static let historyMeta: CGFloat = 0.1
            /// Titles tighten as they grow.
            public static let title: CGFloat = -0.2
            /// The wordmark tightens by 3 percent of 28 pt.
            public static let wordmark: CGFloat = -0.84
        }

        /// Target line heights in points.
        public enum Leading {
            /// Preview text at 15 pt sits on 20 pt lines.
            public static let previewText: CGFloat = 20
            /// Captions and hints at 11 pt sit on 14 pt lines.
            public static let panelCaption: CGFloat = 14
            /// Settings body at 13 pt sits on 16 pt lines.
            public static let settingsBody: CGFloat = 16
            /// History rows at 13 pt sit on 17 pt lines.
            public static let historyRow: CGFloat = 17
            /// Titles at 20 pt sit on 24 pt lines.
            public static let title: CGFloat = 24
            /// Mono at 12 pt sits on 16 pt lines.
            public static let mono: CGFloat = 16
        }
    }

    /// Spacing scale in points; everything aligns to 4 except the 2 pt hairline step.
    public nonisolated enum Spacing {
        /// Hairline offsets and the meter bar gap.
        public static let xxs: CGFloat = 2
        /// Tight gaps inside a control.
        public static let xs: CGFloat = 4
        /// Gaps between related elements.
        public static let sm: CGFloat = 8
        /// Vertical panel padding and row insets.
        public static let md: CGFloat = 12
        /// Horizontal panel padding and card padding.
        public static let lg: CGFloat = 16
        /// Window side padding and gaps between sections.
        public static let xl: CGFloat = 24
        /// Gaps between major groups.
        public static let xxl: CGFloat = 32
        /// The largest gap, above and below a centred empty state.
        public static let xxxl: CGFloat = 40
    }

    /// Corner radii in points; all corners are continuous.
    public nonisolated enum Radius {
        /// Key caps and badges.
        public static let xs: CGFloat = 4
        /// Buttons.
        public static let sm: CGFloat = 6
        /// Cards, grouped form sections and the history detail.
        public static let md: CGFloat = 10
        /// The preview panel.
        public static let lg: CGFloat = 16
        /// The armed pill and status chips.
        public static let pill: CGFloat = 999
    }

    /// Springs and eases per state change, with reduced-motion equivalents.
    public nonisolated enum Motion {
        /// A per-word opacity or color change: each word runs `curve` over `duration` seconds,
        /// starting `stagger` seconds after the word to its left.
        public struct WordMotion: Sendable, Equatable {
            /// The easing of one word's change.
            public let curve: UnitCurve
            /// Seconds one word's change takes.
            public let duration: Double
            /// Seconds between the start of one word and the next.
            public let stagger: Double

            /// Progress in 0...1 of a change that started `elapsed` seconds ago.
            public func progress(elapsed: Double) -> Double {
                guard elapsed > 0 else { return 0 }
                guard elapsed < duration else { return 1 }
                return curve.value(at: elapsed / duration)
            }
        }

        /// Panel appears: opacity, scale 0.96 to 1 and blur, anchored at the bottom centre.
        public static let panelShow: Animation = .spring(response: 0.32, dampingFraction: 1.0)
        /// Panel leaves along the same path, faster than it came.
        public static let panelHide: Animation = .spring(response: 0.24, dampingFraction: 1.0)
        /// Pill to card, width and height only, and every height change as lines are added.
        public static let panelGrow: Animation = .spring(response: 0.28, dampingFraction: 1.0)
        /// A change between states, and the caption row swap's insertion.
        public static let stateSwap: Animation = .spring(stateSwapSpring)
        /// The spring behind stateSwap, for the row swap's insertion.
        public static let stateSwapSpring = Spring(response: 0.22, dampingRatio: 1.0)
        /// How one element of the caption row replaces another: the old one fades out with a
        /// 2 pt blur over 90 ms, and 60 ms in, once it is under 30%, the new one rises 4 pt and
        /// fades in on stateSwap, unblurring. RowSwapTests holds the two never both legible.
        public static let rowSwap = RowSwap(
            removal: .eased(.easeOut, duration: 0.09), insertion: .spring(stateSwapSpring),
            insertionDelay: 0.06, rise: Brand.Spacing.xs, blur: 2)
        /// The trace scrolls one point per 80 ms bucket, linearly, so sound flows into the caret.
        public static let trace: Animation = .linear(duration: 0.08)
        /// The trace's newest point following the level, slightly under-damped so it feels driven
        /// by sound.
        public static let traceLevel = Spring(response: 0.10, dampingRatio: 0.90)
        /// Volatile words firming to textPrimary one after another from the left; color only.
        public static let textFirm = WordMotion(curve: .easeOut, duration: 0.12, stagger: 0.018)
        /// A word the recogniser adds while the person talks, fading in where it used to pop, the
        /// next word in a batch just behind it; opacity only.
        public static let textArrive = WordMotion(curve: .easeOut, duration: 0.14, stagger: 0.02)
        /// The transcript leaving word by word as the writer starts replacing it; opacity only.
        public static let textSettleOut = WordMotion(
            curve: .easeInOut, duration: 0.15, stagger: 0.022)
        /// Written words arriving word by word as tokens land; opacity only.
        public static let textSettleIn = WordMotion(
            curve: .easeInOut, duration: 0.15, stagger: 0.028)
        /// On inserted, the card shrinks to Panel.dispatchScale toward the insertion point while
        /// it fades, over Timing.dispatch.
        public static let dispatch = Spring(response: 0.24, dampingRatio: 1.0)
        /// The card standing aside for the box under it while a take is carried, and back;
        /// opacity only, so it is the same under Reduce Motion.
        public static let standAside: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
        /// The panel settling inside the screen after a drag.
        public static let dragSettle: Animation = .spring(response: 0.30, dampingFraction: 1.0)
        /// The Granted checkmark appearing in the permissions window.
        public static let permissionGranted: Animation = .spring(
            response: 0.30, dampingFraction: 1.0)
        /// One half of the caret blink cycle while the writer runs.
        public static let caretBlink: Animation = .linear(duration: 0.5)

        /// Reduced-motion equivalents; nothing slides, scales or blurs, but the trace still moves.
        public enum Reduced {
            /// Crossfade in place of the show spring.
            public static let panelShow: Animation = .easeInOut(duration: 0.15)
            /// Crossfade in place of the hide spring.
            public static let panelHide: Animation = .easeInOut(duration: 0.15)
            /// A short ease so a height change does not jump.
            public static let panelGrow: Animation = .easeInOut(duration: 0.12)
            /// Crossfade in place of the slide.
            public static let stateSwap: Animation = .easeInOut(duration: 0.15)
            /// The row swap's fades in the same order, the new one a crossfade's length, with no
            /// rise or blur.
            public static let rowSwap = RowSwap(
                removal: .eased(.easeOut, duration: 0.09),
                insertion: .eased(.easeInOut, duration: 0.15), insertionDelay: 0.06, rise: 0,
                blur: 0)
            /// The trace still scrolls linearly; its newest point takes the level without a spring.
            public static let trace: Animation = .linear(duration: 0.08)
            /// A plain crossfade, no stagger.
            public static let textFirm = WordMotion(curve: .easeInOut, duration: 0.15, stagger: 0)
            /// A plain crossfade, no stagger.
            public static let textArrive = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            /// A plain crossfade, no stagger.
            public static let textSettleOut = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            /// A plain crossfade, no stagger.
            public static let textSettleIn = WordMotion(
                curve: .easeInOut, duration: 0.15, stagger: 0)
            /// Dispatch becomes the same crossfade as the hide, with no scale or travel.
            public static let dispatch: Animation = .easeInOut(duration: 0.15)
            /// Crossfade in place of the settle spring.
            public static let dragSettle: Animation = .easeInOut(duration: 0.15)
            /// Crossfade in place of the checkmark spring.
            public static let permissionGranted: Animation = .easeInOut(duration: 0.15)
            /// The caret does not blink; callers keep it solid in Brand.Color.writing.
            public static let caretBlink: Animation? = nil
        }

        /// The caption row's swap of one element (indicator, caption, hint or Done) for another,
        /// standard or reduced.
        public static func rowTransition(reduceMotion: Bool) -> AnyTransition {
            (reduceMotion ? Reduced.rowSwap : rowSwap).transition
        }

        /// Picks the standard or the reduced animation from the accessibility setting.
        public static func animation(
            _ standard: Animation, _ reduced: Animation, reduceMotion: Bool
        ) -> Animation {
            reduceMotion ? reduced : standard
        }
    }

    /// Hold times and delays for the preview panel.
    public nonisolated enum Timing {
        /// Delay after hotkey down before the pill appears, so an accidental tap never shows it.
        public static let armedShowDelay: Duration = .milliseconds(150)
        /// How long the Inserted state stays before the panel is dispatched or hides.
        public static let insertedHold: Duration = .milliseconds(420)
        /// How long the dispatch toward the insertion point takes.
        public static let dispatch: Duration = .milliseconds(240)
        /// How long the clipboard fallback and writer timeout captions stay.
        public static let clipboardHold: Duration = .milliseconds(2500)
        /// How long an error caption stays unless Escape closes it.
        public static let errorHold: Duration = .milliseconds(3000)
        /// How long Nothing heard stays.
        public static let nothingHeardHold: Duration = .milliseconds(600)
        /// How long the Takes toolbar's Copy reads Copied after a copy: long enough to read,
        /// short enough that the button is back before the next thing is done.
        public static let copiedHold: Duration = .milliseconds(1000)
        /// One half of the caret blink cycle.
        public static let caretBlink: Duration = .milliseconds(500)
        /// The level bucket each trace point represents.
        public static let meterBucket: Duration = .milliseconds(80)
    }

    /// Preview panel geometry in points.
    public nonisolated enum Panel {
        /// The card's opacity while it stands aside for the box under it; Done stays solid.
        public static let asideOpacity: Double = 0.18
        /// The room Done, with esc inside it, takes at the end of a carried take's caption row,
        /// with the gap before it, so the pill is wide enough for it.
        public static let carryActionsWidth: CGFloat = 94
        /// How far around Done the pointer still counts as on it.
        public static let carryDoneSlop: CGFloat = 4
        /// The ring around the box a carried take will drop into.
        public static let carryRingWidth: CGFloat = 2
        public static let carryRingRadius: CGFloat = 6
        /// Card width once text is present.
        public static let cardWidth: CGFloat = 480
        /// Pill height before any text arrives; a 32 pt rectangle with radius 16 is a capsule.
        public static let pillHeight: CGFloat = 32
        /// Horizontal padding, the same in the pill and the card.
        public static let paddingHorizontal: CGFloat = 14
        /// Space above the text block in the card.
        public static let textTop: CGFloat = 12
        /// Caption row height, content vertically centred; the pill is exactly this row.
        public static let captionRowHeight: CGFloat = 32
        /// Gap between the indicator and the caption.
        public static let indicatorGap: CGFloat = 6
        /// Visible lines before the text block bottom-anchors and scrolls.
        public static let maxVisibleLines: Int = 5
        /// The widest share of the caption row the hint may take before it truncates.
        public static let hintMaxWidthFraction: CGFloat = 0.55
        /// Default distance from the bottom of the screen's visible frame.
        public static let bottomInset: CGFloat = 24
        /// Margin kept from the screen edges after a drag.
        public static let edgeMargin: CGFloat = 8
        /// Screen margin subtracted from the card width on narrow screens.
        public static let screenMargin: CGFloat = 32
        /// Panel corner radius, shared by the pill and the card and never animated.
        public static let cornerRadius: CGFloat = Radius.lg
        /// Shadow radius.
        public static let shadowRadius: CGFloat = 24
        /// Shadow vertical offset.
        public static let shadowOffset: CGFloat = 8
        /// Scale the panel starts from when it appears.
        public static let showScale: CGFloat = 0.96
        /// Blur radius the panel starts from when it appears.
        public static let showBlur: CGFloat = 6
        /// Scale the card shrinks to as it is dispatched toward the insertion point.
        public static let dispatchScale: CGFloat = 0.12
        /// Trace slot height, also the caret height.
        public static let traceHeight: CGFloat = 12
        /// The pill's trace slot is as wide as the line, from this minimum.
        public static let traceSlotMinWidth: CGFloat = 4
        /// The widest trace slot, and the card's fixed slot: one point per bucket.
        public static let traceSlotMaxWidth: CGFloat = 40
        /// The trace line's stroke, with round caps and joins.
        public static let traceStroke: CGFloat = 1.5
        /// Buckets the trace draws: the last 3.2 s at 80 ms each.
        public static let traceBuckets: Int = 40
        /// Height of a trace point at silence.
        public static let traceMinPointHeight: CGFloat = 2
        /// Level in dB that maps to the silent point height.
        public static let traceFloorDecibels: Float = -50
        /// Level in dB that maps to the full slot height.
        public static let traceCeilingDecibels: Float = -10
        /// Gap between the trace and the caret.
        public static let caretGap: CGFloat = 3
        /// Caret width; its height is traceHeight.
        public static let caretWidth: CGFloat = 2
        /// Caret corner radius.
        public static let caretRadius: CGFloat = 1
        /// Symbol point size used in the indicator slot for inserted, clipboard and error.
        public static let indicatorSymbolSize: CGFloat = 14

        /// A trace point's height as a fraction of the slot for a bucket's RMS:
        /// 2 + 10 x clamp((dB + 50) / 40, 0, 1), over the 12 pt slot.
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

    /// SF Symbol names and template image resource names for every state and action.
    public enum Symbol {
        /// Menu bar idle, a template image resource.
        public static let menuBarIdle = "menubar"
        /// Menu bar listening, a template image resource.
        public static let menuBarListening = "menubar-listening"
        /// Menu bar writing, a template image resource.
        public static let menuBarWriting = "menubar-writing"
        /// Menu bar paused, a template image resource.
        public static let menuBarPaused = "menubar-paused"
        /// Menu bar error, an SF Symbol.
        public static let menuBarError = "exclamationmark.triangle"
        /// Menu bar needs attention, an SF Symbol.
        public static let menuBarAttention = "exclamationmark.circle"
        /// Microphone, for settings and the permission row.
        public static let microphone = "mic.fill"
        /// Microphone paused, for the Pause Listening menu item.
        public static let microphonePaused = "mic.slash"
        /// Accessibility permission row.
        public static let accessibility = "accessibility"
        /// Speech assets permission row.
        public static let speechAssets = "waveform"
        /// The English model's row, in onboarding while it downloads.
        public static let englishModel = "arrow.down.circle"
        /// Writing state fallback when the custom dots are unavailable.
        public static let writing = "ellipsis"
        /// Inserted, and Granted in the permissions window.
        public static let granted = "checkmark.circle.fill"
        /// Clipboard fallback indicator.
        public static let clipboard = "doc.on.clipboard.fill"
        /// Error indicator in the preview panel.
        public static let error = "exclamationmark.triangle.fill"
        /// History menu item and settings tab.
        public static let history = "clock"
        /// Settings menu item and the General tab.
        public static let settingsGeneral = "gearshape"
        /// Microphone settings tab.
        public static let settingsMicrophone = "mic"
        /// Models settings tab.
        public static let settingsModels = "cpu"
        /// History settings tab.
        public static let settingsHistory = "clock"
        /// Vocabulary settings tab, later.
        public static let settingsVocabulary = "character.book.closed"
        /// Copy action.
        public static let copy = "doc.on.doc"
        /// Play action.
        public static let play = "play.fill"
        /// Pause action.
        public static let pause = "pause.fill"
        /// Export action.
        public static let export = "square.and.arrow.up"
        /// Delete action.
        public static let delete = "trash"
        /// Search field.
        public static let search = "magnifyingglass"
        /// Raw mode badge on a history row.
        public static let rawMode = "text.quote"
        /// Rewrite mode badge on a history row.
        public static let rewriteMode = "arrow.triangle.2.circlepath"
        /// Reset preview position button.
        public static let resetPreview = "rectangle.bottomthird.inset.filled"
    }
}
