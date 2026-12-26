import SwiftUI

// ADR 0011 D386
struct SavedCard: View {
    let saved: SavedMeeting
    var open: () -> Void = {}

    var body: some View {
        let _ = BenchCount.hit("SavedCard")
        HStack(spacing: Brand.Meeting.cardGap) {
            Image(systemName: Brand.Symbol.meetingSaved)
                .resizable()
                .symbolRenderingMode(.palette)
                .foregroundStyle(Brand.Color.onAccent, Brand.Color.success)
                .frame(width: Brand.Meeting.checkSize, height: Brand.Meeting.checkSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Brand.Meeting.cardTextGap) {
                Text("Saved")
                    .font(Brand.Meeting.title)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(saved.summary)
                    .font(Brand.Meeting.cardDetail)
                    .foregroundStyle(Brand.Color.textSecondary)
                // ADR 0017 D53
                if let reason = saved.reason {
                    Text(reason)
                        .font(Brand.Meeting.cardDetail)
                        .foregroundStyle(Brand.Color.textSecondary)
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("meeting.saved.summary")
            Spacer(minLength: Brand.Meeting.cardButtonGap)
            Button("Open", action: open)
                .buttonStyle(AwaazButtonStyle(kind: .primary, size: .small))
                .fixedSize()
                .accessibilityHint("Shows the meeting")
        }
        .padding(.horizontal, Brand.Meeting.padding)
        .padding(.top, Brand.Meeting.padding)
        .padding(.bottom, Brand.Meeting.cardPaddingBottom)
        .frame(width: Brand.Meeting.cardWidth)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting.saved")
    }
}
