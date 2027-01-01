import SwiftUI

struct MeetingsEmptyView: View {
    var body: some View {
        EmptyPage(title: "No meetings yet") {
            Text(Self.body)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Brand.Meetings.emptyBodyWidth)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meetings.empty")
    }

    static let body =
        "On a call, press Record above or choose it from awaaz in the menu bar.\nWhat is said lands here as text. No audio is kept."
}
