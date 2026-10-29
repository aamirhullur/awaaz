import SwiftUI

/// The columns a Dictionary list's heads and every one of its rows share: the heard side, the
/// arrow, the written side, the quiet column at the end where the list has room for one, and
/// the actions.
struct DictionaryCells<Heard: View, Written: View, Trailing: View, Actions: View>: View {
    /// Whether the arrow is drawn; the heads keep its room without it.
    var showsArrow = true
    /// Whether the quiet column at the end shows.
    let showsTrailing: Bool
    @ViewBuilder let heard: Heard
    @ViewBuilder let written: Written
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            heard
                .frame(maxWidth: .infinity, alignment: .leading)
            DictionaryArrow()
                .frame(width: Brand.Window.tableArrowColumnWidth)
                .opacity(showsArrow ? 1 : 0)
            written
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsTrailing {
                trailing
                    .frame(width: Brand.Window.dictionaryTrailingWidth, alignment: .leading)
            }
            actions
                .frame(width: Brand.Window.dictionaryActionsWidth, alignment: .trailing)
        }
        .padding(.horizontal, Brand.Card.rowPadding)
    }
}
