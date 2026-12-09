import AwaazMeetings
import SwiftUI

// ADR 0011 D378
struct MeetingPanelRow: View {
    let row: MeetingExcerpt.Row
    let isFlagged: Bool
    let isPaused: Bool
    var names = ShortNames([])

    var body: some View {
        switch row.content {
        case .line(let track, let text):
            line(track: track, text: text)
        case .dictation:
            divider
        }
    }

    // ADR 0011 D397
    private func speaker(_ track: Track) -> (shown: String, spoken: String) {
        if track == .you { return ("You", "You") }
        guard let name = row.speaker else { return ("Them", "Them") }
        return (names[name], name)
    }

    private func line(track: Track, text: String) -> some View {
        let speaker = speaker(track)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(speaker.shown)
                .font(Brand.Meeting.speaker)
                .foregroundStyle(
                    track == .you
                        ? Brand.Color.listening
                        : row.speaker == nil ? Brand.Color.textTertiary : Brand.Color.textSecondary
                )
                .lineLimit(1)
                .truncationMode(speaker.shown.contains(" ") ? .middle : .tail)
                .padding(.trailing, Brand.Meeting.speakerGap)
                .frame(width: Brand.Meeting.speakerWidth, alignment: .leading)
            Text(text)
                .font(Brand.Meeting.line)
                .lineSpacing(Brand.Meeting.lineSpacing)
                .foregroundStyle(isPaused ? Brand.Color.textSecondary : Brand.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isFlagged {
                Image(systemName: Brand.Symbol.meetingMark)
                    .font(Brand.Meeting.speaker)
                    .foregroundStyle(Brand.Color.accent)
                    .padding(.leading, Brand.Meeting.flagGap)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(speaker.spoken): \(text)\(isFlagged ? ", marked" : "")")
    }

    private var divider: some View {
        HStack(spacing: Brand.Meeting.flagGap + 2) {
            Rectangle().fill(Brand.Color.hairline).frame(height: 0.5)
            Text("Your dictation, not kept")
                .font(Brand.Meeting.divider)
                .foregroundStyle(Brand.Color.textTertiary)
                .fixedSize()
            Rectangle().fill(Brand.Color.hairline).frame(height: 0.5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
