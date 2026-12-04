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

    let appName: String
    let appIcon: NSImage?
    let minute: Int
    let isPaused: Bool
    let excerpt: MeetingExcerpt
    var callUnheard = false
    var markKeys = MarkKeys.standard
    var actions = Actions()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveringUnheard = false
    nonisolated private static let linesSpace = "meeting.lines"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, Brand.Meeting.sectionGap - 1)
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

    // ADR 0011 D383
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

    // ADR 0011 D378
    private var lines: some View {
        LatestRows(spacing: Brand.Meeting.rowGap, above: Brand.Meeting.sectionGap) {
            ForEach(excerpt.rows) { row in
                Group {
                    switch row.content {
                    case .line(let track, let text):
                        line(track: track, text: text, flagged: excerpt.flagged.contains(row.id))
                    case .dictation:
                        divider
                    }
                }
                .visualEffect { [fade = Brand.Meeting.linesFade] content, proxy in
                    content.opacity(1 + proxy.frame(in: .named(Self.linesSpace)).minY / fade)
                }
                .transition(
                    reduceMotion
                        ? .opacity.animation(Brand.Meeting.rowMove)
                        : .opacity.combined(with: .offset(y: Brand.Meeting.rowRise))
                            .animation(Brand.Meeting.rowMove.delay(Brand.Meeting.rowSeconds)))
            }
        }
        .animation(reduceMotion ? nil : Brand.Meeting.rowMove, value: excerpt.rows.map(\.id))
        .coordinateSpace(.named(Self.linesSpace))
        .frame(
            height: Brand.Meeting.linesHeight - (callUnheard ? Brand.Meeting.unheardSection : 0)
        )
        .overlay {
            if excerpt.rows.isEmpty {
                Text("Lines show here as they are heard.")
                    .font(Brand.Meeting.line)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
        }
        .padding(.top, Brand.Meeting.sectionGap)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Brand.Meeting.sectionGap)
                Color.black
            }
        }
        .padding(.bottom, Brand.Meeting.sectionGap - Brand.Meeting.rowGap + 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting.lines")
    }

    private func line(track: Track, text: String, flagged: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(track == .you ? "You" : "Them")
                .font(Brand.Meeting.speaker)
                .foregroundStyle(track == .you ? Brand.Color.listening : Brand.Color.textTertiary)
                .frame(width: Brand.Meeting.speakerWidth, alignment: .leading)
            Text(text)
                .font(Brand.Meeting.line)
                .lineSpacing(Brand.Meeting.lineSpacing)
                .foregroundStyle(isPaused ? Brand.Color.textSecondary : Brand.Color.textPrimary)
                .lineLimit(Brand.Meeting.lineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if flagged {
                Image(systemName: Brand.Symbol.meetingMark)
                    .font(Brand.Meeting.speaker)
                    .foregroundStyle(Brand.Color.accent)
                    .padding(.leading, Brand.Meeting.flagGap)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(track == .you ? "You" : "Them"): \(text)\(flagged ? ", marked" : "")")
    }

    private var divider: some View {
        HStack(spacing: Brand.Meeting.flagGap + 2) {
            Rectangle().fill(Brand.Color.hairline).frame(height: 0.5)
            Text("Your dictation, not kept")
                .font(Brand.Meeting.divider)
                .foregroundStyle(Brand.Color.textTertiary)
                .fixedSize()
            Rectangle().fill(Brand.Color.hairline).frame(height: 0.5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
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

// ADR 0011 D383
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

// ADR 0011 D378
private struct LatestRows: Layout {
    let spacing: CGFloat
    let above: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let width = ProposedViewSize(width: bounds.width, height: nil)
        let heights = subviews.map { $0.sizeThatFits(width).height }
        var first = subviews.count
        var used: CGFloat = 0
        while first > 0 {
            let next = used + heights[first - 1] + (first < subviews.count ? spacing : 0)
            guard next <= bounds.height || first == subviews.count else { break }
            used = next
            first -= 1
        }
        var y = bounds.minY
        for index in first..<subviews.count {
            place(subviews[index], at: y, height: heights[index], in: bounds)
            y += heights[index] + spacing
        }
        y = bounds.minY - above
        for index in (0..<first).reversed() {
            y -= heights[index]
            place(subviews[index], at: y, height: heights[index], in: bounds)
            y -= spacing
        }
    }

    private func place(_ subview: LayoutSubview, at y: CGFloat, height: CGFloat, in bounds: CGRect)
    {
        subview.place(
            at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: height))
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
