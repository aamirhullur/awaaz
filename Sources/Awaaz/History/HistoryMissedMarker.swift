import SwiftUI

// ADR 0005 D7
struct HistoryMissedMarker: View {
    let row: HistoryRow
    let model: HistoryModel
    var showsButton = true

    var body: some View {
        let _ = BenchCount.hit("HistoryMissedMarker")
        HStack(spacing: Brand.Spacing.sm) {
            HStack(spacing: Brand.Spacing.xs) {
                Image(systemName: Brand.Symbol.notLanded)
                Text("Did not land")
            }
            .foregroundStyle(Brand.Color.missed)
            if showsButton {
                Button("Paste again") {
                    model.startPasteAgain(row.id)
                }
                .buttonStyle(.awaazSmall)
                .disabled(model.pastingAgain != nil)
                .accessibilityIdentifier("takes.pasteAgain")
                .help(Self.pasteAgainHelp)
            }
        }
        .lineLimit(1)
    }

    static let pasteAgainHelp = "Paste this take into the field you were in before awaaz"
}

// ADR 0011 D139
struct HistoryMissedNote: View {
    let row: HistoryRow
    let model: HistoryModel

    var body: some View {
        let _ = BenchCount.hit("HistoryMissedNote")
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
