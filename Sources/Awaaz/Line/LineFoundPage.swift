import SwiftUI

// ADR 0011 D410
struct LineFoundPage: View {
    let line: LineModel

    var body: some View {
        let finder = LineFinder(line.query)
        LinePage(line: line, hasSide: false) {
            LineHead(title: title, lead: lead) {}
        } main: {
            ForEach(line.hits) { hit in
                LineHitRow(
                    hit: hit, text: finder.marked(hit.text), isLit: line.lit == hit.spot
                ) { line.open(hit) }
            }
        } side: {
            EmptyView()
        }
    }

    private var title: String {
        switch (line.search, line.hits.count) {
        case (.idle, 0), (.running, 0): "Looking..."
        case (.failed, 0): "Not found so far"
        case (.done, 0), (.full, 0): "Nobody said that"
        case (.full, _): "Said more than \(Brand.Line.mostFound) times"
        case (_, 1): "Said once"
        case (_, let count): "Said \(count) times"
        }
    }

    private var lead: String {
        if line.hits.isEmpty {
            return switch line.search {
            case .idle, .running: "Everything you said or heard is being searched."
            case .failed: "Not everything could be searched."
            case .done, .full: "Try fewer words."
            }
        }
        if line.search == .full { return "The newest are first. One more word narrows it down." }
        return switch line.hits.count(where: { line.holds($0.at) }) {
        case 0: "None of them in the week on the line."
        case 1: "The dot on the line shows when."
        default: "The dots on the line show when."
        }
    }
}

private struct LineHitRow: View {
    let hit: LineHit
    let text: AttributedString
    let isLit: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Journal.columnGap) {
                VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                    Text(day)
                    Text(hit.at.formatted(date: .omitted, time: .shortened))
                }
                .font(Brand.Journal.time)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .fixedSize()
                .frame(width: Brand.Line.timeWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                    Text(hit.who)
                        .font(Brand.Journal.meta)
                        .foregroundStyle(Brand.Color.textTertiary)
                    if let before = hit.before {
                        Text(before)
                            .font(Brand.Line.picked)
                            .foregroundStyle(Brand.Color.textTertiary)
                            .lineLimit(1)
                    }
                    Text(text)
                        .font(Brand.Font.takeText)
                        .lineSpacing(Brand.Journal.textLineSpacing)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Brand.Journal.rowPadding)
            .padding(.vertical, Brand.Journal.rowVerticalPadding)
            .background(
                isLit ? Brand.Color.picked : isHovered ? Brand.Color.hover : .clear, in: shape
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -Brand.Journal.rowPadding)
        .onHover { isHovered = $0 }
        .accessibilityIdentifier("line.hit")
    }

    private var day: String {
        let week = AppClock.calendar.dateInterval(of: .weekOfYear, for: AppClock.now)
        let isNear = week.map { hit.at >= $0.start && hit.at < $0.end }
        if isNear == true { return hit.at.formatted(.dateTime.weekday(.wide)) }
        let isThisYear = AppClock.calendar.isDate(
            hit.at, equalTo: AppClock.now, toGranularity: .year)
        return isThisYear
            ? hit.at.formatted(.dateTime.month(.abbreviated).day())
            : hit.at.formatted(.dateTime.month(.abbreviated).year())
    }
}
