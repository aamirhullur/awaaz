import SwiftUI

// ADR 0017 D61
struct CalendarNextRow: View {
    let next: NextCall
    let now: Date
    let accounts: [CalendarAccount]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .id(next)
                .transition(Brand.Motion.rowTransition(reduceMotion: reduceMotion))
        }
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.vertical, Brand.CalendarCard.nextVerticalPadding)
        .frame(
            maxWidth: .infinity, minHeight: Brand.CalendarCard.nextMinHeight, alignment: .topLeading
        )
        .background(
            Brand.Color.inset,
            in: RoundedRectangle(cornerRadius: Brand.CalendarCard.nextRadius, style: .continuous)
        )
        .animation(
            Brand.Motion.animation(
                Brand.Motion.stateSwap, Brand.Motion.Reduced.stateSwap, reduceMotion: reduceMotion),
            value: next
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.calendar.next")
        .padding(.horizontal, Brand.Card.rowPadding)
        .padding(.bottom, Brand.Spacing.md)
    }

    @ViewBuilder private var content: some View {
        switch next {
        case .unread:
            Color.clear.frame(height: 0)
        case .everyCalendarOff:
            nothing(
                "Every calendar is off", "Turn one on below and its next meeting shows here.")
        case .nothingAhead:
            nothing(
                "No calls in the next 7 days",
                "The calendars below are connected. Your next meeting with other people shows here."
            )
        case .overlapping:
            nothing(
                "Your next meetings overlap",
                "With two at one time, Awaaz may not know which one your call is, and then gives it no title. Turning off a calendar you do not need can help."
            )
        case .meeting(let meeting):
            self.meeting(meeting)
        }
    }

    private func nothing(_ title: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            time("--:--")
                .foregroundStyle(Brand.Color.textTertiary)
                .accessibilityHidden(true)
                .frame(width: Brand.Journal.timeColumnWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                self.title(title)
                self.note(note)
            }
        }
    }

    private func meeting(_ meeting: NextCall.Meeting) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                time(meeting.start.formatted(date: .omitted, time: .shortened))
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(NextCall.howSoon(meeting.start, from: now, calendar: AppClock.calendar))
                    .font(Brand.CalendarCard.small)
                    .foregroundStyle(Brand.Color.textSecondary)
            }
            .frame(width: Brand.Journal.timeColumnWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                    title(meeting.title ?? "No title")
                        .help(meeting.title ?? "")
                    if let people = NextCall.with(meeting.people) {
                        Text(people)
                            .font(Brand.Font.settingsBody)
                            .foregroundStyle(Brand.Color.textPrimary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(meeting.people.formatted(.list(type: .and)))
                    }
                }
                note(
                    NextCall.promise(
                        titled: meeting.title != nil, invited: meeting.invited,
                        people: meeting.people.count))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let source = accounts.flatMap(\.calendars).first(where: {
                $0.id == meeting.calendarID
            }) {
                HStack(spacing: Brand.CalendarCard.sourceGap) {
                    CalendarSquare(color: source.color)
                    CappedWidth(cap: Brand.CalendarCard.sourceWidth) {
                        Text(source.name)
                            .font(Brand.Card.note)
                            .foregroundStyle(Brand.Color.textSecondary)
                            .lineLimit(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .help(source.name)
                .frame(minHeight: Brand.CalendarCard.nextLine)
                .padding(.leading, Brand.Spacing.md)
            }
        }
    }

    private func time(_ text: String) -> some View {
        Text(text)
            .font(Brand.Font.mono)
            .lineLimit(1)
            .frame(minHeight: Brand.CalendarCard.nextLine)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(Brand.CalendarCard.title)
            .foregroundStyle(Brand.Color.textPrimary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Brand.Card.note)
            .foregroundStyle(Brand.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct CalendarSquare: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: Brand.CalendarCard.squareRadius, style: .continuous)
            .fill(color)
            .frame(width: Brand.CalendarCard.square, height: Brand.CalendarCard.square)
            .accessibilityHidden(true)
    }
}
