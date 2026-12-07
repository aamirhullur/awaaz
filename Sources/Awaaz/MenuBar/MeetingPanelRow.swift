import AwaazMeetings
import SwiftUI

// ADR 0011 D378
struct MeetingPanelRow: View {
    let row: MeetingExcerpt.Row
    let isFlagged: Bool
    let isPaused: Bool

    var body: some View {
        switch row.content {
        case .line(let track, let text):
            line(track: track, text: text)
        case .dictation:
            divider
        }
    }

    private func line(track: Track, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(track == .you ? "You" : "Them")
                .font(Brand.Meeting.speaker)
                .foregroundStyle(track == .you ? Brand.Color.listening : Brand.Color.textTertiary)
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
        .accessibilityLabel(
            "\(track == .you ? "You" : "Them"): \(text)\(isFlagged ? ", marked" : "")")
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
