import AwaazCore
import AwaazStore
import SwiftUI

// ADR 0011 D370
struct MeetingDetailView: View {
    @Bindable var model: MeetingsModel
    // ADR 0017 D68
    var openCalendar: (() -> Void)?
    let delete: () -> Void
    var rename: (MeetingConversation.Voice, String) -> Void = { _, _ in }
    let accept: (UUID) -> Void
    @State private var copied = false
    @State private var copiedReset: Task<Void, Never>?
    @State private var atBottom = true
    @State private var anchor = MenuAnchor.Holder()

    var body: some View {
        VStack(spacing: 0) {
            header
            if let conversation = model.conversation {
                if model.isSearching {
                    results
                } else {
                    transcript(conversation)
                }
            } else {
                Spacer()
            }
        }
        .flavorTitle(model.conversation?.title ?? Page.meetings.title)
        .onExitCommand { model.close() }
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

    private var header: some View {
        HistoryHeaderLayout {
            title
            actions
            PageSearchField(
                query: $model.query, width: nil, prompt: "Search this meeting",
                help: "Search this meeting", identifier: "meetings.search")
        }
        .padding(.horizontal, Brand.Window.pageMargin)
        .padding(.top, Brand.PageHeader.top)
        .padding(.bottom, Brand.Journal.headerBottom)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: Brand.Journal.subtitleGap) {
            HStack(spacing: Brand.Spacing.xxs) {
                Button("All meetings", systemImage: Brand.Symbol.previousDay) { model.close() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(Brand.Font.pageTitle)
                    .foregroundStyle(Brand.Color.textSecondary)
                    .frame(width: Brand.Window.dayArrowSize, height: Brand.Window.dayArrowSize)
                    .contentShape(Rectangle())
                    .help("Back to all meetings")
                    .accessibilityIdentifier("meetings.back")
                Text(model.conversation?.title ?? "")
                    .font(Brand.Journal.title)
                    .tracking(Brand.Journal.titleTracking)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(Brand.Meetings.titleNarrowestScale)
                    .help(model.conversation?.title ?? "")
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("meetings.title")
            }
            .padding(.leading, -Brand.Window.dayArrowSize)
            HStack(spacing: Brand.Spacing.xs + Brand.Spacing.xxs / 2) {
                if isLive {
                    Circle()
                        .fill(Brand.Color.listening)
                        .frame(width: Brand.Meetings.liveDot, height: Brand.Meetings.liveDot)
                        .accessibilityHidden(true)
                }
                subtitle
                    .font(Brand.PageHeader.subtitle)
                    .monospacedDigit()
                    .foregroundStyle(Brand.Color.textSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("page.subtitle")
            }
        }
    }

    private var isLive: Bool {
        !model.isSearching && model.conversation?.transcript.meeting.state == .recording
    }

    private var subtitle: Text {
        if model.isSearching {
            let count = model.found.count
            return Text(count == 1 ? "1 result" : "\(count) results")
        }
        guard let conversation = model.conversation else { return Text("") }
        let start = conversation.transcript.meeting.startedAt
        let time = start.formatted(date: .omitted, time: .shortened)
        if isLive {
            let recording = Text("Recording").foregroundStyle(Brand.Color.listening)
            return Text("\(recording) since \(time)")
        }
        let calendar = AppClock.calendar
        let day = HistorySection.title(
            for: calendar.startOfDay(for: start), today: AppClock.now, calendar: calendar)
        return Text("\(day), \(time), \(MeetingListRow.durationLabel(conversation.duration))")
    }

    private var actions: some View {
        HStack(spacing: Brand.Spacing.sm) {
            Button(action: copy) {
                Label(
                    copied ? "Copied" : "Copy as Markdown",
                    systemImage: copied ? Brand.Symbol.copied : Brand.Symbol.copy
                )
                .fixedSize()
            }
            .buttonStyle(.awaaz)
            // ADR 0011 D130
            .contentTransition(.opacity)
            .accessibilityIdentifier("meetings.copy")
            Button("Delete", action: delete)
                .buttonStyle(.awaazDestructive)
                .disabled(!model.canDeleteOpen)
                .help(
                    model.canDeleteOpen
                        ? "Delete this meeting" : "You can delete it once the call stops"
                )
                .accessibilityIdentifier("meetings.delete")
        }
        .fixedSize()
    }

    private func transcript(_ conversation: MeetingConversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    about(conversation)
                        .padding(.horizontal, Brand.Journal.rowPadding)
                        .padding(.bottom, Brand.Spacing.md)
                    if conversation.turns.isEmpty {
                        Text(
                            MeetingListRow.emptyLine(
                                recording: conversation.transcript.meeting.state == .recording)
                        )
                        .font(Brand.Font.takeText)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .padding(.horizontal, Brand.Journal.rowPadding)
                    }
                    let lines = conversation.lineCounts
                    ForEach(conversation.turns) { turn in
                        MeetingTurnView(
                            turn: turn, isRevealed: turn.lines.contains { $0.id == model.revealed },
                            voiceLines: lines[turn.voice] ?? 0, canRename: model.canRenameOpen,
                            suggestion: SpeakerSuggestion(
                                for: turn.voice, in: model.suggestions,
                                canRename: model.canRenameOpen, accept: accept,
                                show: { model.reveal($0) })
                        ) { name in
                            rename(turn.voice, name)
                        }
                        .id(turn.id)
                    }
                }
                .padding(.horizontal, Self.inset)
                .padding(.vertical, Brand.Spacing.lg)
            }
            .defaultScrollAnchor(
                conversation.transcript.meeting.state == .recording ? .bottom : .top,
                for: .initialOffset
            )
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.containerSize.height
                    >= geometry.contentSize.height - Brand.Meetings.followSlack
            } action: { _, isAtBottom in
                atBottom = isAtBottom
            }
            // ADR 0011 D371
            .onChange(of: conversation.turns.last?.lines.last?.id) { _, last in
                guard atBottom, conversation.transcript.meeting.state == .recording,
                    let turn = conversation.turns.last?.id, last != nil
                else { return }
                proxy.scrollTo(turn, anchor: .bottom)
            }
            .onChange(of: model.scrollRequest, initial: true) { last, request in
                guard let request else { return }
                model.scrollRequest = nil
                if last == request {
                    land(on: request, with: proxy)
                } else {
                    proxy.scrollTo(request, anchor: .center)
                }
            }
            .background { MenuAnchor(holder: anchor) }
            .onDeleteCommand {
                if model.canDeleteOpen { delete() }
            }
            .accessibilityIdentifier("meetings.transcript")
        }
    }

    // ADR 0011 D366
    private func land(on turn: Int64, with proxy: ScrollViewProxy) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
            let content = anchor.view?.window?.contentView
            content?.layoutSubtreeIfNeeded()
            proxy.scrollTo(turn, anchor: .center)
            content?.layoutSubtreeIfNeeded()
        }
        CFRunLoopWakeUp(main)
    }

    private func about(_ conversation: MeetingConversation) -> some View {
        VStack(alignment: .leading, spacing: Brand.Spacing.sm) {
            WrappingLine {
                MeetingPeopleLine(
                    people: conversation.people, lines: conversation.lineCounts,
                    canRename: model.canRenameOpen, rename: rename,
                    suggestions: model.suggestions, accept: accept,
                    show: { model.reveal($0) }
                )
                .foregroundStyle(Brand.Color.textSecondary)
                // ADR 0011 D402
                .animation(Brand.Motion.fade, value: model.suggestions)
                .accessibilityIdentifier("meetings.people")
                .padding(.trailing, openCalendar == nil ? 0 : Brand.Spacing.md)
                if let openCalendar {
                    Button("Name your next calls from your calendar", action: openCalendar)
                        .buttonStyle(SpeakerSuggestionStyle())
                        .foregroundStyle(Brand.Color.accent)
                        .fixedSize()
                        .help("Set up your calendar in Settings")
                        .accessibilityIdentifier("meetings.calendar")
                }
            }
            .font(Brand.Journal.meta)
            if let note = conversation.note {
                Label {
                    Text(note).foregroundStyle(Brand.Color.textSecondary)
                } icon: {
                    Image(systemName: Brand.Symbol.notLanded).foregroundStyle(Brand.Color.missed)
                }
                .font(Brand.Journal.meta)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("meetings.note")
            }
        }
        .padding(.leading, Brand.Journal.timeColumnWidth + Brand.Journal.columnGap)
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.found.isEmpty {
                    Text("No line says \"\(model.query)\".")
                        .font(Brand.Font.takeText)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .padding(.horizontal, Brand.Journal.rowPadding)
                        .padding(.leading, Brand.Journal.timeColumnWidth + Brand.Journal.columnGap)
                }
                ForEach(model.found) { turn in
                    Button {
                        if let line = turn.lines.first?.id { model.reveal(line) }
                    } label: {
                        MeetingTurnView(turn: turn, highlighting: model.query)
                    }
                    .buttonStyle(.plain)
                    .help("Show this line in the meeting")
                    .accessibilityLabel(MeetingTurnView.label(of: turn))
                    .accessibilityIdentifier("meetings.result")
                }
            }
            .padding(.horizontal, Self.inset)
            .padding(.vertical, Brand.Spacing.lg)
        }
        .accessibilityIdentifier("meetings.results")
    }

    // ADR 0011 D164
    private func copy() {
        guard let markdown = model.markdown else { return }
        Clipboard.copy(markdown)
        withAnimation(Brand.Motion.fade) { copied = true }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { copied = false }
        }
    }

    private static let inset = Brand.Window.pageMargin - Brand.Journal.rowPadding
}
