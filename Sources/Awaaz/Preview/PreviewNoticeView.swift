import SwiftUI

// ADR 0011 D254
struct PreviewNoticeView: View {
    let notice: PreviewNotice
    let model: PreviewModel
    @Environment(\.colorSchemeContrast) private var contrast

    private static let keySize: CGFloat = 15
    private static let keyGlyphSize: CGFloat = 9
    private static let buttonHeight: CGFloat = 22
    private static let buttonPadding: CGFloat = 10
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
                .foregroundStyle(hintColor)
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
                .strikethrough(notice.crossesOutCaption)
                .foregroundStyle(captionColor)
                .lineLimit(1)
                .layoutProbe("caption")
            if notice.others > 0 {
                Text("+\(notice.others) more")
                    .font(Brand.Font.panelCaption)
                    .tracking(Brand.Font.Tracking.panelCaption)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .fixedSize()
                    .layoutProbe("others")
            }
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
            quiet("book.closed.fill")
        case .tookOut:
            quiet(Brand.Symbol.undoLastTake)
        case .done:
            Image(systemName: Brand.Symbol.granted)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Brand.Color.onAccent, Brand.Color.success)
                .font(.system(size: Brand.Panel.indicatorSymbolSize))
                .frame(
                    width: Brand.Panel.indicatorSymbolSize,
                    height: Brand.Panel.indicatorSymbolSize)
        }
    }

    private func quiet(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: Brand.Panel.indicatorSymbolSize - 2))
            .foregroundStyle(Brand.Color.textSecondary)
            .frame(
                width: Brand.Panel.indicatorSymbolSize,
                height: Brand.Panel.indicatorSymbolSize)
    }

    private var keys: some View {
        HStack(spacing: Brand.Spacing.xxs) {
            key(Image(systemName: "control"))
            key(Image(systemName: "option"))
            key(Text("Z"))
        }
        .layoutProbe("keys")
        .accessibilityHidden(true)
    }

    private func key(_ glyph: some View) -> some View {
        glyph
            .font(.system(size: Self.keyGlyphSize, weight: .medium))
            .foregroundStyle(hintColor)
            .frame(minWidth: Self.keySize, minHeight: Self.keySize)
            .overlay {
                RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
                    .strokeBorder(Brand.Color.separator, lineWidth: 1)
            }
            .layoutProbe("keys.cap")
    }

    private func button(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Brand.Color.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, Self.buttonPadding)
            .frame(height: Self.buttonHeight)
            .background(Brand.Color.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Brand.Color.separator, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.05), radius: 0.5, y: 1)
            .layoutProbe("button")
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                model.noticeActionFrame = frame
            }
            .accessibilityAddTraits(.isButton)
    }

    private var captionColor: Color {
        notice.crossesOutCaption ? Brand.Color.accent : Brand.Color.textSecondary
    }

    private var hintColor: Color {
        contrast == .increased ? Brand.Color.textSecondary : Brand.Color.textTertiary
    }
}
