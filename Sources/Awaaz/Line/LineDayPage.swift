import AwaazCore
import SwiftUI

// ADR 0011 D405
struct LineDayPage: View {
    let line: LineModel
    let now: Date
    @Environment(AppState.self) private var appState

    var body: some View {
        let day = line.shown
        let promises = line.owed
        let entries = day.entries
        LinePage(line: line, hasSide: !promises.isEmpty) {
            head
        } main: {
            if entries.isEmpty { empty }
            ForEach(entries) { entry in
                switch entry {
                case .talk(let row, let opens, let closes):
                    LineTimed(
                        time: opens ? row.startedAt : nil,
                        gap: closes ? Brand.Line.entryGap : Brand.Line.sayGap
                    ) {
                        if opens { LineTalkApp(row: row, line: line) }
                        LineSay(row: row, line: line, playback: line.playback)
                    }
                case .call(let call):
                    LineCallEntry(call: call, line: line)
                }
            }
        } side: {
            LineSideHeading(title: "You said you would")
            VStack(alignment: .leading, spacing: Brand.Line.sideGap) {
                ForEach(promises) { promise in
                    LinePromiseRow(
                        promise: promise, line: line, showsDay: promise.at < day.day)
                }
            }
        }
        .onChange(of: line.lit) { line.playback.stop() }
        .onDisappear { line.playback.stop() }
    }

    private var head: some View {
        let headline = line.headline(at: now)
        return VStack(alignment: .leading, spacing: 0) {
            LineHead(title: headline.title, lead: headline.lead) {
                if line.shownDay == line.today {
                    MeetingStartButton(arrangement: .stacked, isQuiet: true)
                }
            }
            if let text = headline.leftOpen, let spot = headline.leftOpenAt {
                Button {
                    line.open(spot)
                } label: {
                    Text(
                        "Left open last time: \(Text(text).font(Brand.Line.leadStrong).foregroundStyle(Brand.Color.textPrimary))"
                    )
                    .font(Brand.Line.lead)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .help("Show where it was said")
                .padding(.top, Brand.Spacing.xs - Brand.PageHeader.bottom)
                .padding(.bottom, Brand.PageHeader.bottom)
                .accessibilityIdentifier("line.leftOpen")
            }
            if line.shownDay == line.today, appState.calendarAccess == .undecided {
                calendarOffer
            }
        }
    }

    // ADR 0011 D408
    private var calendarOffer: some View {
        HStack(spacing: Brand.Spacing.md) {
            Text("See your next call here, and get names right. Your calendar stays on this Mac.")
                .font(Brand.Line.lead)
                .foregroundStyle(Brand.Color.textSecondary)
            Button("Connect calendar") { Task { await appState.askForCalendar() } }
                .buttonStyle(.awaaz)
                .accessibilityIdentifier("line.calendar")
        }
        .padding(.bottom, Brand.PageHeader.bottom)
    }

    private var empty: some View {
        let key = appState.settings.hotkey
        return Text(
            line.shownDay == line.today
                ? key.emptyHistoryBody(toggles: appState.settings.tapsToToggle)
                : "Nothing was said or heard on this day."
        )
        .font(Brand.Font.takeText)
        .foregroundStyle(Brand.Color.textSecondary)
        .accessibilityIdentifier("line.empty")
    }
}

// ADR 0011 D405
struct LineTimed<Content: View>: View {
    let time: Date?
    var gap = Brand.Line.entryGap
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Brand.Journal.columnGap) {
            Text(time?.formatted(date: .omitted, time: .shortened) ?? "")
                .font(Brand.Journal.time)
                .foregroundStyle(Brand.Color.textTertiary)
                .lineLimit(1)
                .fixedSize()
                .frame(width: Brand.Line.timeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Brand.Line.sayGap) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, gap)
    }
}

// ADR 0011 D405
private struct LineTalkApp: View {
    let row: HistoryRow
    let line: LineModel
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: Brand.Spacing.sm - Brand.Spacing.xxs) {
            TakeAppIcon(bundleID: row.appBundleID)
            Text(row.appLabel)
                .font(Brand.Journal.meta)
                .foregroundStyle(Brand.Color.textTertiary)
            if row.didNotLand, line.lit != .talk(row.id) {
                HistoryMissedMarker(row: row, model: appState.history)
                    .font(Brand.Journal.meta)
                    .padding(.leading, Brand.Spacing.xs)
            }
        }
    }
}

// ADR 0011 D405
struct LineSay: View {
    let row: HistoryRow
    let line: LineModel
    let playback: AudioPlayback
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var showsCopied = false
    @State private var copiedReset: Task<Void, Never>?

    var body: some View {
        let spot = LineSpot.talk(row.id)
        let shape = RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
        Group {
            if line.lit == spot {
                HistoryDetailView(
                    row: row, model: appState.history, playback: playback,
                    showsCopied: showsCopied, copy: copy, delete: delete
                )
                // ADR 0011 D417
                .background {
                    Button("Delete take", action: delete)
                        .keyboardShortcut(.delete, modifiers: .command)
                        .opacity(0)
                        .accessibilityHidden(true)
                }
                .padding(Brand.Journal.rowPadding)
                .background(Brand.Color.picked, in: shape)
                .padding(.horizontal, -Brand.Journal.rowPadding)
            } else {
                Button {
                    line.lit = spot
                } label: {
                    VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                        Text(row.finalText)
                            .font(Brand.Font.takeText)
                            .lineSpacing(Brand.Journal.textLineSpacing)
                            .foregroundStyle(Brand.Color.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HistoryMissedNote(row: row, model: appState.history)
                    }
                    .padding(.horizontal, Brand.Line.saySlop)
                    .padding(.vertical, Brand.Line.saySlop / 2)
                    .background(isHovered ? Brand.Color.hover : .clear, in: shape)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, -Brand.Line.saySlop)
                .padding(.vertical, -Brand.Line.saySlop / 2)
                .overlay(alignment: .topTrailing) { if isHovered { copyButton } }
                .accessibilityAction(named: "Copy", copy)
                .accessibilityIdentifier("line.say")
            }
        }
        .onHover { inside in
            isHovered = inside
            line.hovered = inside ? spot : nil
        }
        .onDisappear { copiedReset?.cancel() }
    }

    private var copyButton: some View {
        Button(
            showsCopied ? "Copied" : "Copy",
            systemImage: showsCopied ? Brand.Symbol.copied : Brand.Symbol.copy, action: copy
        )
        .buttonStyle(.awaazIcon)
        .background(
            Brand.Color.surfaceElevated,
            in: .rect(cornerRadius: Brand.Control.radius, style: .continuous)
        )
        .contentTransition(.opacity)
        .help(showsCopied ? "Copied" : "Copy")
    }

    // ADR 0011 D164
    private func copy() {
        Clipboard.copy(row.finalText)
        withAnimation(Brand.Motion.fade) { showsCopied = true }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { showsCopied = false }
        }
    }

    // ADR 0011 D163
    private func delete() {
        playback.stop()
        let history = appState.history
        let line = line
        let animation = Brand.Motion.animation(
            Brand.Motion.rowChange, Brand.Motion.Reduced.rowChange, reduceMotion: reduceMotion)
        let removed = withAnimation(animation) { history.delete(ids: [row.id]) }
        guard !removed.isEmpty else { return }
        line.lit = nil
        line.reloadTalks()
        undoManager?.registerUndo(withTarget: history) { history in
            withAnimation(animation) { history.restore(removed) }
            line.reloadTalks()
        }
        undoManager?.setActionName("Delete Take")
    }
}

// ADR 0011 D405
struct LineCallEntry: View {
    let call: LineCall
    let line: LineModel
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Journal.rowRadius, style: .continuous)
        LineTimed(time: call.start) {
            Button {
                line.open(.call(call.id))
            } label: {
                VStack(alignment: .leading, spacing: Brand.Line.sayGap) {
                    VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                        Text(call.title)
                            .font(Brand.Line.callTitle)
                            .tracking(Brand.Line.callTitleTracking)
                            .foregroundStyle(Brand.Color.textPrimary)
                        Text(about)
                            .font(Brand.Journal.meta)
                            .foregroundStyle(Brand.Color.textTertiary)
                    }
                    if call.said.isEmpty {
                        if let first = call.turns.first {
                            Text(first.text)
                                .font(Brand.Line.picked)
                                .foregroundStyle(Brand.Color.textSecondary)
                                .lineLimit(1)
                        }
                    } else {
                        LineOutcomes(call: call)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(Brand.Line.saySlop)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    line.lit == .call(call.id)
                        ? Brand.Color.picked : isHovered ? Brand.Color.hover : .clear, in: shape
                )
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .padding(-Brand.Line.saySlop)
            .help("Open the call")
            .accessibilityIdentifier("line.call")
        }
        .onHover { inside in
            isHovered = inside
            line.hovered = inside ? .call(call.id) : nil
        }
    }

    private var about: String {
        let length =
            call.isLive ? "Being written down" : MeetingListRow.durationLabel(call.length)
        return call.company.map { "\(length), with \($0)" } ?? length
    }
}

// ADR 0011 D406
struct LineOutcomes: View {
    let call: LineCall

    var body: some View {
        Grid(
            alignment: .leadingFirstTextBaseline, horizontalSpacing: Brand.Spacing.md,
            verticalSpacing: Brand.Line.sayGap
        ) {
            ForEach(LineSaid.Kind.allCases, id: \.self) { kind in
                ForEach(call.said.filter { $0.kind == kind }) { said in
                    GridRow {
                        Text(who(said))
                            .font(Brand.Line.kind)
                            .foregroundStyle(
                                kind == .will && said.person == 0
                                    ? Brand.Color.listening : Brand.Color.textTertiary
                            )
                            .lineLimit(1)
                            .frame(width: Brand.Line.kindWidth, alignment: .leading)
                        Text(said.text)
                            .font(Brand.Line.picked)
                            .foregroundStyle(Brand.Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .gridColumnAlignment(.leading)
                    }
                }
            }
        }
    }

    private func who(_ said: LineSaid) -> String {
        guard said.kind == .will else { return said.kind.title }
        return call.people.indices.contains(said.person)
            ? call.people[said.person].name : said.kind.title
    }
}
