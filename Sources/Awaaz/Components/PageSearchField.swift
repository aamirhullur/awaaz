import SwiftUI

// ADR 0011 D107
struct PageSearchField: View {
    @Binding var query: String
    var width: CGFloat? = Brand.Window.searchFieldWidth
    var prompt = "Search"
    var help = "Search the dictionary"
    var identifier = "dictionary.search"
    @FocusState private var focused: Bool

    var body: some View {
        let _ = BenchCount.hit("PageSearchField")
        HStack(spacing: Brand.Spacing.sm) {
            // ADR 0011 D108
            Button {
                focused = true
            } label: {
                Image(systemName: Brand.Symbol.search)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f")
            .help(help)
            .accessibilityLabel("Search")
            .accessibilityIdentifier(identifier + ".focus")
            TextField("Search", text: $query, prompt: Text(prompt))
                .focused($focused)
                .textFieldStyle(.plain)
                .lineLimit(1)
                .accessibilityIdentifier(identifier)
        }
        .awaazField(focused: focused)
        .frame(width: width)
        .onExitCommand { query = "" }
    }
}
