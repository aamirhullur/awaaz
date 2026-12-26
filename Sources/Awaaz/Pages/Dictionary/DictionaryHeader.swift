import SwiftUI

// ADR 0011 D202
struct DictionaryHeader: View {
    @Bindable var model: VocabularyModel
    let defaults: UserDefaults
    let add: () -> Void

    var body: some View {
        let _ = BenchCount.hit("DictionaryHeader")
        DictionaryHeaderLayout(
            fullSearch: Brand.Window.searchFieldWidth,
            narrowSearch: Brand.Window.searchFieldNarrowWidth
        ) {
            title
            HStack(spacing: Brand.PageHeader.actionsGap) {
                filterMenu
                sortMenu
            }
            .fixedSize()
            PageSearchField(query: $model.query, width: nil)
            addButton
        }
        .padding(.bottom, Brand.PageHeader.bottom)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Page.dictionary.title)
                .font(Brand.PageHeader.title)
                .tracking(Brand.PageHeader.titleTracking)
                .foregroundStyle(Brand.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(model.wordCount == 1 ? "1 word" : "\(model.wordCount.formatted()) words")
                .font(Brand.PageHeader.subtitle)
                .monospacedDigit()
                .foregroundStyle(Brand.Color.textSecondary)
                .lineLimit(1)
                .padding(.top, Brand.PageHeader.subtitleGap)
                .accessibilityIdentifier("page.subtitle")
        }
        .fixedSize()
    }

    private var filterMenu: some View {
        let inForce = model.tab.showsReplacements ? model.filter : .all
        return DictionaryChoiceMenu(
            label: "Show", title: inForce.title, identifier: "dictionary.filter",
            choices: DictionaryFilter.allCases.map { filter in
                .init(
                    title: filter.menuTitle(count: model.filterCounts[filter] ?? 0),
                    key: filter.accessibilityKey, isOn: filter == inForce,
                    isSetApart: filter == .unused
                ) { [model] in
                    model.filter = filter
                }
            }
        )
        .disabled(!model.tab.showsReplacements)
        .help("Show only some of the rows")
    }

    private var sortMenu: some View {
        let inForce = model.tab.sort(for: model.sort)
        return DictionaryChoiceMenu(
            label: "Sort", title: inForce.title, identifier: "dictionary.sort",
            choices: model.tab.sorts.map { sort in
                .init(title: sort.title, key: sort.rawValue, isOn: sort == inForce) {
                    [model, defaults] in
                    model.sort = sort
                    sort.save(to: defaults)
                }
            }
        )
        .disabled(model.tab.sorts.count < 2)
        .help("Sort the rows")
    }

    // ADR 0009 D52
    private var addButton: some View {
        let snippets = model.tab == .snippets
        return Button(
            snippets ? "Add a snippet" : "Add a word", systemImage: Brand.Symbol.add, action: add
        )
        .buttonStyle(.awaaz)
        .fixedSize()
        .disabled(model.tab == .neverLearn)
        .help(snippets ? "Add a snippet" : "Add a word or a replacement")
        .accessibilityIdentifier(snippets ? "dictionary.addSnippet" : "dictionary.addWord")
    }
}
