import SwiftUI

// ADR 0011 D254
struct PreviewNoticeView: View {
    let notice: PreviewNotice
    let model: PreviewModel
    @Environment(\.colorSchemeContrast) private var contrast

    private static let actionGap: CGFloat = 18
    private static let linesBottom: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !notice.changes.isEmpty || notice.question != nil {
                topLine
                    .font(Brand.Font.previewText)
                    .lineLimit(1)
                    .layoutProbe("topLine")
                    .padding(.top, Brand.Panel.textTop)
            }
            row
            if notice.showsFirstTimeLines {
                VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                    ForEach(PreviewNotice.firstTimeLines, id: \.self) { line in
                        Text(line)
                    }
                }
                .font(Brand.Font.panelHint)
                .foregroundStyle(contrast.hintColor)
                .layoutProbe("lines")
                .padding(.bottom, Self.linesBottom)
            }
        }
        .padding(.horizontal, Brand.Panel.paddingHorizontal)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(notice.announcement)
    }

    @ViewBuilder private var topLine: some View {
        if let question = notice.question {
            Text(question)
                .foregroundStyle(Brand.Color.textPrimary)
        } else {
            HStack(spacing: Brand.Spacing.md) {
                ForEach(Array(notice.changes.enumerated()), id: \.offset) { _, change in
                    HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
                        Text(change.old)
                            .strikethrough()
                            .foregroundStyle(Brand.Color.textTertiary)
                        Text(change.new)
                            .foregroundStyle(Brand.Color.textPrimary)
                    }
                }
            }
        }
    }

    private var row: some View {
        HStack(spacing: Brand.Panel.indicatorGap) {
            symbol
                .layoutProbe("indicator")
            Text(notice.caption)
                .font(Brand.Font.panelCaption)
                .tracking(Brand.Font.Tracking.panelCaption)
                .foregroundStyle(Brand.Color.textSecondary)
                .lineLimit(1)
                .layoutProbe("caption")
            if notice.action != nil || notice.showsKeys {
                Spacer(minLength: Self.actionGap)
            }
            if notice.showsKeys {
                keys
            }
            if let action = notice.action {
                button(action)
            }
        }
        .frame(height: Brand.Panel.captionRowHeight)
    }

    @ViewBuilder private var symbol: some View {
        switch notice.symbol {
        case .dictionary:
            Image(systemName: "book.closed.fill")
                .font(.system(size: Brand.Panel.indicatorSymbolSize - 2))
                .foregroundStyle(Brand.Color.textSecondary)
                .frame(
                    width: Brand.Panel.indicatorSymbolSize,
                    height: Brand.Panel.indicatorSymbolSize)
        case .done:
            PreviewSymbol(
                name: Brand.Symbol.granted, primary: Brand.Color.onAccent,
                secondary: Brand.Color.success)
        }
    }

    private var keys: some View {
        HStack(spacing: Brand.Spacing.xxs) {
            Image(systemName: "control").pillKeyCap(contrast).layoutProbe("keys.cap")
            Image(systemName: "option").pillKeyCap(contrast).layoutProbe("keys.cap")
            Text("Z").pillKeyCap(contrast).layoutProbe("keys.cap")
        }
        .layoutProbe("keys")
        .accessibilityHidden(true)
    }

    private func button(_ label: String) -> some View {
        Text(label)
            .padding(.horizontal, 10)
            .pillButton(probe: "button") { model.noticeActionFrame = $0 }
            .accessibilityAddTraits(.isButton)
    }
}

extension View {
    func pillKeyCap(_ contrast: ColorSchemeContrast) -> some View {
        font(.system(size: 9, weight: .medium))
            .foregroundStyle(contrast.hintColor)
            .frame(minWidth: 15, minHeight: 15)
            .overlay {
                RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                    .strokeBorder(Brand.Color.separator, lineWidth: 1)
            }
    }

    // ADR 0011 D254
    func pillButton(probe: String, moved: @escaping (CGRect) -> Void) -> some View {
        font(.system(size: 12, weight: .medium))
            .foregroundStyle(Brand.Color.textPrimary)
            .lineLimit(1)
            .frame(height: 22)
            .outlined(Brand.Color.surface, edge: Brand.Color.separator, width: 1, in: .capsule)
            .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
            .layoutProbe(probe)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                moved(frame)
            }
    }
}

extension ColorSchemeContrast {
    var hintColor: Color {
        self == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
    }
}
