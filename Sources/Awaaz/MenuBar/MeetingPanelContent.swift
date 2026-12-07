import AppKit
import AwaazCore
import AwaazMeetings
import SwiftUI

// ADR 0011 D378
struct MeetingPanelContent: View {
    struct Actions {
        var mark: () -> Void = {}
        var pause: () -> Void = {}
        var end: () -> Void = {}
        var menu: () -> Void = {}
    }

    let appName: String
    let appIcon: NSImage?
    let minute: Int
    let isPaused: Bool
    let excerpt: MeetingExcerpt
    var markKeys = MarkKeys.standard
    var actions = Actions()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, Brand.Meeting.sectionGap - 1)
            section(inset: false) { lines }
            section { controls }
        }
        .padding(.horizontal, Brand.Meeting.padding)
        .padding(.vertical, Brand.Meeting.paddingVertical)
        .frame(width: Brand.Meeting.width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting.panel")
    }

    private func section(
        inset: Bool = true, @ViewBuilder _ content: () -> some View
    )
        -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Brand.Color.hairline)
                .frame(height: 0.5)
            content()
                .padding(.top, inset ? Brand.Meeting.sectionGap : 0)
        }
    }

    private var header: some View {
        HStack(spacing: Brand.Meeting.headerGap) {
            Group {
                if let appIcon {
                    Image(nsImage: appIcon).resizable()
                } else {
                    Image(systemName: Brand.Symbol.meetingFallbackApp)
                        .foregroundStyle(Brand.Color.textSecondary)
                }
            }
            .frame(width: Brand.Meeting.appIconSize, height: Brand.Meeting.appIconSize)
            .accessibilityHidden(true)
            Text("\(appName) call")
                .font(Brand.Meeting.title)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(isPaused ? "Paused" : "\(minute)m")
                .font(Brand.Meeting.state)
                .foregroundStyle(isPaused ? Brand.Color.textPrimary : Brand.Color.textSecondary)
                .accessibilityLabel(isPaused ? "Paused" : "\(minute) minutes")
                .accessibilityIdentifier("meeting.state")
            Button(action: actions.menu) {
                Image(systemName: Brand.Symbol.meetingMenu)
                    .font(Brand.Meeting.more)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Awaaz menu")
            .accessibilityLabel("Awaaz Menu")
        }
    }

    private var lines: some View {
        MeetingPanelLines(excerpt: excerpt, isPaused: isPaused)
    }

    private var controls: some View {
        HStack(spacing: Brand.Meeting.flagGap) {
            Button(action: actions.mark) {
                HStack(spacing: Brand.Control.symbolGap) {
                    Image(systemName: Brand.Symbol.meetingMarkButton)
                        .imageScale(.small)
                        .foregroundStyle(Brand.Color.accent)
                    Text("Mark")
                    keycaps
                }
            }
            .fixedSize()
            .disabled(isPaused)
            .accessibilityLabel("Mark")
            .accessibilityHint(markKeys.spoken)
            Spacer(minLength: 0)
            Button(isPaused ? "Resume" : "Pause", action: actions.pause)
            Button("End", action: actions.end)
        }
        .buttonStyle(.awaazSmall)
    }

    private var keycaps: some View {
        HStack(spacing: Brand.Meeting.keycapGap) {
            ForEach(markKeys.faces, id: \.self) { face in
                keycap {
                    if let symbol = face.symbol {
                        Image(systemName: symbol)
                    } else {
                        Text(face.label)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func keycap(@ViewBuilder _ face: () -> some View) -> some View {
        face()
            .font(Brand.Meeting.keycap)
            .foregroundStyle(Brand.Color.textSecondary)
            .frame(width: Brand.Meeting.keycapSize, height: Brand.Meeting.keycapSize)
            .background(
                Brand.Color.selection,
                in: .rect(cornerRadius: Brand.Meeting.keycapRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Brand.Meeting.keycapRadius, style: .continuous)
                    .strokeBorder(Brand.Color.hairline, lineWidth: 0.5)
            }
    }
}

// ADR 0011 D379
struct MeetingMarkTag: View {
    let minute: Int

    var body: some View {
        HStack(spacing: Brand.Meeting.tagGap) {
            Image(systemName: Brand.Symbol.meetingMark)
                .imageScale(.small)
                .foregroundStyle(Brand.Color.accent)
            Text("Marked at \(minute)m")
                .foregroundStyle(Brand.Color.textPrimary)
        }
        .font(Brand.Meeting.tag)
        .fixedSize()
        .padding(.horizontal, Brand.Meeting.tagPadding)
        .frame(height: Brand.Meeting.tagHeight)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meeting.marked")
    }
}

// ADR 0004 D86
struct MarkKeys: Equatable {
    let faces: [KeyCapFace]

    static let standard = MarkKeys(
        faces: [Hotkey.Modifier.control.face, Hotkey.Modifier.option.face]
            + [KeyCapFace(symbol: nil, label: "M", spoken: "M")])

    var spoken: String {
        faces.map(\.spoken).joined(separator: " ")
    }
}
