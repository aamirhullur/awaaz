import SwiftUI

// ADR 0011 D136
struct HistoryHeard: View {
    let changes: WordChanges

    init?(row: HistoryRow) {
        let changes = WordChanges(said: row.rawText, written: row.finalText)
        guard Self.differsInWords(changes) else { return nil }
        self.changes = changes
    }

    var body: some View {
        let _ = BenchCount.hit("HistoryHeard")
        VStack(alignment: .leading, spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            Text("What it heard")
                .font(Brand.Card.rowDetail)
                .foregroundStyle(Brand.Color.textTertiary)
            Text(Self.heard(changes))
                .font(Brand.Font.mono)
                .foregroundStyle(Brand.Color.textSecondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Brand.Journal.heardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Brand.Color.well,
                    in: RoundedRectangle(
                        cornerRadius: Brand.Journal.heardRadius, style: .continuous)
                )
                .accessibilityIdentifier("takes.heard")
        }
    }

    static func differsInWords(_ changes: WordChanges) -> Bool {
        changes.segments.contains { segment in
            segment.kind != .kept && segment.text.contains { $0.isLetter || $0.isNumber }
        }
    }

    static func heard(_ changes: WordChanges) -> AttributedString {
        var text = AttributedString()
        for segment in changes.segments where segment.kind != .added {
            if segment.spaced, !text.characters.isEmpty {
                text.append(AttributedString(" "))
            }
            var run = AttributedString(segment.text)
            if segment.kind == .removed {
                run.strikethroughStyle = .single
                run.foregroundColor = Brand.Color.listening
                run.backgroundColor = Brand.Color.listening.opacity(
                    Brand.Today.learnedWashOpacity)
            }
            text.append(run)
        }
        return text
    }
}
