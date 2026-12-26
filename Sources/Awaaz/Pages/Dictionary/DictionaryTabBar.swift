import SwiftUI

struct DictionaryTabBar<Trailing: View>: View {
    @Binding var selection: DictionaryRows.Tab
    let count: (DictionaryRows.Tab) -> Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        let _ = BenchCount.hit("DictionaryTabBar")
        HStack(alignment: .bottom, spacing: Brand.Window.tabGap) {
            ForEach(DictionaryRows.Tab.allCases, id: \.self) { tab in
                button(tab)
            }
            Spacer(minLength: Brand.Spacing.sm)
            trailing
                .padding(.bottom, Brand.Spacing.xs)
        }
        .background(alignment: .bottom) {
            Rectangle()
                .fill(Brand.Color.separator)
                .frame(height: Brand.Panel.edgeWidth)
        }
    }

    private func button(_ tab: DictionaryRows.Tab) -> some View {
        let isOn = selection == tab
        let count = count(tab)
        return Button {
            selection = tab
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs) {
                Text(tab.title)
                    .font(isOn ? Brand.Font.settingsEmphasis : Brand.Font.settingsBody)
                    .foregroundStyle(isOn ? Brand.Color.textPrimary : Brand.Color.textSecondary)
                Text(count, format: .number)
                    .font(Brand.Font.monoMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .lineLimit(1)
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
        .buttonStyle(.plain)
        .accessibilityLabel("\(tab.title), \(count)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("dictionary.tab." + tab.accessibilityKey)
    }
}
