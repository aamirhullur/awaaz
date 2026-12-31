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
        .meetingsError(model.error)
    }

    // ADR 0011 D398
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            titled(starts: HStackLayout(alignment: .top, spacing: Brand.PageHeader.actionsGap))
            titled(starts: VStackLayout(alignment: .trailing, spacing: Brand.PageHeader.actionsGap))
        }
        .padding(.horizontal, Brand.Window.pageMargin)
        .padding(.top, Brand.PageHeader.top)
        .overlay(alignment: .bottom) {
            if model.hasMeetings { Divider() }
        }
    }

    private func titled(starts: some Layout) -> some View {
        PageHeader(Page.meetings.title, subtitle: model.hasMeetings ? Text(count) : nil) {
            MeetingStartButton(arrangement: AnyLayout(starts))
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
                    dayHeading(section)
                    ForEach(section.rows) { row in
                        MeetingRowView(row: row) { model.open(row.id) }
                            .onAppear {
                                if row.id == model.rows.last?.id { model.loadOlder() }
                            }
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(
                    EdgeInsets(top: 0, leading: Self.inset, bottom: 0, trailing: Self.inset))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.vertical, Brand.Spacing.sm, for: .scrollContent)
        .background { ListSelectionHighlightOff() }
        .environment(\.defaultMinListRowHeight, Brand.Journal.quietHeight)
        .accessibilityIdentifier("meetings.list")
    }

    private func dayHeading(_ section: MeetingSection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Spacing.sm + Brand.Spacing.xxs) {
            Text(section.title)
                .font(Brand.Journal.dayHeading)
                .foregroundStyle(Brand.Color.textPrimary)
            Text(section.rows.count == 1 ? "1 meeting" : "\(section.rows.count) meetings")
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textTertiary)
        }
        .padding(.leading, Brand.Journal.rowPadding)
        .padding(.top, Brand.Spacing.md)
        .padding(.bottom, Brand.Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private static let inset =
        Brand.Window.pageMargin - Brand.Journal.rowPadding - Brand.Window.listMargin
}

extension View {
    func meetingsError(_ error: String?) -> some View {
        safeAreaInset(edge: .bottom) {
            if let error {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(2)
                    .padding(Brand.Spacing.sm)
            }
        }
    }
}
