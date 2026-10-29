import SwiftUI

/// A take in the journal: its time in mono over its fingerprint, then the text in full and
/// under it `HistoryMetaLine`, where a take that did not land carries Did not land and Paste
/// again. Hovering shows Copy, Play and Fix a word at the
/// top trailing corner. The one selected take is open: washed, and holding `HistoryDetailView`.
/// Several selected takes are washed instead, and neighbours join into one block.
struct HistoryRowView: View {
    /// How the row is drawn.
    enum Display: Equatable {
        case plain
        /// The one selected take, open in its card.
        case open
        /// One of several selected takes; a side that meets another selected take is square.
        case selected(joinsAbove: Bool, joinsBelow: Bool)
    }

    let row: HistoryRow
    let model: HistoryModel
    let playback: AudioPlayback
    let display: Display
    /// Whether Copy reads Copied for this take.
    let showsCopied: Bool
    let copy: () -> Void
    let delete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Journal.columnGap) {
            VStack(alignment: .leading, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
                Text(row.time)
                    .font(Brand.Journal.time)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
                Fingerprint(levels: row.levels, isQuiet: row.isShort)
            }
            .frame(width: Brand.Journal.timeColumnWidth, alignment: .leading)
            .padding(.top, Brand.Spacing.xs)
            Group {
                if display == .open {
                    HistoryDetailView(
                        row: row, model: model, playback: playback, showsCopied: showsCopied,
                        copy: copy, delete: delete)
                } else {
                    summary
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, Brand.Journal.actionsGutter)
        }
        .padding(.horizontal, Brand.Journal.rowPadding)
        .padding(.vertical, Brand.Journal.rowVerticalPadding)
        .background { wash }
        .overlay(alignment: .topTrailing) {
            if isHovered, display == .plain {
                hoverActions
                    .padding(Brand.Today.actionsInset)
            }
        }
        .padding(.vertical, display == .open ? Brand.Spacing.xs : 0)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    /// The closed take: its text and the line under it, read as one element.
    private var summary: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
            Text(row.finalText)
                .font(Brand.Font.takeText)
                .lineSpacing(Brand.Journal.textLineSpacing)
                .foregroundStyle(Brand.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Brand.Journal.textInset)
            HistoryMetaLine(row: row, model: model)
            HistoryMissedNote(row: row, model: model)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("takes.row")
    }

    /// Nothing for a plain row but the hover wash; the picked wash for the open take and for
    /// each of several selected, as Today washes the take picked there.
    @ViewBuilder private var wash: some View {
        switch display {
        case .plain:
            if isHovered {
                RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
                    .fill(Brand.Color.hover)
            }
        case .open:
            RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
                .fill(Brand.Color.picked)
        case .selected(let joinsAbove, let joinsBelow):
            let top = joinsAbove ? 0 : Brand.Journal.rowRadius
            let bottom = joinsBelow ? 0 : Brand.Journal.rowRadius
            UnevenRoundedRectangle(
                topLeadingRadius: top, bottomLeadingRadius: bottom,
                bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous
            )
            .fill(Brand.Color.picked)
        }
    }

    private var hoverActions: some View {
        HStack(spacing: Brand.Spacing.xxs) {
            hoverAction(
                showsCopied ? "Copied" : "Copy",
                symbol: showsCopied ? Brand.Symbol.copied : Brand.Symbol.copy, perform: copy)
            if row.hasAudio {
                hoverAction(
                    isPlaying ? "Pause" : "Play",
                    symbol: isPlaying ? Brand.Symbol.pause : Brand.Symbol.play
                ) {
                    try? playback.toggle(take: row.id) { try model.audio(for: row.id) }
                }
            }
            hoverAction("Fix a word", symbol: Brand.Symbol.fixAWord) {
                model.focusText(of: row.id)
            }
        }
        .padding(Brand.Spacing.xxs)
        .background(
            Brand.Color.surfaceElevated,
            in: .rect(cornerRadius: Brand.Today.actionsRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Brand.Today.actionsRadius, style: .continuous)
                .strokeBorder(Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth / 2)
        }
    }

    private func hoverAction(
        _ title: String, symbol: String, perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .contentTransition(.opacity)
                .frame(width: Brand.Today.actionSize, height: Brand.Today.actionSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Brand.Color.textSecondary)
        .help(title)
        .accessibilityLabel(title)
    }

    private var isPlaying: Bool {
        playback.takeID == row.id && playback.isPlaying
    }
}
