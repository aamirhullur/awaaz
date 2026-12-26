import SwiftUI

struct DictionaryCells<Heard: View, Written: View, Trailing: View, Actions: View>: View {
    var showsArrow = true
    let showsTrailing: Bool
    @ViewBuilder let heard: Heard
    @ViewBuilder let written: Written
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let actions: Actions

    var body: some View {
        let _ = BenchCount.hit("DictionaryCells")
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
