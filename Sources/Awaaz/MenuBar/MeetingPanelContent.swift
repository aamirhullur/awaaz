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
        var audioSettings: () -> Void = {}
    }

    // ADR 0017 D50
    let appName: String?
    let appIcon: NSImage?
    let minute: Int
    let isPaused: Bool
    let excerpt: MeetingExcerpt
    // ADR 0011 D423
    var title: String?
    var callUnheard = false
    // ADR 0011 D397
    var people: [String] = []
    var markKeys = MarkKeys.standard
    var actions = Actions()
    @State private var hoveringUnheard = false

    var body: some View {
        let _ = BenchCount.hit("MeetingPanelContent")
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, people.isEmpty ? Brand.Meeting.sectionGap - 1 : 0)
            if !people.isEmpty {
                MeetingPanelPeople(people: people, names: names)
                    .padding(.top, Brand.Meeting.peopleGap)
                    .padding(.bottom, Brand.Meeting.sectionGap - 1)
            }
            if callUnheard {
                section { unheard }
                    .padding(.bottom, Brand.Meeting.sectionGap - 1)
            }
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

    private var call: String {
        appName.map { "\($0) call" } ?? "Meeting"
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
            Text(title ?? call)
                .font(Brand.Meeting.title)
                .foregroundStyle(Brand.Color.textPrimary)
                .lineLimit(1)
                .help(title ?? "")
                .accessibilityLabel(title.map { "\($0), \(call)" } ?? call)
                .accessibilityIdentifier("meeting.title")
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

    // ADR 0011 D396
    private var unheard: some View {
        Button(action: actions.audioSettings) {
            HStack(alignment: .firstTextBaseline, spacing: Brand.Meeting.headerGap) {
                Image(systemName: Brand.Symbol.meetingUnheard)
                    .font(Brand.Meeting.unheardGlyph)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .frame(width: Brand.Meeting.appIconSize)
                VStack(alignment: .leading, spacing: Brand.Meeting.lineSpacing) {
                    Text(MeetingMenu.unheardLine)
                        .foregroundStyle(Brand.Color.textPrimary)
                    HStack(spacing: Brand.Meeting.keycapGap * 2) {
                        Text("Turn on System Audio Recording")
                        Image(systemName: Brand.Symbol.meetingOpenSettings)
                            .font(Brand.Meeting.divider.weight(.semibold))
                    }
                    .foregroundStyle(Brand.Color.textSecondary)
                }
                .font(Brand.Meeting.line)
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: Brand.Meeting.unheardHeight, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(UnheardRowStyle(hovering: hoveringUnheard))
        .onHover { hoveringUnheard = $0 }
        .accessibilityLabel("Awaaz can't hear the call. Turn on System Audio Recording")
        .accessibilityIdentifier("meeting.unheard")
    }

    private var names: ShortNames {
        ShortNames(people + excerpt.rows.compactMap(\.name))
    }

    private var lines: some View {
        MeetingPanelLines(
            excerpt: excerpt, isPaused: isPaused,
            shorter: callUnheard ? Brand.Meeting.unheardSection : 0, names: names)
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

// ADR 0011 D396
private struct UnheardRowStyle: ButtonStyle {
    let hovering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: Brand.Meeting.unheardRadius, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Brand.Meeting.highlight
                            : hovering ? Brand.Color.selection : .clear
                    )
                    .padding(-Brand.Meeting.unheardInset)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// ADR 0011 D397
struct MeetingPanelPeople: View {
    let people: [String]
    let names: ShortNames

    var body: some View {
        let _ = BenchCount.hit("MeetingPanelPeople")
        let shown = people.map { names[$0] }
        ViewThatFits(in: .horizontal) {
            ForEach(Self.counts(of: shown.count), id: \.self) { count in
                Text(Self.line(shown, showing: count))
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(spacing: 0) {
                Text("With \(shown.first ?? "")")
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let others = Self.others(shown.count - 1) {
                    Text(" and \(others)")
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .font(Brand.Meeting.people)
        .foregroundStyle(Brand.Color.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("With \(people.formatted(.list(type: .and)))")
        .accessibilityIdentifier("meeting.people")
    }

    static func counts(of total: Int) -> [Int] {
        Array((1...max(1, min(total, Brand.Meeting.peopleShown))).reversed())
    }

    static func line(_ names: [String], showing count: Int) -> String {
        guard let others = Self.others(names.count - count) else {
            return "With \(names.formatted(.list(type: .and)))"
        }
        return "With \((names.prefix(count) + [others]).formatted(.list(type: .and)))"
    }

    static func others(_ more: Int) -> String? {
        guard more > 0 else { return nil }
        return more == 1 ? "1 other" : "\(more) others"
    }
}

// ADR 0011 D379
struct MeetingMarkTag: View {
    let minute: Int

    var body: some View {
        let _ = BenchCount.hit("MeetingMarkTag")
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
