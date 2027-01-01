import SwiftUI

struct JournalDayHeading: View {
    let title: String
    let count: Int
    let noun: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            Text(title)
                .font(Brand.Journal.dayHeading)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(count == 1 ? "1 \(noun)" : "\(count) \(noun)s")
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
        .padding(.leading, Brand.Journal.rowPadding)
        .padding(.top, Brand.Spacing.md)
        .padding(.bottom, Brand.Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    func journalRow() -> some View {
        let inset = Brand.Window.pageMargin - Brand.Journal.rowPadding - Brand.Window.listMargin
        return listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset))
    }

    func journalList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.vertical, Brand.Spacing.sm, for: .scrollContent)
            .background { ListSelectionHighlightOff() }
            .environment(\.defaultMinListRowHeight, Brand.Journal.quietHeight)
    }

    func journalError(_ error: String?) -> some View {
        safeAreaInset(edge: .bottom) {
            if let error {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(2)
                    .padding(Brand.Spacing.sm)
            }
        }
    }
}
