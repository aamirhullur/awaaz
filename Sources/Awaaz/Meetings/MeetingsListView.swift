import SwiftUI

struct MeetingsListView: View {
    let model: MeetingsModel

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.hasMeetings {
                list
            } else {
                MeetingsEmptyView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .flavorTitle(Page.meetings.title)
        .journalError(model.error)
    }

    // ADR 0011 D398
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            titled(starts: .sideBySide)
            titled(starts: .stacked)
        }
        .padding(.horizontal, Brand.Window.pageMargin)
        .padding(.top, Brand.PageHeader.top)
        .overlay(alignment: .bottom) {
            if model.hasMeetings { Divider() }
        }
    }

    private func titled(starts: MeetingStartButton.Arrangement) -> some View {
        PageHeader(Page.meetings.title, subtitle: model.hasMeetings ? Text(count) : nil) {
            MeetingStartButton(arrangement: starts)
        }
    }

    private var count: String {
        let count = model.rows.count
        let more = model.hasOlder ? "+" : ""
        return count == 1 ? "1 meeting" : "\(count.formatted())\(more) meetings"
    }

    private var list: some View {
        List {
            ForEach(model.sections) { section in
                Group {
                    JournalDayHeading(
                        title: section.title, count: section.rows.count, noun: "meeting")
                    ForEach(section.rows) { row in
                        MeetingRowView(row: row) { model.open(row.id) }
                            .onAppear {
                                if row.id == model.rows.last?.id { model.loadOlder() }
                            }
                    }
                }
                .journalRow()
            }
        }
        .journalList()
        .accessibilityIdentifier("meetings.list")
    }
}
