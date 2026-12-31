import AwaazCore
import SwiftUI

struct HistoryMetaLine: View {
    let row: HistoryRow
    let model: HistoryModel
    var isOpen = false

    var body: some View {
        HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            TakeAppIcon(bundleID: row.appBundleID)
            Text(row.appLabel)
                .help(row.windowTitle ?? row.appLabel)
                .accessibilityIdentifier(isOpen ? "takes.detail.app" : "")
            Text(row.durationLabel)
            switch row.mode {
            case .dictate: EmptyView()
            case .raw: Text("Raw")
            case .rewrite: Text("Rewrite")
            }
            if let symbol = row.microphoneSymbol, let label = row.microphoneLabel {
                Image(systemName: symbol)
                    .accessibilityLabel(label)
                    .help(label)
            }
            if model.taughtAWord(row) {
                Text("learned a word")
            }
            if row.isCancelled {
                CancelledLabel()
            }
            if row.didNotLand {
                HistoryMissedMarker(row: row, model: model, showsButton: !isOpen)
                    .padding(.leading, Brand.Spacing.xxs)
            }
        }
        .font(Brand.Journal.meta)
        .foregroundStyle(Brand.Color.textTertiary)
        .lineLimit(1)
    }
}
