import AppKit
import SwiftUI

// The shared controls every surface uses, so the window, its Settings page and every sheet
// read as one product: buttons, fields, groups, form rows and segmented controls.
extension Brand.Color {
    /// The lifted fill of a button, a field and a selected segment: the mock's --card.
    static let control = translucent(light: (0xFF_FF_FF, 1), dark: (0x2D2B28, 1))
    /// The hairline round a button, a field and a card: the mock's --line2.
    static let hairline = translucent(light: (0x1C1B18, 0.14), dark: (0xF1EFEA, 0.14))
    /// A selected row or tab: the mock's --sel.
    static let selection = translucent(light: (0x1C1B18, 0.065), dark: (0xF1EFEA, 0.085))
    /// A picked take: the one a burst on Today's trace or a click chose there, and each of
    /// several selected on the Takes page.
    static var picked: SwiftUI.Color { accent.opacity(Brand.Window.highlightOpacity) }
    /// A bar floating over a page's content, the commands on several selected takes: lighter
    /// than a card and edged harder, so it reads over the takes that scroll under it.
    static let floating = translucent(light: (0xFF_FF_FF, 1), dark: (0x3D3A36, 1))
    static let floatingEdge = translucent(light: (0x1C1B18, 0.22), dark: (0xF1EFEA, 0.26))
    /// A hovered row: the mock's --hover.
    static let hover = translucent(light: (0x1C1B18, 0.04), dark: (0xF1EFEA, 0.045))
    /// A page's own background, a step lighter than the window's paper, which the sidebar and
    /// a window's tab strip keep: the mock's --surface beside its --win.
    static let page = translucent(light: (0xFBFAF8, 1), dark: (0x211F1D, 1))
    /// A card on a page: the mock's --card.
    static let card = translucent(light: (0xFFFFFF, 1), dark: (0x2A2826, 1))
    /// The segmented control's track and a switch's off well: the mock's --well2.
    static let wellDeep = translucent(light: (0xEAE6DF, 1), dark: (0x34322E, 1))

    /// A dynamic color from a light and a dark sRGB hex value, each with its alpha.
    private static func translucent(
        light: (UInt32, CGFloat), dark: (UInt32, CGFloat)
    ) -> SwiftUI.Color {
        Brand.Color.appearance(
            light: Brand.Color.srgb(light.0, alpha: light.1),
            dark: Brand.Color.srgb(dark.0, alpha: dark.1))
    }
}

extension Brand {
    /// Buttons: one height, one radius, three kinds, the same in a page, a card and a sheet.
    enum Control {
        /// A regular button's height, the mock's .btn.
        static let height: CGFloat = 28
        /// A small button's height, inside a card row or a strip, the mock's .btn.sm.
        static let smallHeight: CGFloat = 24
        /// A regular button's side padding.
        static let padding: CGFloat = 12
        /// A small button's side padding.
        static let smallPadding: CGFloat = 9
        /// Every button's corner radius.
        static let radius: CGFloat = 7
        /// Between a button's symbol and its title.
        static let symbolGap: CGFloat = 6
        /// A regular button's title: 13 pt medium.
        static let font: SwiftUI.Font = .system(size: 13, weight: .medium)
        /// A small button's title: 12 pt medium.
        static let smallFont: SwiftUI.Font = .system(size: 12, weight: .medium)
        /// The scale while pressed; none under Reduce Motion.
        static let pressedScale: CGFloat = 0.97
        /// The press, ease-out over 120 ms, the mini pill's press.
        static let press: Animation = MiniPill.press
        /// A disabled button's opacity.
        static let disabledOpacity: Double = 0.45
        /// A borderless icon button's square, the mock's .ib.
        static let iconSize: CGFloat = 28
    }

    /// Text fields: the lifted fill and hairline of a button, an accent ring while focused.
    enum Field {
        /// A one line field's height.
        static let height: CGFloat = 28
        /// The text's inset from the field's sides.
        static let padding: CGFloat = 9
        /// The text's inset from a multi-line field's top and bottom.
        static let verticalPadding: CGFloat = 6
        /// The field's corner radius, a button's.
        static let radius: CGFloat = Control.radius
        /// The focus ring's width, outside the hairline.
        static let focusRing: CGFloat = 3
        /// The focus ring's opacity of the accent, as macOS draws its own.
        static let focusRingOpacity: Double = 0.45
        /// A field's label above it: 12 pt medium in textSecondary.
        static let label: SwiftUI.Font = .system(size: 12, weight: .medium)
    }

    /// Cards and the rows in them: the Privacy page's groups, the Settings page's groups and
    /// the Dictionary's lists.
    enum Card {
        /// The card's corner radius.
        static let radius: CGFloat = Radius.md
        /// A row's side inset inside the card.
        static let rowPadding: CGFloat = 14
        /// A row's top and bottom inset.
        static let rowVerticalPadding: CGFloat = 10
        /// A row's least height, so a row without a line under its title still reads as one.
        static let rowMinHeight: CGFloat = 44
        /// A row's title: 13 pt medium.
        static let rowTitle: SwiftUI.Font = .system(size: 13, weight: .medium)
        /// The line under a row's title: 12 pt regular in textTertiary, the mock's .d.
        static let rowDetail: SwiftUI.Font = .system(size: 12, weight: .regular)
        /// A group's heading over its card: 13 pt semibold in textSecondary.
        static let heading: SwiftUI.Font = Font.settingsSection
        /// A note under a card: 11.5 pt in textTertiary, the mock's .note.
        static let note: SwiftUI.Font = .system(size: 11.5, weight: .regular)
        /// A list's column heads: 11 pt semibold capitals in textTertiary, the mock's .drow.head.
        static let columnHead: SwiftUI.Font = .system(size: 11, weight: .semibold)
        /// The column heads' tracking.
        static let columnHeadTracking: CGFloat = 0.4
    }

    /// The segmented control, the mock's .seg.
    enum Segmented {
        /// The track's inset round the segments.
        static let inset: CGFloat = 2
        /// One segment's height.
        static let height: CGFloat = 24
        /// One segment's side padding.
        static let padding: CGFloat = 11
        /// The track's radius.
        static let radius: CGFloat = 8
        /// A segment's radius.
        static let segmentRadius: CGFloat = 6
        /// A segment's title: 12 pt, medium when selected.
        static let font: SwiftUI.Font = .system(size: 12, weight: .regular)
        /// The shadow under the chosen segment: its opacity of black, blur and drop.
        static let shadowOpacity: Double = 0.08
        static let shadowRadius: CGFloat = 1
        static let shadowOffset: CGFloat = 1
    }

    /// Sheets and confirmations: one container for every dialog.
    enum Sheet {
        /// A sheet's width.
        static let width: CGFloat = 420
        /// A wide sheet's width, the app chooser.
        static let wideWidth: CGFloat = 480
        /// The sheet's inset from its edges.
        static let padding: CGFloat = 22
        /// Between the title block, the body and the buttons.
        static let gap: CGFloat = 18
        /// The title: 17 pt semibold, a step under the page title's display size.
        static let title: SwiftUI.Font = .system(size: 17, weight: .semibold)
        /// The title's tracking.
        static let titleTracking: CGFloat = -0.2
        /// The line under the title.
        static let message: SwiftUI.Font = Font.settingsBody
        /// Between two buttons in the footer.
        static let buttonGap: CGFloat = 8
        /// The preview of a dictionary pair, the size of a take's text.
        static let preview: SwiftUI.Font = .system(size: 15, weight: .regular)
        /// The preview well's least height.
        static let previewHeight: CGFloat = 52
        /// The app chooser's list height.
        static let listHeight: CGFloat = 300
        /// A row in the app chooser.
        static let appRowHeight: CGFloat = 32
        /// An app icon in the app chooser.
        static let appIconSize: CGFloat = 20
    }

    /// The Settings page: the space under its tabs and between its cards.
    enum SettingsPane {
        /// Between the tabs' hairline and the first card.
        static let bodyTop: CGFloat = 18
        /// Between two cards.
        static let cardGap: CGFloat = 16
        /// The microphone list while it follows the system default.
        static let followedOpacity: Double = 0.6
        /// The microphone list's row height.
        static let microphoneRowHeight: CGFloat = 52
    }

    /// Empty states: a symbol, a title and a line, centred.
    enum EmptyState {
        /// The symbol's size.
        static let symbolSize: CGFloat = 22
        /// The inset above and below.
        static let padding: CGFloat = 28
        /// The line's widest measure.
        static let maxWidth: CGFloat = 320
    }
}

extension Brand.Window {
    /// A Dictionary list row's least height.
    static let dictionaryRowHeight: CGFloat = 36
    /// The Edit and Remove buttons at a Dictionary row's end.
    static let dictionaryActionsWidth: CGFloat = 2 * Brand.Control.iconSize
    /// The Source and Why column of a Dictionary list.
    static let dictionaryTrailingWidth: CGFloat = 220
    /// The narrowest a Dictionary list keeps its Source or Why column at; narrower, as at the
    /// window's least width, the column goes and the pairs keep the room, the line still in
    /// the row's help and its VoiceOver label.
    nonisolated static let dictionaryTrailingMinListWidth: CGFloat = 560
    /// The narrowest the Dictionary's tabs keep Remove All Learned Words... in full beside
    /// them at; narrower, as at the window's least width, the button reads Remove All...
    nonisolated static let dictionaryRemoveAllFullMinWidth: CGFloat = 540
}

extension Brand.Symbol {
    /// Edit a dictionary row.
    static let edit = "pencil"
    /// Remove a row from a card list.
    static let removeRow = "xmark"
    /// Choose an app with the open panel.
    static let chooseFile = "folder"
    /// An empty list.
    static let emptyList = "tray"
}
