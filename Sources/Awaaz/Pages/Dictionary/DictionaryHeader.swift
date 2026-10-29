import SwiftUI

/// The Dictionary page's header, a view of its own so the search, the filter and the sort
/// redraw without the lists under them: the title over the word count, then the filter, the
/// sort, the search and Add a word, arranged by `DictionaryHeaderLayout`. The filter narrows
/// the Replacements rows and is off on Snippets and Never learn; the sort offers what the tab
/// in front can sort by, and the one picked is remembered in `defaults`.
struct DictionaryHeader: View {
    @Bindable var model: VocabularyModel
    /// Where the sort is remembered.
    let defaults: UserDefaults
    /// Opens Add a word, or Add a snippet on Snippets.
    let add: () -> Void

    var body: some View {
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

    /// The page's name over every row of All, whatever the search and the filter, `7 words`.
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

    /// All kinds, Words and Replacements, then Never used, each with its count on the tab in
    /// front.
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

    /// The sorts the tab in front has what it needs for.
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

    /// Never learn only takes pairs off, so there Add is off.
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
