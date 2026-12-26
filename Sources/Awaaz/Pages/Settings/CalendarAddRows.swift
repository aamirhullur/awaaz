import SwiftUI

// ADR 0017 D64
struct CalendarAddRows: View {
    let model: CalendarModel

    var body: some View {
        let _ = BenchCount.hit("CalendarAddRows")
        if model.adding == nil {
            let offer = Self.offer(Set(model.accounts.map(\.kind)))
            SettingRow(offer.title, detail: SettingsCalendarCard.detail(offer.detail)) {
                Button("Add Account...") { model.addAccount() }
                    .buttonStyle(.awaaz)
                    .accessibilityIdentifier("settings.calendar.add")
            }
        } else {
            steps
        }
    }

    // ADR 0017 D66
    static func offer(_ kinds: Set<CalendarAccount.Kind>) -> (title: String, detail: String) {
        let works =
            "Google, Microsoft 365 and most others work, even if you use them in a browser or in Outlook."
        if kinds.isEmpty || kinds.contains(.other) {
            return (
                "Missing a calendar?", "Add its account to this Mac and it shows here. \(works)"
            )
        }
        let listed = kinds == [.iCloud] ? "Only iCloud is listed so far. " : ""
        return (
            "Are your meetings in another account?",
            "\(listed)Add that account to this Mac and it shows here. \(works)"
        )
    }

    private var steps: some View {
        let waits = model.isWaiting
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Brand.Spacing.md) {
                Text("Add an account in two steps")
                    .font(Brand.Card.rowTitle)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Cancel") { model.stopAdding() }
                    .buttonStyle(.awaazSmall)
                    .accessibilityIdentifier("settings.calendar.cancel")
            }
            .padding(.top, Brand.Card.rowVerticalPadding)
            .padding(.bottom, Brand.Spacing.xs)
            step(
                1, title: "Sign in to it in System Settings", isNext: true,
                detail:
                    "Click Add Account and type your email, or choose from the list, where Microsoft 365 is called Exchange. If your account is already there, click it and turn on Calendars."
            ) {
                Button("Open Internet Accounts") { model.openAccounts() }
                    .buttonStyle(AwaazButtonStyle(kind: waits ? .secondary : .primary))
                    .accessibilityIdentifier("settings.calendar.accounts")
            }
            step(
                2, title: "Come back here", isNext: waits,
                detail: waits
                    ? "Waiting for the new account. It shows here by itself."
                    : "The new calendars show here by themselves."
            ) {
                if waits { WaitingWave() }
            }
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.bottom, Brand.Spacing.md)
    }

    private func step(
        _ number: Int, title: String, isNext: Bool, detail: String,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(spacing: Brand.CalendarCard.stepGap) {
            Text(number.formatted())
                .font(Brand.CalendarCard.account)
                .foregroundStyle(Brand.Color.textPrimary)
                .frame(width: Brand.CalendarCard.stepNumber, height: Brand.CalendarCard.stepNumber)
                .background(Brand.Color.wellDeep, in: Circle())
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(title)
                    .font(isNext ? Brand.Card.rowTitle : Brand.Font.settingsBody)
                    .foregroundStyle(isNext ? Brand.Color.textPrimary : Brand.Color.textSecondary)
                SettingsCalendarCard.detail(detail)
                    .font(Brand.Card.rowDetail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.vertical, Brand.CalendarCard.stepPadding)
        .accessibilityElement(children: .contain)
    }
}

// ADR 0017 D64
struct WaitingWave: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasRested = false

    var body: some View {
        let _ = BenchCount.hit("WaitingWave")
        let isStill = reduceMotion || hasRested
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isStill)) { timeline in
            let time = AppClock.now(or: timeline.date).timeIntervalSinceReferenceDate
            HStack(spacing: Brand.WaitingWave.gap) {
                ForEach(0..<Brand.WaitingWave.bars, id: \.self) { bar in
                    Capsule()
                        .fill(Brand.Color.listening)
                        .frame(
                            width: Brand.WaitingWave.barWidth, height: Brand.WaitingWave.height
                        )
                        .scaleEffect(y: isStill ? 1 : Brand.WaitingWave.scale(of: bar, at: time))
                }
            }
        }
        .accessibilityLabel("Waiting")
        .task {
            try? await Task.sleep(for: Brand.WaitingWave.longest)
            guard !Task.isCancelled else { return }
            hasRested = true
        }
    }
}
