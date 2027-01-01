import SwiftUI

struct DictionaryTabBar<Trailing: View>: View {
    @Binding var selection: DictionaryRows.Tab
    let count: (DictionaryRows.Tab) -> Int
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: Brand.Window.tabGap) {
            ForEach(DictionaryRows.Tab.allCases, id: \.self) { tab in
                button(tab)
            }
            Spacer(minLength: Brand.Spacing.sm)
            trailing
                .padding(.bottom, Brand.Spacing.xs)
        }
        .underlineTabBar()
    }

    private func button(_ tab: DictionaryRows.Tab) -> some View {
        let isOn = selection == tab
        let count = count(tab)
        return Button {
            selection = tab
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs) {
                Text(tab.title)
                    .underlineTabTitle(isOn: isOn)
                Text(count, format: .number)
                    .font(Brand.Font.monoMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .underlineTab(isOn: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tab.title), \(count)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("dictionary.tab." + tab.rawValue)
    }
}
