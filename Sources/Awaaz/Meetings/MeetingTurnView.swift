import SwiftUI

struct MeetingTurnView: View {
    let turn: MeetingConversation.Turn
    var isRevealed = false
    var highlighting = ""
    var voiceLines = 0
    var canRename = false
    var suggestion: SpeakerSuggestion?
    var rename: ((String) -> Void)?
    @State private var isRenaming = false

    var body: some View {
        let _ = BenchCount.hit("MeetingTurnView")
        HStack(alignment: .firstTextBaseline, spacing: Brand.Journal.columnGap) {
            Text(MeetingConversation.clock(turn.start))
                .font(Brand.Journal.time)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .frame(width: Brand.Journal.timeColumnWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                speaker
                    .font(Brand.Meetings.speaker)
                    .foregroundStyle(
                        turn.voice == .you ? Brand.Color.listening : Brand.Color.textSecondary
                    )
                    .lineLimit(1)
                Text(text)
                    .font(Brand.Font.takeText)
                    .lineSpacing(Brand.Journal.textLineSpacing)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Brand.Journal.rowPadding)
        .padding(.vertical, Brand.Meetings.turnPadding)
        .background {
            if isRevealed {
                RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
                    .fill(Brand.Color.picked)
            }
        }
        .contentShape(Rectangle())
        // ADR 0011 D372
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(of: turn))
        .accessibilityActions {
            if rename != nil, canRename {
                Button("Rename \(turn.speaker)") { isRenaming = true }
            }
        }
        .accessibilityIdentifier("meetings.turn")
    }

    // ADR 0011 D373
    @ViewBuilder private var speaker: some View {
        if let rename {
            SpeakerNameButton(
                name: turn.speaker, isEveryoneElse: turn.voice == .them, lines: voiceLines,
                canRename: canRename,
                isRenaming: $isRenaming, suggestion: suggestion, rename: rename)
        } else {
            Text(turn.speaker)
        }
    }

    static func label(of turn: MeetingConversation.Turn) -> String {
        "\(turn.speaker), \(MeetingConversation.clock(turn.start)), \(turn.text)"
    }

    // ADR 0011 D362
    private var text: AttributedString {
        var text = AttributedString(turn.text)
        let query = highlighting.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return text }
        var searchFrom = text.startIndex
        while let range = text[searchFrom...].range(
            of: query, options: [.caseInsensitive, .diacriticInsensitive])
        {
            text[range].backgroundColor = Brand.Color.listening.opacity(Brand.Meetings.foundOpacity)
            searchFrom = range.upperBound
        }
        return text
    }
}
