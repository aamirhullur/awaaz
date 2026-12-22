import SwiftUI

// ADR 0011 D404
struct LineCrumbs: View {
    let line: LineModel
    var isNarrow = false

    var body: some View {
        HStack(spacing: 0) {
            crumb(weekTitle, isHere: line.place == .week && !line.isAsking) { line.go(to: .week) }
                .help("See the week")
                .accessibilityIdentifier("line.week")
            if line.place != .week {
                arrow
                crumb(dayTitle, isHere: line.place == .day && !line.isAsking) {
                    line.go(to: .day)
                }
                .help("See the day")
                .accessibilityIdentifier("line.day")
            }
            if let title {
                arrow
                crumb(title, isHere: !line.isAsking) {
                    if line.isAsking { line.go(to: line.place) }
                }
                .accessibilityIdentifier("line.here")
            }
            if line.place == .day || line.place == .week, !line.isAsking {
                let step = line.place == .week ? "week" : "day"
                HStack(spacing: 0) {
                    turn("Previous \(step)", Brand.Symbol.previousDay, by: -1)
                    turn("Next \(step)", Brand.Symbol.nextDay, by: 1)
                        .disabled(!line.canTurnForward)
                }
                .padding(.leading, Brand.Spacing.xs)
                // ADR 0011 D416
                if line.shownDay != line.today {
                    crumb("Today", isHere: false) { line.go(to: .day, day: line.today) }
                        .help("Back to today")
                        .accessibilityIdentifier("line.today")
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func crumb(
        _ title: String, isHere: Bool, go: @escaping () -> Void
    ) -> some View {
        Button(title, action: go)
            .buttonStyle(LineCrumbStyle(isHere: isHere))
            .accessibilityAddTraits(isHere ? .isSelected : [])
    }

    private var arrow: some View {
        Image(systemName: Brand.Symbol.crumb)
            .font(Brand.Line.crumbArrow)
            .foregroundStyle(Brand.Color.textTertiary)
            .accessibilityHidden(true)
    }

    private func turn(_ title: String, _ symbol: String, by days: Int) -> some View {
        Button(title, systemImage: symbol) { line.turn(by: days) }
            .buttonStyle(.awaazIcon)
            .help(title)
    }

    private var title: String? {
        switch line.place {
        case .week, .day: nil
        case .call:
            Self.short(
                line.focused?.title ?? "Call",
                to: isNarrow ? Brand.Line.titleCrumbNarrow : Brand.Line.titleCrumb)
        case .words: Page.dictionary.title
        case .privacy: "Privacy"
        case .settings: "Settings"
        }
    }

    // ADR 0011 D404
    static func short(_ title: String, to most: Int) -> String {
        guard title.count > most else { return title }
        let kept = title.prefix(most - 3)
        return kept.trimmingCharacters(in: .whitespaces) + "..."
    }

    private var dayTitle: String {
        line.shownDay.formatted(
            isNarrow
                ? .dateTime.weekday(.abbreviated).month(.abbreviated).day()
                : .dateTime.weekday(.wide).month(.wide).day())
    }

    private var weekTitle: String {
        guard let first = line.days.first?.day, let last = line.days.last?.day else { return "" }
        return Self.weekTitle(
            from: first, to: last, calendar: AppClock.calendar,
            month: isNarrow ? .abbreviated : .wide)
    }

    // ADR 0011 D404
    static func weekTitle(
        from first: Date, to last: Date, calendar: Calendar,
        month: Date.FormatStyle.Symbol.Month = .wide
    ) -> String {
        let start = first.formatted(.dateTime.month(month).day())
        let isOneMonth = calendar.isDate(first, equalTo: last, toGranularity: .month)
        let end =
            isOneMonth
            ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(month).day())
        return "\(start) to \(end)"
    }
}

struct LineTools: View {
    let line: LineModel
    let find: () -> Void
    @Environment(\.appFlavor) private var flavor

    var body: some View {
        HStack(spacing: Brand.Spacing.xs) {
            if let tag = flavor.tag {
                FlavorTag(tag: tag)
            }
            // ADR 0011 D410
            if line.place.isOnTheLine {
                tool("Find", isHere: line.isAsking, go: find)
                    .keyboardShortcut("f")
                    .accessibilityIdentifier("line.find")
            }
            tool(Page.dictionary.title, isHere: line.place == .words) { line.go(to: .words) }
                .accessibilityIdentifier("line.words")
            tool("Privacy", isHere: line.place == .privacy) { line.go(to: .privacy) }
                .accessibilityIdentifier("line.privacy")
            tool("Settings", isHere: line.place == .settings) { line.go(to: .settings) }
                .accessibilityIdentifier("line.settings")
        }
        .fixedSize()
    }

    private func tool(
        _ title: String, isHere: Bool, go: @escaping () -> Void
    ) -> some View {
        Button(title, action: go)
            .buttonStyle(LineCrumbStyle(isHere: isHere))
            .accessibilityAddTraits(isHere ? .isSelected : [])
    }
}

struct LineCrumbStyle: ButtonStyle {
    var isHere = false

    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration, isHere: isHere)
    }

    private struct Styled: View {
        let configuration: Configuration
        let isHere: Bool
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(
                cornerRadius: Brand.Line.crumbRadius, style: .continuous)
            configuration.label
                .font(isHere ? Brand.Line.crumbHere : Brand.Line.crumb)
                .foregroundStyle(
                    isHere || isHovered ? Brand.Color.textPrimary : Brand.Color.textSecondary
                )
                .padding(Brand.Line.crumbPadding)
                .background(
                    configuration.isPressed
                        ? Brand.Color.selection : isHovered ? Brand.Color.hover : .clear, in: shape
                )
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}
