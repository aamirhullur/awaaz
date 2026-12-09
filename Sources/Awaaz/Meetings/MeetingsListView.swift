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
        .safeAreaInset(edge: .bottom) {
            if let error = model.error {
                Text(error)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(2)
                    .padding(Brand.Spacing.sm)
            }
        }
    }

    @ViewBuilder private var header: some View {
        if model.hasMeetings {
            withStart {
                VStack(alignment: .leading, spacing: Brand.Journal.subtitleGap) {
                    Text(Page.meetings.title)
                        .font(Brand.Journal.title)
                        .tracking(Brand.Journal.titleTracking)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(count)
                        .font(Brand.PageHeader.subtitle)
                        .monospacedDigit()
                        .foregroundStyle(Brand.Color.textSecondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("page.subtitle")
                }
            }
            .padding(.horizontal, Brand.Window.pageMargin)
            .padding(.top, Brand.PageHeader.top)
            .padding(.bottom, Brand.Journal.headerBottom)
            .overlay(alignment: .bottom) { Divider() }
        } else {
            withStart { PageHeader(Page.meetings.title) }
                .padding(.horizontal, Brand.Window.pageMargin)
                .padding(.top, Brand.PageHeader.top)
        }
    }

    // ADR 0011 D398
    private func withStart<Title: View>(@ViewBuilder _ title: () -> Title) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            title()
                .fixedSize()
            Spacer(minLength: Brand.Spacing.lg)
            MeetingStartButton()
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
