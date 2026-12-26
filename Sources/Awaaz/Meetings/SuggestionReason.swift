import SwiftUI

// ADR 0011 D421
struct SuggestionReason: View {
    let suggestion: SpeakerSuggestion
    let speaker: String
    @State private var isHovered = false

    var body: some View {
        let _ = BenchCount.hit("SuggestionReason")
        VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm) {
                question
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Use", action: suggestion.accept)
                    .buttonStyle(.awaaz)
                    .accessibilityLabel("Name \(speaker) as \(suggestion.name)")
                    .accessibilityIdentifier("meetings.rename.suggestion")
            }
            if suggestion.suggested.reason != .soundsLike { reason }
        }
        .font(Brand.Font.historyMeta)
        .foregroundStyle(Brand.Color.textSecondary)
    }

    private var question: Text {
        suggestion.suggested.reason == .soundsLike
            ? Text("Sounds like \(suggestion.name)")
            : Text("\(suggestion.name)?").foregroundStyle(Brand.Color.textPrimary)
    }

    @ViewBuilder private var reason: some View {
        let why = Text(Self.marked(suggestion.suggested))
        if let show = suggestion.show {
            Button(action: show) {
                why
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background {
                        RoundedRectangle(
                            cornerRadius: Brand.Meetings.nameWashRadius, style: .continuous
                        )
                        .fill(isHovered ? Brand.Color.hover : Color.clear)
                        .padding(.horizontal, -Brand.Meetings.nameWash)
                    }
            }
            .buttonStyle(SpeakerSuggestionStyle())
            .onHover { isHovered = $0 }
            .animation(Brand.Motion.fade, value: isHovered)
            .help("Show this line in the meeting")
            .accessibilityLabel(suggestion.why)
            .accessibilityHint("Shows this line in the meeting")
            .accessibilityIdentifier("meetings.rename.reason")
        } else {
            why
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("meetings.rename.reason")
        }
    }

    static func marked(_ suggested: SuggestedName) -> AttributedString {
        var why = AttributedString(suggested.why)
        if let words = suggested.words, let range = why.range(of: "\"\(words)\"") {
            why[range].foregroundColor = Brand.Color.accent
        }
        return why
    }
}
