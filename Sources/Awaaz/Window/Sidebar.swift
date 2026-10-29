import SwiftUI

/// The window's sidebar: the wordmark, Today, Takes, Dictionary and Apps at the top, Privacy and
/// Settings at the bottom, and the mini pill under them. Two lists share the page as their
/// selection, so arrow keys move through each group and VoiceOver reads them as lists, and
/// each row draws its own wash, the mock's, in place of the system's highlight.
/// Today carries the count of today's takes that did not land; the row is the way in, and
/// Today lists those takes with Paste again on them.
struct Sidebar: View {
    @Environment(AppState.self) private var appState

    /// The row under the pointer, washed.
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

    /// A List for its selection, arrow keys and accessibility, drawn as the mock's rows: no
    /// highlight of its own, each row washing itself.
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
        let shape = RoundedRectangle(cornerRadius: Brand.Sidebar.rowRadius, style: .continuous)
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
            if let count = badge {
                Text(count, format: .number)
                    .font(Brand.Sidebar.badge)
                    .monospacedDigit()
                    .foregroundStyle(Brand.Color.missed)
                    .accessibilityHidden(true)
                    .help(
                        count == 1
                            ? "1 take did not land today" : "\(count) takes did not land today")
            }
        }
        .padding(.horizontal, Brand.Sidebar.rowPadding)
        .frame(height: Brand.Sidebar.rowHeight)
        .background(
            isSelected ? Brand.Color.selection : hovered == item ? Brand.Color.hover : .clear,
            in: shape
        )
        .background { ListSelectionHighlightOff() }
        .padding(.bottom, Brand.Sidebar.rowGap)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                hovered = item
            } else if hovered == item {
                hovered = nil
            }
        }
        .accessibilityElement(children: .combine)
        // The row reads as its page; the count of takes that did not land is its value.
        .accessibilityValue(
            badge.map { $0 == 1 ? "1 take did not land" : "\($0) takes did not land" } ?? ""
        )
        .accessibilityIdentifier("sidebar." + item.rawValue)
    }

    /// A group's selection: the page in front when it is one of the group's, set by a click or
    /// the arrow keys.
    private func selection(in pages: [Page]) -> Binding<Page?> {
        Binding(
            get: { Page.selection(in: pages, page: appState.page) },
            set: { page in
                if let page { appState.page = page }
            })
    }
}
