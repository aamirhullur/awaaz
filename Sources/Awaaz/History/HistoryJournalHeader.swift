import SwiftUI

// ADR 0011 D137
struct HistoryJournalHeader: View {
    @Bindable var model: HistoryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipe = DaySwipe()
    @State private var searchIsNarrow = false

    var body: some View {
        content
            .flavorTitle(model.hasTakes ? model.shownDayTitle : Page.takes.title)
            .onDisappear { swipe.stop() }
    }

    @ViewBuilder private var content: some View {
        if model.hasTakes {
            // ADR 0011 D138
            HistoryHeaderLayout {
                day
                HistoryFilterMenu(model: model)
                search
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            .padding(.top, Brand.PageHeader.top)
            .padding(.bottom, Brand.Journal.headerBottom)
            .overlay(alignment: .bottom) { Divider() }
            .onHover { swipe.isActive = $0 }
            .onAppear { startSwipe() }
            .onChange(of: reduceMotion) { startSwipe() }
        } else {
            PageHeader(Page.takes.title)
                .padding(.horizontal, Brand.Window.pageMargin)
                .padding(.top, Brand.PageHeader.top)
        }
    }

    private var day: some View {
        VStack(alignment: .leading, spacing: Brand.Journal.subtitleGap) {
            HistoryDayTitle(model: model)
                .font(Brand.Journal.title)
                .tracking(Brand.Journal.titleTracking)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(meta)
                .font(Brand.PageHeader.subtitle)
                .monospacedDigit()
                .foregroundStyle(Brand.Color.textSecondary)
                .lineLimit(1)
                .accessibilityIdentifier("page.subtitle")
        }
        .fixedSize()
    }

    private var search: some View {
        PageSearchField(
            query: $model.query, width: nil,
            prompt: searchIsNarrow ? "Search takes" : "Search everything you said",
            help: "Search takes", identifier: "takes.search"
        )
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width < Brand.Journal.searchWidth
        } action: { narrow in
            searchIsNarrow = narrow
        }
    }

    private var meta: String {
        guard model.isSearching else { return model.stats.metaLine }
        let count = model.filteredRows.count
        let results = count == 1 ? "1 result" : "\(count) results"
        return model.searchIsSlow ? "\(results) so far" : results
    }

    private func startSwipe() {
        let model = model
        let animation = Brand.Motion.animation(
            Brand.Motion.dayChange, Brand.Motion.Reduced.dayChange, reduceMotion: reduceMotion)
        swipe.start { step in
            withAnimation(animation) { model.showDay(offsetBy: step) }
        }
    }
}
