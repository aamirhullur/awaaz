import AppKit
import SwiftUI

// ADR 0011 D27
extension Brand.Color {
    static let control = translucent(light: (0xFF_FF_FF, 1), dark: (0x2D2B28, 1))
    static let hairline = translucent(light: (0x1C1B18, 0.14), dark: (0xF1EFEA, 0.14))
    static let selection = translucent(light: (0x1C1B18, 0.065), dark: (0xF1EFEA, 0.085))
    static var picked: SwiftUI.Color { accent.opacity(Brand.Window.highlightOpacity) }
    // ADR 0011 D28
    static let floating = translucent(light: (0xFF_FF_FF, 1), dark: (0x3D3A36, 1))
    static let floatingEdge = translucent(light: (0x1C1B18, 0.22), dark: (0xF1EFEA, 0.26))
    static let hover = translucent(light: (0x1C1B18, 0.04), dark: (0xF1EFEA, 0.045))
    static let page = translucent(light: (0xFBFAF8, 1), dark: (0x211F1D, 1))
    static let card = translucent(light: (0xFFFFFF, 1), dark: (0x2A2826, 1))
    static let wellDeep = translucent(light: (0xEAE6DF, 1), dark: (0x34322E, 1))
    // ADR 0017 D62
    static let inset = translucent(light: (0xF2EFEA, 1), dark: (0x34322E, 1))
    // ADR 0017 D64
    static let arrival = translucent(light: (0xAC4E1A, 0.1), dark: (0xE39A55, 0.15))

    private static func translucent(
        light: (UInt32, CGFloat), dark: (UInt32, CGFloat)
    ) -> SwiftUI.Color {
        Brand.Color.appearance(
            light: Brand.Color.srgb(light.0, alpha: light.1),
            dark: Brand.Color.srgb(dark.0, alpha: dark.1))
    }
}

extension Brand {
    // ADR 0011 D29
    enum Control {
        static let height: CGFloat = 28
        static let smallHeight: CGFloat = 24
        static let padding: CGFloat = 12
        static let smallPadding: CGFloat = 9
        static let radius: CGFloat = 7
        static let symbolGap: CGFloat = 6
        static let font: SwiftUI.Font = .system(size: 13, weight: .medium)
        static let smallFont: SwiftUI.Font = .system(size: 12, weight: .medium)
        // ADR 0011 D30
        static let pressedScale: CGFloat = 0.97
        // ADR 0011 D31
        static let press: Animation = MiniPill.press
        static let disabledOpacity: Double = 0.45
        static let iconSize: CGFloat = 28
    }

    enum Field {
        static let height: CGFloat = 28
        static let padding: CGFloat = 9
        static let verticalPadding: CGFloat = 6
        static let radius: CGFloat = Control.radius
        static let focusRing: CGFloat = 3
        // ADR 0011 D32
        static let focusRingOpacity: Double = 0.45
        static let label: SwiftUI.Font = .system(size: 12, weight: .medium)
    }

    enum Card {
        static let radius: CGFloat = Radius.md
        static let rowPadding: CGFloat = 14
        static let rowVerticalPadding: CGFloat = 10
        // ADR 0011 D33
        static let rowMinHeight: CGFloat = 44
        static let rowTitle: SwiftUI.Font = .system(size: 13, weight: .medium)
        static let rowDetail: SwiftUI.Font = .system(size: 12, weight: .regular)
        static let heading: SwiftUI.Font = Font.settingsSection
        static let note: SwiftUI.Font = .system(size: 11.5, weight: .regular)
        static let columnHead: SwiftUI.Font = .system(size: 11, weight: .semibold)
        static let columnHeadTracking: CGFloat = 0.4
    }

    enum Segmented {
        static let inset: CGFloat = 2
        static let height: CGFloat = 24
        static let padding: CGFloat = 11
        static let radius: CGFloat = 8
        static let segmentRadius: CGFloat = 6
        static let font: SwiftUI.Font = .system(size: 12, weight: .regular)
        static let shadowOpacity: Double = 0.08
        static let shadowRadius: CGFloat = 1
        static let shadowOffset: CGFloat = 1
    }

    // ADR 0011 D34
    enum Sheet {
        static let width: CGFloat = 420
        static let padding: CGFloat = 22
        static let gap: CGFloat = 18
        static let title: SwiftUI.Font = .system(size: 17, weight: .semibold)
        static let titleTracking: CGFloat = -0.2
        static let message: SwiftUI.Font = Font.settingsBody
        static let buttonGap: CGFloat = 8
        static let preview: SwiftUI.Font = .system(size: 15, weight: .regular)
        static let previewHeight: CGFloat = 52
    }

    enum SettingsPane {
        static let bodyTop: CGFloat = 18
        static let cardGap: CGFloat = 16
        static let followedOpacity: Double = 0.6
        static let microphoneRowHeight: CGFloat = 52
    }

    enum EmptyState {
        static let symbolSize: CGFloat = 22
        static let padding: CGFloat = 28
        static let maxWidth: CGFloat = 320
    }
}

extension Brand.Window {
    static let dictionaryRowHeight: CGFloat = 36
    static let dictionaryActionsWidth: CGFloat = 2 * Brand.Control.iconSize
    static let dictionaryTrailingWidth: CGFloat = 220
    // ADR 0011 D35
    nonisolated static let dictionaryTrailingMinListWidth: CGFloat = 560
    // ADR 0011 D36
    nonisolated static let dictionaryRemoveAllFullMinWidth: CGFloat = 540
}

extension Brand.Symbol {
    static let edit = "pencil"
    static let removeRow = "xmark"
    static let chooseFile = "folder"
    static let emptyList = "tray"
}
