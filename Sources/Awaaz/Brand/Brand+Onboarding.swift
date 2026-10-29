import AppKit
import SwiftUI

// The first launch window's geometry and the few colors it draws that have no
// shared token.
extension Brand.Window {
    /// The first launch window's size; the content runs under the transparent title bar.
    static let onboardingSize = CGSize(width: 560, height: 480)
    /// Content insets: the traffic lights sit in the top 40 pt, then the 40 pt side margins.
    static let onboardingInsets = EdgeInsets(top: 40, leading: 40, bottom: 22, trailing: 40)
    /// The icon image on the welcome step. The icns carries the macOS grid's margin (824 of
    /// 1024), so an 88 pt image shows the 72 pt plate the mockup draws.
    static let onboardingIconSize: CGFloat = 88
    /// The transparent margin around the plate in that image, so gaps measure from the plate.
    static let onboardingIconMargin: CGFloat =
        (onboardingIconSize - onboardingIconSize * 824 / 1024) / 2
    /// How far a step slides as it changes, in the direction of travel.
    static let onboardingStepSlide: CGFloat = 16
    /// The progress line's height.
    static let onboardingProgressHeight: CGFloat = 3
    /// The gap between the progress line's segments.
    static let onboardingProgressGap: CGFloat = 6
    /// The progress segment corner radius.
    static let onboardingProgressRadius: CGFloat = 2
    /// Space under the progress line.
    static let onboardingProgressBottom: CGFloat = 22
    /// Space under a step's one-line description.
    static let onboardingSubtitleBottom: CGFloat = 16
    /// The large key cap on the key step.
    static let onboardingKeyCapSize: CGFloat = 84
    /// The large key cap's corner radius.
    static let onboardingKeyCapRadius: CGFloat = 14
    /// The large key cap's symbol size.
    static let onboardingKeyCapSymbolSize: CGFloat = 22
    /// How far the large key cap's lower edge shows under it.
    static let onboardingKeyCapDepth: CGFloat = 3
    /// The try-it field's corner radius.
    static let onboardingFieldRadius: CGFloat = 8
    /// The try-it field's height.
    static let onboardingFieldHeight: CGFloat = 96
    /// The done step's read-only field height.
    static let onboardingDoneFieldHeight: CGFloat = 64
    /// The focus halo around the try-it field.
    static let onboardingFocusRing: CGFloat = 3
    /// The focus halo's share of the system accent.
    static let onboardingFocusRingOpacity: Double = 0.16
    /// The drawn strip of desktop under the menu bar on the done step.
    static let onboardingStripHeight: CGFloat = 68
    /// The drawn menu bar's height.
    static let onboardingMenuBarHeight: CGFloat = 24
    /// Space above the drawn strip.
    static let onboardingStripTop: CGFloat = 18
    /// The drawn menu bar icon's size.
    static let onboardingMenuBarIconSize: CGFloat = 16
    /// The pressed status item's highlight: its height, corner radius and side padding.
    static let onboardingStatusItemHeight: CGFloat = 18
    /// The pressed status item's corner radius.
    static let onboardingStatusItemRadius: CGFloat = 4
    /// The pressed status item's side padding.
    static let onboardingStatusItemPadding: CGFloat = 3
    /// The pressed status item's highlight, textPrimary at this opacity.
    static let onboardingStatusItemOpacity: Double = 0.08
    /// Space between the drawn menu bar items.
    static let onboardingMenuBarItemGap: CGFloat = 14
    /// Space after the drawn clock, the menu bar's trailing margin.
    static let onboardingMenuBarTrailing: CGFloat = 10
    /// Space before the drawn Apple mark, the menu bar's leading margin.
    static let onboardingMenuBarLeading: CGFloat = 10
    /// Space between the drawn menu titles on the left of the bar.
    static let onboardingMenuTitleGap: CGFloat = 12
    /// The pointer line between the icon and its label.
    static let onboardingPointerLength: CGFloat = 8
    /// The clock's format in the drawn menu bar.
    static let onboardingClockFormat = "EEE HH:mm"

    /// Text fields and key caps: white on paper, a lifted grey in dark.
    static let onboardingControl = onboardingColor(light: 0xFFFFFF, dark: 0x3A3835)
    /// The drawn menu bar.
    static let onboardingMenuBar = onboardingColor(light: 0xF3F1EE, dark: 0x2A2927)
    /// The drawn desktop, from its top leading corner.
    static let onboardingDeskStart = onboardingColor(light: 0xCDD6E0, dark: 0x2A3240)
    /// The drawn desktop, to its bottom trailing corner.
    static let onboardingDeskEnd = onboardingColor(light: 0xE7DFD1, dark: 0x3B3128)

    private static func onboardingColor(light: UInt32, dark: UInt32) -> Color {
        Brand.Color.appearance(light: Brand.Color.srgb(light), dark: Brand.Color.srgb(dark))
    }
}

extension Brand.Font {
    /// The label under the large key cap: 13 pt regular.
    static let onboardingKeyCap: SwiftUI.Font = .system(size: 13, weight: .regular)
    /// The drawn menu bar's clock and menu titles: 12 pt regular.
    static let onboardingClock: SwiftUI.Font = .system(size: 12, weight: .regular)
    /// The drawn menu bar's app name: 12 pt semibold, as the menu bar sets it.
    static let onboardingMenuApp: SwiftUI.Font = .system(size: 12, weight: .semibold)
    /// The drawn menu bar's symbols, the Apple mark and the system's status items: 12 pt.
    static let onboardingMenuBarSymbol: SwiftUI.Font = .system(size: 12, weight: .regular)
}

extension Brand.Symbol {
    /// The Globe key row on the key step, as the mockup draws it.
    static let onboardingGlobeRow = "keyboard"
    /// The Fn key cap.
    static let onboardingFnKey = "globe"
    /// The Right Option key cap.
    static let onboardingOptionKey = "option"
    /// The Apple mark at the left of the drawn menu bar.
    static let onboardingApple = "apple.logo"
    /// The system's status items drawn beside ours: Wi-Fi, the battery and Control Center.
    static let onboardingWifi = "wifi"
    static let onboardingBattery = "battery.100percent"
    static let onboardingControlCenter = "switch.2"
}
