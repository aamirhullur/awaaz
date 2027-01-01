import AwaazStore
import SwiftUI

struct MeetingRowView: View {
    let row: MeetingListRow
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: Brand.Journal.columnGap) {
                VStack(alignment: .leading, spacing: Brand.Spacing.xs + Brand.Spacing.xxs) {
                    Text(row.time)
                        .font(Brand.Journal.time)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                    if row.isRecording {
                        MeetingLiveMark()
                    }
                }
                .frame(width: Brand.Journal.timeColumnWidth, alignment: .leading)
                .padding(.top, Brand.Spacing.xs)
                VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                    if let title = row.title {
                        titled(title)
                    } else {
                        said(in: Brand.Color.textPrimary)
                            .font(Brand.Font.takeText)
                            .lineSpacing(Brand.Journal.textLineSpacing)
                            .lineLimit(Brand.Meetings.previewLines)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, Brand.Journal.textInset)
                    }
                    meta
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Brand.Journal.rowPadding)
            .padding(.vertical, Brand.Journal.rowVerticalPadding)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
                        .fill(Brand.Color.hover)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the meeting")
        .accessibilityIdentifier("meetings.row")
    }

    // ADR 0011 D423
    private func titled(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: Brand.Journal.textLineSpacing) {
            Text(title)
                .font(Brand.Meetings.rowTitle)
                .foregroundStyle(Brand.Color.textPrimary)
                .help(title)
            said(in: Brand.Color.textSecondary)
                .font(Brand.Meetings.rowLine)
        }
        .lineLimit(1)
        .padding(.vertical, Brand.Journal.textInset)
    }

    private func said(in color: Color) -> some View {
        Text(row.preview ?? MeetingListRow.emptyLine(recording: row.isRecording))
            .foregroundStyle(row.preview == nil ? Brand.Color.textTertiary : color)
    }

    private var meta: some View {
        HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            TakeAppIcon(bundleID: row.appBundleID)
            Text(row.appName)
            Text(row.durationLabel)
            if !row.people.isEmpty {
                Text("with \(row.people.formatted(.list(type: .and)))")
                    .truncationMode(.tail)
            }
            if row.state == .interrupted {
                HStack(spacing: Brand.Spacing.xs) {
                    Image(systemName: Brand.Symbol.notLanded)
                    Text("Interrupted")
                }
                .foregroundStyle(Brand.Color.missed)
            }
        }
        .font(Brand.Journal.meta)
        .foregroundStyle(Brand.Color.textTertiary)
        .lineLimit(1)
    }
}

struct MeetingLiveMark: View {
    var body: some View {
        HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs / 2) {
            LiveDot()
            Text("Recording")
                .font(Brand.Meetings.liveLabel)
                .foregroundStyle(Brand.Color.listening)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meetings.live")
    }
}

struct LiveDot: View {
    var body: some View {
        Circle()
            .fill(Brand.Color.listening)
            .frame(width: Brand.Meetings.liveDot, height: Brand.Meetings.liveDot)
    }
}
