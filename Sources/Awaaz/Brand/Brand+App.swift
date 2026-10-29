import SwiftUI

// Values beyond the core tokens in Brand.swift, kept here so views never hold literals.
extension Brand.Panel {
    /// Shadow opacity: 26 percent black in light, 60 percent in dark. The pill sits over
    /// whatever the person is dictating into, a white page as often as a black terminal, and at
    /// 18 percent it vanished on white.
    static func shadowOpacity(dark: Bool) -> Double {
        dark ? 0.60 : 0.26
    }
    /// A second, tight shadow under the panel's edge, so the shape reads even where the soft
    /// shadow is lost in the background: 12 percent black in light, 35 percent in dark.
    static func contactShadowOpacity(dark: Bool) -> Double {
        dark ? 0.35 : 0.12
    }
    /// The contact shadow's radius.
    static let contactShadowRadius: CGFloat = 2
    /// The contact shadow's vertical offset.
    static let contactShadowOffset: CGFloat = 1
    /// The edge is two 1 pt hairlines, a dark one just outside the shape and a light one just
    /// inside, so one of them shows whatever is behind: the paper surface meets a white page as
    /// often as a black window, and an edge in the surface's own tone (separator at 50 percent,
    /// the earlier edge) drew nothing on the one that matched it. The dark line is stronger in
    /// dark, where the surface is dark and it is the light line that carries the shape over
    /// black.
    static func outerEdge(dark: Bool, increasedContrast: Bool) -> Color {
        .black.opacity(
            increasedContrast ? (dark ? 0.8 : 0.4) : (dark ? outerEdgeDark : outerEdgeLight))
    }
    /// The light hairline inside the shape.
    static func innerEdge(dark: Bool, increasedContrast: Bool) -> Color {
        .white.opacity(
            increasedContrast ? (dark ? 0.35 : 0.8) : (dark ? innerEdgeDark : innerEdgeLight))
    }
    /// The outer dark hairline in light: 18 percent, the tone of a system menu's border.
    static let outerEdgeLight: Double = 0.18
    /// The outer dark hairline in dark: 50 percent, so the pill has an outline over a light page.
    static let outerEdgeDark: Double = 0.5
    /// The inner light hairline in light: 50 percent, a lifted rim on a paper surface.
    static let innerEdgeLight: Double = 0.5
    /// The inner light hairline in dark: 14 percent, the rim a system menu has over black.
    static let innerEdgeDark: Double = 0.14

    /// The edge stroke width.
    static let edgeWidth: CGFloat = 1
    /// Text size the preview scales up to at most under larger accessibility text sizes.
    static let previewTextMaxSize: CGFloat = 17

    // The lock badge of a locked take: a disc in listening with the
    // lock in onAccent, sitting on the top trailing corner of the pill and then the card.

    /// The badge's diameter.
    static let lockBadgeSize: CGFloat = 16
    /// The lock glyph's point size inside it.
    static let lockBadgeGlyphSize: CGFloat = 8
    /// The ring in the panel's own surface around the badge, so it reads as an object on the edge.
    static let lockBadgeRing: CGFloat = 1.5
    /// How far the badge rises above the panel's top edge.
    static let lockBadgeOverhang: CGFloat = 8
    /// The badge's distance from the panel's trailing edge.
    static let lockBadgeTrailing: CGFloat = 6
    /// Where the badge enters from and leaves to, with the fade motion.
    static let lockBadgeScale: CGFloat = 0.9
}

extension Brand.Motion {
    /// The microphone hint fading in once the pill has grown into the card: a 160 ms ease,
    /// held back until the grow spring has nearly settled so it
    /// arrives with the card rather than ahead of it.
    static let hintReveal: Animation = .easeOut(duration: 0.16).delay(0.2)

    // The window's motion, chosen from live prototypes: six
    // state bridges and the Granted check. Page switches, selection and the list stay still.

    /// A step of the first launch flow changing (16 pt slide in the direction of travel with a
    /// crossfade), and the first take's field settling into the done step: the panelShow values.
    static let stepChange: Animation = .spring(response: 0.32, dampingFraction: 1.0)
    /// Color and opacity only, the skill's ease-out: the progress fill, the key flip's glyph and
    /// copy, the Globe card.
    static let fade: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    /// The lock badge arriving as a double tap locks the take and leaving when the lock ends:
    /// opacity and a scale from 0.9 on the fade curve, no pulse or bounce, since the lock comes
    /// from a key and the pill appears many times a day.
    static let lockBadge: Animation = fade
    /// The Takes day line arriving from 12 pt on the arrow's side as the old one fades; the title,
    /// chips and meta line crossfade.
    static let dayChange: Animation = .spring(response: 0.24, dampingFraction: 1.0)
    /// A take's row leaving on delete and returning on undo, with its tick and the detail.
    static let rowChange: Animation = .spring(response: 0.24, dampingFraction: 1.0)
    /// The mark over the words Fix a word changed, fading out after Timing.insertedHold.
    static let fixMark: Animation = .timingCurve(0.23, 1, 0.32, 1, duration: fixMarkDuration)
    /// fixMark's length, for the Core Animation fade on the text view.
    static let fixMarkDuration: TimeInterval = 0.25
    /// The skill's ease-out as Core Animation control points, the curve behind fade and fixMark.
    static let easeOutControlPoints: (Float, Float, Float, Float) = (0.23, 1, 0.32, 1)
}

extension Brand.Motion.Reduced {
    /// Crossfade in place of the step slide; the matched field crossfades in place too.
    static let stepChange: Animation = .easeInOut(duration: 0.15)
    /// Crossfade in place of the day line's slide.
    static let dayChange: Animation = .easeInOut(duration: 0.15)
    /// The row, tick and detail fade only.
    static let rowChange: Animation = .easeInOut(duration: 0.15)
}

extension Brand.Symbol {
    /// The lock badge on the panel of a locked take.
    static let lock = "lock.fill"
    /// Copy the raw transcript, beside Copy in the History toolbar.
    static let copyRaw = "doc.plaintext"
    /// The Takes toolbar's Copy for `Timing.copiedHold` after a copy, reading Copied.
    static let copied = "checkmark"
    /// The plus under a list or table.
    static let add = "plus"
    /// The minus under a list or table.
    static let remove = "minus"
    /// Move the History day line back a day.
    static let previousDay = "chevron.left"
    /// Move the History day line forward a day.
    static let nextDay = "chevron.right"
    /// Undo Last Take in the menu.
    static let undoLastTake = "arrow.uturn.backward"
    /// The Apps page in the window's sidebar.
    static let apps = "square.grid.2x2"
    /// The Privacy page in the window's sidebar.
    static let privacy = "checkmark.shield"
    /// The Fix bar over selected words in a take's text.
    static let fix = "pencil"
    /// A take heard on a Bluetooth headset, in its History row's meta line and its detail's
    /// microphone line.
    static let takeHeadset = "headphones"
    /// A take heard on any other microphone, in its detail's microphone line, and in its
    /// History row's meta line unless it was the Mac's own.
    static let takeMicrophone = "mic"
}

extension Brand.Font {
    /// The size the system draws a navigation title at: 15 pt semibold. The Takes header's
    /// day arrows are drawn at it.
    static let pageTitle: SwiftUI.Font = .system(size: 15, weight: .semibold)
    /// A take's text in the Takes detail: 15 pt regular, the preview's size.
    static let takeText: SwiftUI.Font = .system(size: Size.takeText, weight: .regular)
    /// The app's name at the start of the detail's first line: 12 pt semibold.
    static let detailApp: SwiftUI.Font = .system(size: 12, weight: .semibold)
    /// The Always write as popover: 12 pt regular.
    static let fixPopover: SwiftUI.Font = .system(size: 12, weight: .regular)
    /// The Fix bar's word: 12 pt medium.
    static let fixBar: SwiftUI.Font = .system(size: 12, weight: .medium)
    /// The Fix bar's pencil: 13 pt, drawn in textSecondary.
    static let fixBarSymbol: SwiftUI.Font = .system(size: 13, weight: .regular)
    /// A path or bundle id under a row's title: the meta size in SF Mono.
    static let monoMeta: SwiftUI.Font = .system(size: 11, weight: .regular, design: .monospaced)
    /// The Learned chip in a Dictionary row: 10 pt medium.
    static let learnedChip: SwiftUI.Font = .system(size: 10, weight: .medium)
    /// A count on the Dictionary's health line: 12 pt semibold, over the meta size's label.
    static let healthCount: SwiftUI.Font = .system(size: 12, weight: .semibold)

    /// Point sizes behind the SwiftUI fonts, for AppKit measurements.
    enum Size {
        /// previewText is 15 pt.
        static let previewText: CGFloat = 15
        /// panelCaption is 11 pt.
        static let panelCaption: CGFloat = 11
        /// takeText is 15 pt.
        static let takeText: CGFloat = 15
    }
}

extension Brand.Font.Leading {
    /// A take's text in the Takes detail sits on 22 pt lines, the mockup's leading for 15 pt.
    static let takeText: CGFloat = 22
}

extension Brand {
    /// The Fix bar that fades in over selected words in a take's text: a pill in the panel's
    /// surface, keylines and shadows, with an arrow at the words.
    nonisolated enum FixBar {
        /// The pill's height, the arrow not included.
        static let height: CGFloat = 28
        /// Space before the pencil.
        static let leadingPadding: CGFloat = 8
        /// Space after the word.
        static let trailingPadding: CGFloat = 10
        /// Between the pencil and the word.
        static let symbolGap: CGFloat = 6
        /// The arrow's base, the diagonal of the mockup's 10 pt turned square.
        static let arrowWidth: CGFloat = 14
        /// How far the arrow reaches out of the pill.
        static let arrowHeight: CGFloat = 7
        /// Between the arrow's tip and the selected words, which the bar never covers.
        static let gap: CGFloat = 2
        /// Kept from the detail pane's sides.
        static let margin: CGFloat = Spacing.sm
        /// The arrow tip's least distance from either end, so it stays on the straight part.
        static let arrowInset: CGFloat = height / 2 + arrowWidth / 2
        /// The scale the bar fades in from and out to, anchored at the arrow's tip.
        static let showScale: CGFloat = 0.96
        /// The pencil and word while the bar is pressed.
        static let pressedOpacity: Double = 0.6
        /// Room around the pill for its shadows.
        static let shadowMargin: CGFloat = Panel.shadowRadius + Panel.shadowOffset
    }

    /// Menu bar template image geometry.
    enum MenuBar {
        /// Point size of the idle, listening, writing and paused template images.
        static let iconSize: CGFloat = 18
        /// The widest the menu's Last take line may draw at the menu font: the mockup's 250 pt
        /// menu less the item's leading inset and trailing padding, so the line, the widest item
        /// in the menu, never pushes it wider.
        nonisolated static let takeLineWidth: CGFloat = 210
    }

    /// Window geometry: the one window with its Takes and Privacy pages, and
    /// the permission rows the first launch window draws.
    enum Window {
        /// The one window's size at first launch, the mock's: wide enough for the Apps page's
        /// list beside its editor at the page margins.
        static let mainDefaultSize = CGSize(width: 980, height: 680)
        /// The one window's smallest size.
        static let mainMinimumSize = CGSize(width: 760, height: 520)
        /// The check at the start of each fact on the Privacy page.
        static let factSymbolSize: CGFloat = 16
        /// The column the check sits in.
        static let factSymbolColumn: CGFloat = 20
        /// The previous and next day buttons beside the Takes title.
        static let dayArrowSize: CGFloat = 28
        /// A day arrow that cannot move, next at today: the mockup's 30 percent.
        static let disabledArrowOpacity: Double = 0.3
        /// The Always write as popover's width.
        static let fixPopoverWidth: CGFloat = 300
        /// The popover's label column, Heard and Write as.
        static let fixLabelWidth: CGFloat = 58
        /// Permission row minimum height. The brand says 56, but 56 pt rows and the gaps it lists
        /// do not fit its 440 pt window; brand.html draws the rows at this height, so this wins.
        static let permissionRowHeight: CGFloat = 48
        /// Permission row leading symbol size.
        static let permissionSymbolSize: CGFloat = 20
        /// The English model's download bar, in its onboarding and Settings rows.
        static let downloadBarWidth: CGFloat = 72
        /// Room for "100%" beside the bar, so the bar holds still as the number grows.
        static let downloadPercentWidth: CGFloat = 32
        /// History row height.
        static let historyRowHeight: CGFloat = 56
        /// The mark's size in the history empty state.
        static let emptyMarkSize: CGFloat = 24
        /// Playback button size in the history audio bar.
        static let playButtonSize: CGFloat = 24
        /// Elapsed and total time size in the audio bar.
        static let audioTimeSize: CGFloat = 11
        /// A chip's height inside its row.
        static let chipHeight: CGFloat = 20
        /// How strongly a chip's count is drawn against its title.
        static let chipCountOpacity: Double = 0.7
        /// The fingerprint at the start of every row.
        static let fingerprintSize = CGSize(width: 34, height: 12)
        /// Short takes draw their fingerprint at this opacity.
        static let quietFingerprintOpacity: Double = 0.6
        /// A row whose tick is hovered is washed with accent at this opacity.
        static let highlightOpacity: Double = 0.14
    }
}
