import SwiftUI

// ADR 0017 D64
struct CalendarAddRows: View {
    let model: CalendarModel

    var body: some View {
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
                1, isDone: waits, title: "Sign in to it in System Settings", isNext: true,
                detail:
                    "Click Add Account and type your email, or choose from the list, where Microsoft 365 is called Exchange. Leave Calendars on."
            ) {
                Button("Open Internet Accounts") { model.openAccounts() }
                    .buttonStyle(AwaazButtonStyle(kind: waits ? .secondary : .primary))
                    .accessibilityIdentifier("settings.calendar.accounts")
            }
            step(
                2, isDone: false, title: "Come back here", isNext: waits,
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
        _ number: Int, isDone: Bool, title: String, isNext: Bool, detail: String,
        @ViewBuilder trailing: () -> some View
    ) -> some View {
        HStack(spacing: Brand.CalendarCard.stepGap) {
            ZStack {
                if isDone {
                    Image(systemName: Brand.Symbol.copied)
                        .foregroundStyle(Brand.Color.onAccent)
                        .accessibilityLabel("Done")
                } else {
                    Text(number.formatted())
                        .foregroundStyle(Brand.Color.textPrimary)
                }
            }
            .font(Brand.CalendarCard.account)
            .frame(width: Brand.CalendarCard.stepNumber, height: Brand.CalendarCard.stepNumber)
            .background(isDone ? Brand.Color.success : Brand.Color.wellDeep, in: Circle())
            .animation(Brand.CalendarCard.stepDone, value: isDone)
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let time = AppClock.now(or: timeline.date).timeIntervalSinceReferenceDate
            HStack(spacing: Brand.WaitingWave.gap) {
                ForEach(0..<Brand.WaitingWave.bars, id: \.self) { bar in
                    Capsule()
                        .fill(Brand.Color.listening)
                        .frame(
                            width: Brand.WaitingWave.barWidth, height: Brand.WaitingWave.height
                        )
                        .scaleEffect(
                            y: reduceMotion ? 1 : Brand.WaitingWave.scale(of: bar, at: time))
                }
            }
        }
        .accessibilityLabel("Waiting")
    }
}
