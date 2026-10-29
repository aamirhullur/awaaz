import SwiftUI

/// Did not land in the missed color with Paste again beside it, on a take's line in the
/// journal. Paste again gives the focus back to the app before awaaz and pastes the take's
/// text into the field focused there. Its caption, when the text went on the clipboard
/// instead, is `HistoryMissedNote`, under the line.
struct HistoryMissedMarker: View {
    let row: HistoryRow
    let model: HistoryModel
    /// Whether Paste again sits beside the words; the open take has it among its actions.
    var showsButton = true

    var body: some View {
        HStack(spacing: Brand.Spacing.sm) {
            HStack(spacing: Brand.Spacing.xs) {
                Image(systemName: Brand.Symbol.notLanded)
                Text("Did not land")
            }
            .foregroundStyle(Brand.Color.missed)
            if showsButton {
                Button("Paste again") {
                    Task { await model.pasteAgain(row.id) }
                }
                .buttonStyle(.awaazSmall)
                .disabled(model.pastingAgain != nil)
                .accessibilityIdentifier("takes.pasteAgain")
                .help(Self.pasteAgainHelp)
            }
        }
        .lineLimit(1)
    }

    /// What Paste again does, for its tooltip wherever the button is.
    static let pasteAgainHelp = "Paste this take into the field you were in before awaaz"
}

/// Paste again's caption under a take's line, for a moment, when the text went on the
/// clipboard or nowhere. It wraps rather than losing its end in a narrow column.
struct HistoryMissedNote: View {
    let row: HistoryRow
    let model: HistoryModel

    var body: some View {
        Group {
            if let note = model.pasteAgainNote, note.take == row.id {
                Text(note.caption)
                    .font(Brand.Journal.meta)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(Brand.Motion.fade, value: model.pasteAgainNote)
    }
}
