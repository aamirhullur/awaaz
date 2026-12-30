import AppKit
import SwiftUI

// ADR 0011 D306
struct TodayTakeRow: View {
    let row: HistoryRow
    let taughtAWord: Bool
    let isHighlighted: Bool
    let select: () -> Void
    let open: () -> Void
    var pasteAgain: () -> Void = {}
    var pasteAgainNote: String?
    @State private var isHovered = false
    @State private var showsCopied = false
    @State private var copiedReset: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .top, spacing: Brand.Spacing.md) {
            Text(row.time)
                .font(Brand.Today.eyebrow)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .fixedSize()
                .frame(width: Brand.Today.timeColumnWidth, alignment: .leading)
                .padding(.top, Brand.Spacing.xxs)
            Fingerprint(levels: row.levels, isQuiet: row.isShort)
                .padding(.top, Brand.Spacing.xs)
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                Text(row.finalText)
                    .font(Brand.Font.historyRow)
                    .lineSpacing(Brand.Today.rowLineSpacing)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                meta
                // ADR 0011 D307
                if row.didNotLand, let pasteAgainNote {
                    Text(pasteAgainNote)
                        .font(Brand.Today.rowMeta)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Brand.Today.rowPadding)
        .background { wash }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                actions
                    .padding(Brand.Today.actionsInset)
            }
        }
        .padding(.horizontal, -Brand.Today.rowPadding)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: select)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Copy") { copy() }
        .accessibilityAction(named: "Open in Takes", open)
        .accessibilityIdentifier("today.take")
        .onDisappear { copiedReset?.cancel() }
    }

    private var meta: some View {
        HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            TakeAppIcon(bundleID: row.appBundleID)
            Text(row.appLabel)
            Text(row.durationLabel)
            if taughtAWord {
                Text("learned a word")
            }
            if row.isCancelled {
                CancelledLabel()
            }
            if row.didNotLand {
                Label("Did not land", systemImage: Brand.Symbol.notLanded)
                    .labelStyle(NotLandedLabelStyle())
                    .foregroundStyle(Brand.Color.missed)
                pasteAgainButton
                    .padding(.leading, Brand.Spacing.xs)
            }
        }
        .font(Brand.Today.rowMeta)
        .foregroundStyle(Brand.Color.textTertiary)
        .lineLimit(1)
    }

    @ViewBuilder private var pasteAgainButton: some View {
        if pasteAgainNote == nil {
            Button("Paste again", action: pasteAgain)
                .buttonStyle(.awaazSmall)
                .help("Pastes the text into the app you were in before awaaz")
        }
    }

    private var actions: some View {
        HStack(spacing: Brand.Spacing.xxs) {
            action(
                showsCopied ? "Copied" : "Copy",
                symbol: showsCopied ? Brand.Symbol.copied : Brand.Symbol.copy, perform: copy)
            action("Open in Takes", symbol: Brand.Symbol.openInTakes, perform: open)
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

    private func action(
        _ title: String, symbol: String, perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Brand.Today.actionSize, height: Brand.Today.actionSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Brand.Color.textSecondary)
        .help(title)
        .accessibilityLabel(title)
    }

    @ViewBuilder private var wash: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Today.rowRadius, style: .continuous)
        if isHighlighted {
            shape.fill(Brand.Color.picked)
        } else if isHovered {
            shape.fill(Brand.Color.hover)
        }
    }

    // ADR 0011 D308
    private func copy() {
        Clipboard.copy(row.finalText)
        withAnimation(Brand.Motion.fade) { showsCopied = true }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { showsCopied = false }
        }
    }
}

private struct NotLandedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Brand.Spacing.xs) {
            configuration.icon
            configuration.title
        }
    }
}
