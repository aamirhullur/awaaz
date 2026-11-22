import AppKit
import SwiftUI

extension Brand.Window {
    static let onboardingSize = CGSize(width: 560, height: 480)
    // ADR 0011 D44
    static let onboardingInsets = EdgeInsets(top: 40, leading: 40, bottom: 22, trailing: 40)
    // ADR 0011 D45
    static let onboardingIconSize: CGFloat = 88
    // ADR 0011 D46
    static let onboardingIconMargin: CGFloat =
        (onboardingIconSize - onboardingIconSize * 824 / 1024) / 2
    static let onboardingStepSlide: CGFloat = 16
    static let onboardingProgressHeight: CGFloat = 3
    static let onboardingProgressGap: CGFloat = 6
    static let onboardingProgressRadius: CGFloat = 2
    static let onboardingProgressBottom: CGFloat = 22
    static let onboardingSubtitleBottom: CGFloat = 16
    static let onboardingKeyCapSize: CGFloat = 84
    static let onboardingKeyCapRadius: CGFloat = 14
    static let onboardingKeyCapSymbolSize: CGFloat = 22
    static let onboardingKeyCapDepth: CGFloat = 3
    static let onboardingFieldRadius: CGFloat = 8
    static let onboardingFieldHeight: CGFloat = 96
    static let onboardingDoneFieldHeight: CGFloat = 64
    static let onboardingFocusRing: CGFloat = 3
    static let onboardingFocusRingOpacity: Double = 0.16
    static let onboardingStripHeight: CGFloat = 68
    static let onboardingMenuBarHeight: CGFloat = 24
    static let onboardingStripTop: CGFloat = 18
    static let onboardingMenuBarIconSize: CGFloat = 16
    static let onboardingStatusItemHeight: CGFloat = 18
    static let onboardingStatusItemRadius: CGFloat = 4
    static let onboardingStatusItemPadding: CGFloat = 3
    static let onboardingStatusItemOpacity: Double = 0.08
    static let onboardingMenuBarItemGap: CGFloat = 14
    static let onboardingMenuBarTrailing: CGFloat = 10
    static let onboardingMenuBarLeading: CGFloat = 10
    static let onboardingMenuTitleGap: CGFloat = 12
    static let onboardingPointerLength: CGFloat = 8
    static let onboardingClockFormat = "EEE HH:mm"

    static let onboardingControl = onboardingColor(light: 0xFFFFFF, dark: 0x3A3835)
    static let onboardingMenuBar = onboardingColor(light: 0xF3F1EE, dark: 0x2A2927)
    static let onboardingDeskStart = onboardingColor(light: 0xCDD6E0, dark: 0x2A3240)
    static let onboardingDeskEnd = onboardingColor(light: 0xE7DFD1, dark: 0x3B3128)

    private static func onboardingColor(light: UInt32, dark: UInt32) -> Color {
        Brand.Color.appearance(light: Brand.Color.srgb(light), dark: Brand.Color.srgb(dark))
    }
}

extension Brand.Font {
    static let onboardingKeyCap: SwiftUI.Font = .system(size: 13, weight: .regular)
    static let onboardingClock: SwiftUI.Font = .system(size: 12, weight: .regular)
    static let onboardingMenuApp: SwiftUI.Font = .system(size: 12, weight: .semibold)
    static let onboardingMenuBarSymbol: SwiftUI.Font = .system(size: 12, weight: .regular)
}

extension Brand.Symbol {
    static let onboardingGlobeRow = "keyboard"
    static let onboardingFnKey = "globe"
    static let onboardingOptionKey = "option"
    static let onboardingApple = "apple.logo"
    static let onboardingWifi = "wifi"
    static let onboardingBattery = "battery.100percent"
    static let onboardingControlCenter = "switch.2"
}
