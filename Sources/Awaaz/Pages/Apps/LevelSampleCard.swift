import SwiftUI

struct LevelSampleCard: View {
    let changes: WordChanges
    let destination: String
    @Binding var showsChanges: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(
                        showsChanges
                            ? "What awaaz does to a take you said" : "What lands in \(destination)"
                    )
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textTertiary)
                    Spacer(minLength: Brand.Spacing.sm)
                    Button(showsChanges ? "Hide changes" : "Show changes") {
                        showsChanges.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .accessibilityIdentifier("apps.sample.toggle")
                }
                Text(text)
                    .font(Brand.Font.takeText)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .lineSpacing(Brand.Window.sampleLineSpacing)
                    .textSelection(.enabled)
                    // ADR 0011 D197
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(showsChanges ? spokenChanges : changes.resultText)
                    .accessibilityIdentifier("apps.sample")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Brand.Spacing.lg + Brand.Spacing.xxs)
            .padding(.vertical, Brand.Spacing.lg)
            .background(
                Brand.Color.surfaceElevated,
                in: RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous)
                    .strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth)
            }
            // ADR 0011 D198
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Brand.Spacing.lg) {
                    legends
                }
                VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                    legends
                }
            }
            .opacity(showsChanges ? 1 : 0)
            .accessibilityHidden(!showsChanges)
        }
    }

    private var text: AttributedString {
        var text = AttributedString()
        let segments = showsChanges ? changes.segments : changes.result
        for segment in segments {
            if segment.spaced, !text.characters.isEmpty {
                text += AttributedString(" ")
            }
            text +=
                showsChanges
                ? Self.styled(segment.text, as: segment.kind) : AttributedString(segment.text)
        }
        return text
    }

    private var spokenChanges: String {
        changes.segments.map { segment in
            switch segment.kind {
            case .kept: segment.text
            case .removed: "removed: \(segment.text)"
            case .added: "added: \(segment.text)"
            }
        }
        .joined(separator: ", ")
    }

    @ViewBuilder private var legends: some View {
        legend(Self.styled("removed", as: .removed), "what you said that awaaz drops")
        legend(Self.styled("added", as: .added), "what awaaz writes")
    }

    private func legend(_ sample: AttributedString, _ meaning: String) -> some View {
        HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
            Text(sample)
            Text(meaning)
        }
        .fixedSize()
        .font(Brand.Font.historyMeta)
        .foregroundStyle(Brand.Color.textTertiary)
    }

    private static func styled(
        _ text: String, as kind: WordChanges.Segment.Kind
    ) -> AttributedString {
        var run = AttributedString(text)
        switch kind {
        case .kept:
            break
        case .removed:
            run.foregroundColor = Brand.Color.listening
            run.backgroundColor = Brand.Color.listening.opacity(Brand.Window.changeTintOpacity)
            run.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Brand.Color.listening)
        case .added:
            run.foregroundColor = Brand.Color.writing
            run.backgroundColor = Brand.Color.writing.opacity(Brand.Window.changeTintOpacity)
        }
        return run
    }
}
