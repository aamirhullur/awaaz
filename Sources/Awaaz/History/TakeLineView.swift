import SwiftUI

struct TakeLineView: View {
    let line: TakeLine
    let perform: (TakeLine.Action) -> Void

    var body: some View {
        let _ = BenchCount.hit("TakeLineView")
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Group {
                Image(systemName: Brand.Symbol.settingsVocabulary)
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(line.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Brand.Color.textTertiary)
            // ADR 0011 D167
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
