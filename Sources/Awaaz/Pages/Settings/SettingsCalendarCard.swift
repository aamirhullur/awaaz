import AwaazCore
import SwiftUI

// ADR 0017 D62
struct SettingsCalendarCard: View {
    @Environment(AppState.self) private var appState

    static let reads =
        "Awaaz reads the title, time, people and call link of your meetings to name your calls. It only reads, and it all stays on this Mac."
    static let refusal =
        "Awaaz is not allowed to see your calendar, so calls are kept without their calendar title or guests. To change that, turn on Awaaz under Calendars."
    static let addOnly =
        "Awaaz may add events to your calendar but not read them, so calls are kept without their calendar title or guests. To change that, choose Full Access for Awaaz under Calendars."
    static let leftOut =
        "Birthdays, holidays and calendars you can only view are left out, since a call is never named from them."

    var body: some View {
        let _ = BenchCount.hit("SettingsCalendarCard")
        AwaazCard {
            switch appState.calendarAccess {
            case .undecided:
                CalendarAskRows()
            case .addOnly:
                refused(Self.addOnly)
            case .denied:
                refused(Self.refusal)
            case .granted:
                rows
            }
        }
    }

    static func detail(_ text: String) -> Text {
        Text(text).foregroundStyle(Brand.Color.textSecondary)
    }

    static func note(_ text: String) -> some View {
        Text(text)
            .font(Brand.Card.note)
            .foregroundStyle(Brand.Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Brand.Card.rowPadding)
            .padding(.bottom, Brand.CalendarCard.noteBottom)
    }

    private func refused(_ why: String) -> some View {
        SettingRow("Calendar", detail: Self.detail(why)) {
            Button("Open System Settings") { appState.calendars.openPrivacy() }
                .buttonStyle(.awaaz)
                .accessibilityIdentifier("settings.calendar.privacy")
        }
    }

    private var rows: some View {
        let model = appState.calendars
        let off = appState.settings.calendarsOff
        return TimelineView(.everyMinute) { timeline in
            let now = AppClock.now(or: timeline.date)
            let week = model.week(at: now, off: off)
            VStack(spacing: 0) {
                SettingRow("Calendar", detail: Self.detail(Self.reads)) { EmptyView() }
                if let week, !model.accounts.isEmpty {
                    CalendarNextRow(next: week.next, now: now, accounts: model.accounts)
                    AwaazCardDivider()
                    CalendarList(
                        accounts: model.accounts, arrived: model.arrived, counts: week.counts,
                        off: off, turn: { turn($0, on: $1) }, query: "")
                    Self.note(Self.leftOut)
                        .padding(.top, Brand.Spacing.xs)
                }
                if model.hasRead {
                    AwaazCardDivider()
                    CalendarAddRows(model: model)
                }
            }
            // ADR 0017 D63
            .onChange(of: now) { _, now in model.keepUp(with: now) }
        }
        .task { await model.follow() }
    }

    private func turn(_ calendarID: String, on: Bool) {
        if on {
            appState.settings.calendarsOff.remove(calendarID)
        } else {
            appState.settings.calendarsOff.insert(calendarID)
        }
    }
}

// ADR 0017 D67
private struct CalendarAskRows: View {
    @Environment(AppState.self) private var appState

    static let foot =
        "Works with every account in your Mac's Calendar app: Google, iCloud, Microsoft 365 and most others. If yours is not there yet, you can add it in the next step. macOS asks once and calls it full access. Awaaz never changes an event."

    var body: some View {
        let _ = BenchCount.hit("CalendarAskRows")
        SettingRow(
            "Calendar", detail: SettingsCalendarCard.detail(SettingsCalendarCard.reads)
        ) {
            Button("Use My Calendar") {
                Task.immediate { await appState.askForCalendar() }
            }
            .buttonStyle(.awaazPrimary)
            .accessibilityIdentifier("settings.calendar.use")
        }
        BeforeAfter {
            half("Now", first: Text("Zoom call"), second: "Speaker 2")
                .foregroundStyle(Brand.Color.textSecondary)
            Image(systemName: Brand.Symbol.becomes)
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
            half(
                "With your calendar", first: Text("Roadmap review").fontWeight(.semibold),
                second: "Nora"
            )
            .foregroundStyle(Brand.Color.textPrimary)
        }
        .font(Brand.Font.settingsBody)
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.Spacing.md)
        .background(
            Brand.Color.inset,
            in: RoundedRectangle(cornerRadius: Brand.CalendarCard.nextRadius, style: .continuous)
        )
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.bottom, Brand.Spacing.md)
        .accessibilityElement(children: .combine)
        SettingsCalendarCard.note(Self.foot)
    }

    private func half(_ label: String, first: Text, second: String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
            Text(label)
                .font(Brand.CalendarCard.small)
                .foregroundStyle(Brand.Color.textSecondary)
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                first
                Text(second)
            }
        }
        .lineLimit(1)
    }
}

// ADR 0017 D67
private struct BeforeAfter: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = zip(subviews, columns(in: width)).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        for (subview, column) in zip(subviews, columns(in: bounds.width)) {
            subview.place(
                at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                proposal: ProposedViewSize(width: column, height: nil))
            x += column
        }
    }

    private func columns(in width: CGFloat) -> [CGFloat] {
        let arrow = Brand.CalendarCard.arrowColumn
        let share = Brand.CalendarCard.afterShare
        let before = max(0, width - arrow) / (1 + share)
        return [before, arrow, before * share]
    }
}
