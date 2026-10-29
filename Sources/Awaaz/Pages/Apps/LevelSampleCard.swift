import SwiftUI

/// The sample take at the chosen level: what awaaz dropped struck through in amber, the voice,
/// and what it wrote in blue, the writing; or with the changes hidden, just what lands. A legend
/// under the card says which colour is which.
struct LevelSampleCard: View {
    let changes: WordChanges
    /// Where the take lands, for the caption with the changes hidden.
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
                    // One element with its own label: a selectable text that is also relabelled
                    // sends SwiftUI's label lookup round in circles until the stack overflows,
                    // so Accessibility reading the sample crashed the app.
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
            // Side by side where both fit on one line; one under the other in a narrow
            // window, instead of each squeezed a word or two to a line.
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

    /// The runs with their changes marked, or only the kept and added runs, plain.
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

    /// The changes as VoiceOver reads them, each dropped or written run named as such.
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

    /// A run in its change's colour: amber struck through for what was dropped, blue for what was
    /// written, each on a faint tint of its colour; a kept run as it is.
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
