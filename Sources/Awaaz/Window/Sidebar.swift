import SwiftUI

// ADR 0011 D324
struct Sidebar: View {
    @Environment(AppState.self) private var appState

    @State private var hovered: Page?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark()
                .padding(Brand.Sidebar.wordmarkPadding)
            list(Page.top)
            list(Page.bottom)
                .frame(height: Brand.Sidebar.bottomListHeight)
            MiniPill()
                .padding(.top, Brand.MiniPill.top)
        }
        .padding(Brand.Sidebar.padding)
    }

    // ADR 0011 D325
    private func list(_ pages: [Page]) -> some View {
        List(selection: selection(in: pages)) {
            ForEach(pages) { page in
                row(page)
                    .tag(page)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .environment(\.defaultMinListRowHeight, Brand.Sidebar.rowHeight)
        .padding(.horizontal, -Brand.Window.listMargin)
    }

    private func row(_ item: Page) -> some View {
        let isSelected = item == appState.page
        let badge = item.badge(missedToday: appState.history.missedTodayCount)
        let missed = badge.map { $0 == 1 ? "1 take did not land" : "\($0) takes did not land" }
        return HStack(spacing: Brand.Sidebar.rowSymbolGap) {
            Image(systemName: item.symbol)
                .font(Brand.Sidebar.rowSymbol)
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(width: Brand.Sidebar.rowSymbolWidth)
                .accessibilityHidden(true)
            Text(item.title)
                .font(Brand.Sidebar.rowTitle.weight(isSelected ? .medium : .regular))
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: Brand.Spacing.xs)
            if let count = badge, let missed {
                Text(count, format: .number)
                    .font(Brand.Sidebar.badge)
                    .monospacedDigit()
                    .foregroundStyle(Brand.Color.missed)
                    .accessibilityHidden(true)
                    .help("\(missed) today")
            }
        }
        .padding(.horizontal, Brand.Sidebar.rowPadding)
        .frame(height: Brand.Sidebar.rowHeight)
        .background(
            isSelected ? Brand.Color.selection : hovered == item ? Brand.Color.hover : .clear,
            in: .rect(cornerRadius: Brand.Sidebar.rowRadius, style: .continuous)
        )
        .background { ListSelectionHighlightOff() }
        .padding(.bottom, Brand.Sidebar.rowGap)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside || hovered == item { hovered = inside ? item : nil }
        }
        .accessibilityElement(children: .combine)
        // ADR 0011 D360
        .accessibilityLabel(missed.map { "\(item.title), \($0)" } ?? item.title)
        .accessibilityIdentifier("sidebar." + item.rawValue)
    }

    private func selection(in pages: [Page]) -> Binding<Page?> {
        Binding(
            get: { Page.selection(in: pages, page: appState.page) },
            set: { page in
                if let page { appState.page = page }
            })
    }
}
