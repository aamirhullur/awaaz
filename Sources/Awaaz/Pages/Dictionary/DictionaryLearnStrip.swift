import SwiftUI

/// The strip at the top of the Dictionary page, in a rounded well: how many words learning from
/// fixes has learned and how many the person put back, then the newest learned word with Undo.
/// Before anything is learned it says how a word is learned instead. One line when it fits, the
/// newest word under the counts when not.
struct DictionaryLearnStrip: View {
    let summary: DictionaryLearnSummary
    /// Undoes the newest learned word, as its notice's Undo would.
    let undo: (DictionaryLearnSummary.Latest) -> Void

    var body: some View {
        content
            .font(Brand.Font.settingsBody)
            .foregroundStyle(Brand.Color.textSecondary)
            .padding(.horizontal, Brand.Spacing.md + Brand.Spacing.xxs)
            .padding(.vertical, Brand.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Brand.Color.well,
                in: RoundedRectangle(cornerRadius: Brand.Radius.md, style: .continuous))
    }

    @ViewBuilder private var content: some View {
        if let phrases = summary.countPhrases {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Brand.Spacing.md + Brand.Spacing.xxs) {
                    counts(phrases)
                    latestLine
                }
                VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
                    counts(phrases)
                    latestLine
                }
            }
        } else {
            HStack(spacing: Brand.Spacing.md + Brand.Spacing.xxs) {
                let example = DictionaryLearnSummary.howToExample
                DictionaryPair(heard: example.heard, written: example.written)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .fixedSize()
                Text(DictionaryLearnSummary.howToLine)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "4 learned from your fixes, 1 put back by you", the counts in bold.
    private func counts(_ phrases: (learned: String, putBack: String)) -> some View {
        Text(
            "\(Text(phrases.learned).fontWeight(.semibold)) from your fixes, \(Text(phrases.putBack).fontWeight(.semibold)) by you"
        )
        .foregroundStyle(Brand.Color.textPrimary)
        .lineLimit(1)
        .fixedSize()
        .accessibilityLabel(summary.countsLine ?? "")
        .accessibilityIdentifier("dictionary.learnStrip.counts")
    }

    /// "Latest:" with heard, the arrow and written, then "2 hours ago", and Undo at the trailing end; the
    /// counts alone once the newest learned word is gone.
    @ViewBuilder private var latestLine: some View {
        if let latest = summary.latest {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
                Text("Latest:")
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    DictionaryPair(heard: latest.heard, written: latest.written)
                    Text(",")
                }
                .layoutPriority(1)
                Text(DictionaryLearnSummary.when(latest.at))
                    .foregroundStyle(Brand.Color.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: Brand.Spacing.sm)
                Button("Undo") { undo(latest) }
                    .buttonStyle(.awaazSmall)
                    .accessibilityIdentifier("dictionary.learnStrip.undo")
                    .help("Remove this learned word, and put back any it replaced")
            }
            .accessibilityElement(children: .contain)
        } else {
            Spacer(minLength: 0)
        }
    }
}
