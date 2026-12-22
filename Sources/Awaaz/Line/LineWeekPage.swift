import SwiftUI

// ADR 0011 D404
struct LineWeekPage: View {
    let line: LineModel

    var body: some View {
        let promises = line.promises(on: line.days)
        let calls = line.days.flatMap(\.calls).sorted { $0.start > $1.start }
        let open = promises.count { !line.done.contains($0.id) }
        LinePage(line: line, hasSide: !promises.isEmpty && !calls.isEmpty) {
            LineHead(title: title(open: open, promises: promises.count), lead: lead) {}
        } main: {
            if promises.isEmpty {
                ForEach(calls) { LineCallEntry(call: $0, line: line) }
            } else {
                VStack(alignment: .leading, spacing: Brand.Line.sideGap) {
                    ForEach(promises) { LinePromiseRow(promise: $0, line: line, showsDay: true) }
                }
            }
        } side: {
            LineSideHeading(title: "Calls")
            VStack(alignment: .leading, spacing: Brand.Line.sideGap) {
                ForEach(calls) { LineWeekCall(call: $0, line: line) }
            }
        }
    }

    private func title(open: Int, promises: Int) -> String {
        guard promises > 0 else { return line.week.contains(line.today) ? "This week" : "The week" }
        if open == 0 { return "Everything you said you would do is done" }
        return open == 1
            ? "1 thing you said you would do" : "\(open) things you said you would do"
    }

    private var lead: String? {
        LineModel.count(
            calls: line.days.map(\.calls.count).reduce(0, +),
            takes: line.days.map(\.talks.count).reduce(0, +))
    }
}

private struct LineWeekCall: View {
    let call: LineCall
    let line: LineModel

    var body: some View {
        Button {
            line.open(.call(call.id))
        } label: {
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                Text(call.title)
                    .font(Brand.Line.sideText)
                    .foregroundStyle(Brand.Color.textPrimary)
                Text(about)
                    .font(Brand.Journal.meta)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { line.hovered = $0 ? .call(call.id) : nil }
        .accessibilityIdentifier("line.weekCall")
    }

    private var about: String {
        let when = call.start.formatted(.dateTime.weekday(.wide).hour().minute())
        return call.company.map { "\(when), with \($0)" } ?? when
    }
}
