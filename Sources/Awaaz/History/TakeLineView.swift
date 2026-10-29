import SwiftUI

/// A line under a take's text, in the hint style: a book, what learning from fixes or the
/// dictionary did, and its one action as a link after the words.
struct TakeLineView: View {
    let line: TakeLine
    let perform: (TakeLine.Action) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Group {
                Image(systemName: Brand.Symbol.settingsVocabulary)
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(line.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Brand.Color.textTertiary)
            // The link keeps the link colour, so the one thing to press stands out.
            if let title = line.actionTitle, let action = line.action {
                Button(title) { perform(action) }
                    .buttonStyle(.link)
                    .fixedSize()
            }
        }
        .font(Brand.Font.historyMeta)
        .tracking(Brand.Font.Tracking.historyMeta)
    }
}
