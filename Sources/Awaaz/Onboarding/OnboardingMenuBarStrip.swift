import SwiftUI

struct OnboardingMenuBarStrip: View {
    private static let appName = "Finder"
    private static let menuTitles = ["File", "Edit", "View", "Help"]

    var body: some View {
        let _ = BenchCount.hit("OnboardingMenuBarStrip")
        VStack(alignment: .statusItem, spacing: 0) {
            HStack(spacing: Brand.Window.onboardingMenuBarItemGap) {
                menus
                Spacer(minLength: 0)
                statusItem
                    .alignmentGuide(.statusItem) { $0[HorizontalAlignment.center] }
                systemItem(Brand.Symbol.onboardingWifi)
                systemItem(Brand.Symbol.onboardingBattery)
                systemItem(Brand.Symbol.onboardingControlCenter)
                TimelineView(.everyMinute) { context in
                    Text(Self.clock.string(from: context.date))
                        .font(Brand.Font.onboardingClock)
                        .foregroundStyle(Brand.Color.textPrimary)
                }
            }
            .padding(.leading, Brand.Window.onboardingMenuBarLeading)
            .padding(.trailing, Brand.Window.onboardingMenuBarTrailing)
            .frame(maxWidth: .infinity)
            .frame(height: Brand.Window.onboardingMenuBarHeight)
            .background(Brand.Window.onboardingMenuBar)
            VStack(spacing: Brand.Spacing.xxs / 2) {
                Rectangle()
                    .fill(Brand.Color.textTertiary)
                    .frame(width: 1, height: Brand.Window.onboardingPointerLength)
                Text("awaaz is here")
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
            .padding(.top, Brand.Spacing.xxs / 2)
            .alignmentGuide(.statusItem) { $0[HorizontalAlignment.center] }
        }
        .frame(
            maxWidth: .infinity, minHeight: Brand.Window.onboardingStripHeight,
            maxHeight: Brand.Window.onboardingStripHeight, alignment: .top
        )
        .background(
            LinearGradient(
                colors: [Brand.Window.onboardingDeskStart, Brand.Window.onboardingDeskEnd],
                startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: Brand.Spacing.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("awaaz is here, in the menu bar among the status items by the clock")
    }

    private var menus: some View {
        HStack(spacing: Brand.Window.onboardingMenuTitleGap) {
            Image(systemName: Brand.Symbol.onboardingApple)
                .font(Brand.Font.onboardingMenuBarSymbol)
            Text(Self.appName)
                .font(Brand.Font.onboardingMenuApp)
            ForEach(Self.menuTitles, id: \.self) { title in
                Text(title)
                    .font(Brand.Font.onboardingClock)
            }
        }
        .foregroundStyle(Brand.Color.textPrimary)
        .lineLimit(1)
        .fixedSize()
    }

    private func systemItem(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(Brand.Font.onboardingMenuBarSymbol)
            .foregroundStyle(Brand.Color.textPrimary)
    }

    private var statusItem: some View {
        Image(nsImage: MenuBarIcon.idle)
            .renderingMode(.template)
            .resizable()
            .frame(
                width: Brand.Window.onboardingMenuBarIconSize,
                height: Brand.Window.onboardingMenuBarIconSize
            )
            .foregroundStyle(Brand.Color.textPrimary)
            .padding(.horizontal, Brand.Window.onboardingStatusItemPadding)
            .frame(height: Brand.Window.onboardingStatusItemHeight)
            .background(
                Brand.Color.textPrimary.opacity(Brand.Window.onboardingStatusItemOpacity),
                in: RoundedRectangle(
                    cornerRadius: Brand.Window.onboardingStatusItemRadius, style: .continuous)
            )
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = Brand.Window.onboardingClockFormat
        return formatter
    }()
}

extension HorizontalAlignment {
    fileprivate enum StatusItem: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[HorizontalAlignment.center]
        }
    }

    fileprivate static let statusItem = HorizontalAlignment(StatusItem.self)
}
