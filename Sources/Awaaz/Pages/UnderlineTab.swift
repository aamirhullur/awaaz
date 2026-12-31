import SwiftUI

extension View {
    func underlineTab(isOn: Bool) -> some View {
        lineLimit(1)
            .padding(.bottom, Brand.Spacing.sm + Brand.Spacing.xxs)
            .overlay(alignment: .bottom) {
                if isOn {
                    Capsule(style: .continuous)
                        .fill(Brand.Color.textPrimary)
                        .frame(height: Brand.Window.tabUnderlineHeight)
                }
            }
            .contentShape(Rectangle())
    }

    func underlineTabBar() -> some View {
        background(alignment: .bottom) {
            Rectangle()
                .fill(Brand.Color.separator)
                .frame(height: Brand.Panel.edgeWidth)
        }
    }
}

extension Text {
    func underlineTabTitle(isOn: Bool) -> some View {
        font(isOn ? Brand.Font.settingsEmphasis : Brand.Font.settingsBody)
            .foregroundStyle(isOn ? Brand.Color.textPrimary : Brand.Color.textSecondary)
    }
}
