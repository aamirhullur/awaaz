import SwiftUI

/// The line under a take's text in the journal, closed or open: the app with its icon, the
/// length, the mode for raw and rewrite takes, a symbol for a take not heard on the Mac's own
/// microphone, `learned a word` when a fix to it taught one, and Did not land, with a small
/// Paste again while the take is closed. The window's title is the app's tooltip.
struct HistoryMetaLine: View {
    let row: HistoryRow
    let model: HistoryModel
    /// Whether the take is open, which has Paste again among its actions instead.
    var isOpen = false

    var body: some View {
        HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            TakeAppIcon(bundleID: row.appBundleID)
            Text(row.appLabel)
                .help(row.windowTitle ?? row.appLabel)
                .accessibilityIdentifier(isOpen ? "takes.detail.app" : "")
            Text(row.durationLabel)
            if let badge = row.mode.badge {
                Text(badge)
            }
            if let symbol = row.microphoneSymbol, let label = row.microphoneLabel {
                Image(systemName: symbol)
                    .accessibilityLabel(label)
                    .help(label)
            }
            if model.taughtAWord(row) {
                Text("learned a word")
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
