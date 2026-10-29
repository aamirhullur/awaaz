import SwiftUI

/// Learned on its own: the words awaaz learned from today's fixes, each a small card with what
/// it heard struck through in the voice color and what it writes now in the writing color, where
/// the fix was made, and Undo, which removes the word and keeps it from being learned again.
struct TodayLearnedList: View {
    let words: [TodaySummary.LearnedWord]
    let openDictionary: () -> Void
    /// Undo on a word.
    let undo: (TodaySummary.LearnedWord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodaySectionLabel(
                title: "Learned on its own", link: "Dictionary", follow: openDictionary)
            if words.isEmpty {
                Text("When you fix a word where a take landed, awaaz learns it.")
                    .font(Brand.Today.learnedOrigin)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
                ForEach(words) { word in
                    card(word)
                }
            }
        }
    }

    private func card(_ word: TodaySummary.LearnedWord) -> some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
            HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
                side(word.heard, color: Brand.Color.listening, struck: true)
                Image(systemName: Brand.Symbol.learnedArrow)
                    .font(Brand.Today.learnedArrow)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .accessibilityHidden(true)
                side(word.written, color: Brand.Color.writing, struck: false)
            }
            .font(Brand.Font.historyRow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heard \(word.heard), now written \(word.written)")
            .accessibilityIdentifier("today.learned.word")
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                Text(word.origin)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("Undo") { undo(word) }
                    .accessibilityIdentifier("today.learned.undo")
                    .buttonStyle(.plain)
                    .fontWeight(.medium)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .help("Removes the word and never learns it again")
            }
            .font(Brand.Today.learnedOrigin)
        }
        .padding(Brand.Today.learnedPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Brand.Color.surfaceElevated,
            in: .rect(cornerRadius: Brand.Radius.md, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous)
                .strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth / 2)
        }
    }

    /// One side of the pair in its color on a faint wash of it, the heard side struck through.
    private func side(_ text: String, color: Color, struck: Bool) -> some View {
        Text(text)
            .strikethrough(struck, color: color)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, Brand.Today.learnedWashPadding)
            .background(
                color.opacity(Brand.Today.learnedWashOpacity),
                in: .rect(cornerRadius: Brand.Today.learnedWashRadius, style: .continuous))
    }
}
