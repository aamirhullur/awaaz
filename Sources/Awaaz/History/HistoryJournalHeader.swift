import SwiftUI

/// The Takes page's header, a view of its own so the day, its numbers and the search redraw
/// without the list under them: scrolling the list moves the shown day, and that must not cost
/// the list an update. Its three arrangements are one `HistoryHeaderLayout` over the same three
/// views, not a `ViewThatFits`, which builds every arrangement again whenever the window asks
/// for its smallest size, as it does on each row the list lays out (measured 2026-10-07: nearly
/// half the cost of scrolling the list).
struct HistoryJournalHeader: View {
    @Bindable var model: HistoryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swipe = DaySwipe()
    /// Whether the search has less than its full width, and so the shorter prompt.
    @State private var searchIsNarrow = false

    /// The day with its arrows and the day's numbers, the filter and the search at the
    /// trailing end, and a hairline under them; or the page's name before the first take. A
    /// two-finger swipe over it moves a day.
    var body: some View {
        content
            .flavorTitle(model.hasTakes ? model.shownDayTitle : Page.takes.title)
            .onDisappear { swipe.stop() }
    }

    @ViewBuilder private var content: some View {
        if model.hasTakes {
            // The search narrows, then moves under the day with the filter, before the day's
            // name is cut short.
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

    /// The shown day with its arrows, and the day's numbers under it.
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

    /// The search, as wide as the header gives it, with a shorter prompt in the narrow one.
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

    /// The day's takes, words and speaking time, or how many takes the search found.
    private var meta: String {
        guard model.isSearching else { return model.stats.metaLine }
        let count = model.filteredRows.count
        return count == 1 ? "1 result" : "\(count) results"
    }

    /// Watches for swipes over the header, each one a day change with its motion.
    private func startSwipe() {
        let model = model
        let animation = Brand.Motion.animation(
            Brand.Motion.dayChange, Brand.Motion.Reduced.dayChange, reduceMotion: reduceMotion)
        swipe.start { step in
            withAnimation(animation) { model.showDay(offsetBy: step) }
        }
    }
}
