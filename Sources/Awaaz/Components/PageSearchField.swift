import SwiftUI

/// A page's search, in its header rather than the window's toolbar: the app's one field with
/// a magnifying glass. The Dictionary's filters every tab and the Takes page's every take.
/// Command F puts the focus in it and Escape empties it.
struct PageSearchField: View {
    @Binding var query: String
    /// The field's width; nil fills the room it is given.
    var width: CGFloat? = Brand.Window.searchFieldWidth
    var prompt = "Search"
    var help = "Search the dictionary"
    /// The field's accessibility identifier; the glass carries it with `.focus` after it.
    var identifier = "dictionary.search"
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Brand.Spacing.sm) {
            // The glass carries Command F, so the shortcut lives on a control in view.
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
