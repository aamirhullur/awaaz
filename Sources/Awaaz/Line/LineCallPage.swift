import AwaazStore
import SwiftUI

// ADR 0011 D404
struct LineCallPage: View {
    let line: LineModel
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var copied = false
    @State private var copiedReset: Task<Void, Never>?

    var body: some View {
        let model = appState.transcripts
        let conversation = model.conversation.flatMap {
            line.place == .call($0.transcript.meeting.id) ? $0 : nil
        }
        let said = line.focused?.said ?? []
        let isLive = conversation?.transcript.meeting.state == .recording
        LinePage(
            line: line, hasSide: !said.isEmpty, isRead: conversation != nil,
            newest: isLive ? conversation?.transcript.lines.last?.id : nil
        ) {
            LineHead(title: line.focused?.title ?? "", lead: lead) {
                Button(copied ? "Copied" : "Copy", action: copy)
                    .buttonStyle(.awaaz)
                    .contentTransition(.opacity)
                    .help("Copy the whole call as Markdown")
                    .accessibilityIdentifier("line.call.copy")
                Button("Delete") { model.deleteOpen(undo: undoManager) }
                    .buttonStyle(.awaazDestructive)
                    .disabled(!model.canDeleteOpen)
                    .accessibilityIdentifier("line.call.delete")
            }
            if let note = conversation?.note {
                Text(note)
                    .font(Brand.Line.lead)
                    .foregroundStyle(Brand.Color.missed)
                    .padding(.bottom, Brand.PageHeader.bottom)
                    .accessibilityIdentifier("line.call.note")
            }
        } main: {
            if let conversation { talk(conversation, model) }
        } side: {
            if let call = line.focused { came(out: call) }
        }
        .onDisappear { copiedReset?.cancel() }
    }

    private var lead: String? {
        guard let call = line.focused else { return nil }
        func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        let when =
            call.isLive
            ? "Being written down since \(time(call.start))"
            : "\(time(call.start)) to \(time(call.end))"
        return call.company.map { "\(when), with \($0)" } ?? when
    }

    @ViewBuilder private func talk(
        _ conversation: MeetingConversation, _ model: MeetingsModel
    ) -> some View {
        let id = conversation.transcript.meeting.id
        let lines = conversation.lineCounts
        if conversation.turns.isEmpty {
            Text(
                MeetingListRow.emptyLine(
                    recording: conversation.transcript.meeting.state == .recording)
            )
            .font(Brand.Font.takeText)
            .foregroundStyle(Brand.Color.textTertiary)
        }
        ForEach(conversation.turns) { turn in
            let spot = LineSpot.turn(id, turn.id)
            MeetingTurnView(
                turn: turn, isRevealed: line.lit == spot, voiceLines: lines[turn.voice] ?? 0,
                canRename: model.canRenameOpen,
                suggestion: SpeakerSuggestion(
                    for: turn.voice, in: model.suggestions, canRename: model.canRenameOpen
                ) { speaker in
                    withAnimation(Brand.Motion.fade) { model.accept(speaker, undo: undoManager) }
                }
            ) { name in
                withAnimation(Brand.Motion.fade) {
                    model.rename(turn.voice, to: name, undo: undoManager)
                }
            }
            .onHover { line.hovered = $0 ? spot : nil }
            .padding(.horizontal, -Brand.Journal.rowPadding)
            .id(spot)
        }
    }

    // ADR 0011 D406
    private func came(out call: LineCall) -> some View {
        VStack(alignment: .leading, spacing: Brand.Line.sideSection) {
            ForEach(LineSaid.Kind.allCases, id: \.self) { kind in
                let said = call.said.filter { $0.kind == kind }
                if !said.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        LineSideHeading(title: kind.title)
                        VStack(alignment: .leading, spacing: Brand.Line.sideGap) {
                            ForEach(said) { quote($0, in: call) }
                        }
                    }
                }
            }
        }
    }

    private func quote(_ said: LineSaid, in call: LineCall) -> some View {
        let spot = LineSpot.turn(call.id, said.turn)
        let turn = call.turns.first { $0.id == said.turn }
        return Button {
            line.show(spot)
        } label: {
            VStack(alignment: .leading, spacing: Brand.Spacing.xxs) {
                if let turn {
                    Text("\(call.name(of: turn)), \(MeetingConversation.clock(turn.start))")
                        .font(Brand.Journal.meta)
                        .foregroundStyle(
                            turn.person == 0 ? Brand.Color.listening : Brand.Color.textTertiary)
                }
                Text(said.text)
                    .font(Brand.Line.sideText)
                    .foregroundStyle(Brand.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { line.hovered = $0 ? spot : nil }
        .help("Show it in the call")
        .accessibilityIdentifier("line.quote")
    }

    // ADR 0011 D164
    private func copy() {
        guard let markdown = appState.transcripts.markdown else { return }
        Clipboard.copy(markdown)
        withAnimation(Brand.Motion.fade) { copied = true }
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: Brand.Timing.copiedHold)
            guard !Task.isCancelled else { return }
            withAnimation(Brand.Motion.fade) { copied = false }
        }
    }
}
