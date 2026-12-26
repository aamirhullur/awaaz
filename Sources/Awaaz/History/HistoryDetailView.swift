import AppKit
import AwaazCore
import AwaazStore
import SwiftUI

// ADR 0011 D128
struct HistoryDetailView: View {
    let row: HistoryRow
    let model: HistoryModel
    let playback: AudioPlayback
    var showsCopied = false
    var copy: () -> Void = {}
    var delete: () -> Void = {}
    @State private var playbackError: String?
    @State private var hintTake: HistoryRow.ID?
    @AppStorage(SettingsKey.fixCompleted) private var fixCompleted = false
    @Environment(AppState.self) private var appState

    var body: some View {
        let _ = BenchCount.hit("HistoryDetailView")
        VStack(alignment: .leading, spacing: Brand.Journal.partGap) {
            VStack(alignment: .leading, spacing: Brand.Spacing.xs) {
                TakeTextView(
                    takeID: row.id,
                    text: row.finalText,
                    underlines: lines.flatMap(\.underlines),
                    focusRequested: model.textFocusRequest == row.id,
                    onFocused: { model.textFocusRequest = nil },
                    apply: fix
                )
                HistoryMetaLine(row: row, model: model, isOpen: true)
                HistoryMissedNote(row: row, model: model)
                if let landing = row.landing {
                    Label(landing.takesLine, systemImage: Brand.Symbol.landed)
                        .font(Brand.Font.historyMeta)
                        .tracking(Brand.Font.Tracking.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .accessibilityIdentifier("takes.landing")
                }
                ForEach(lines) { line in
                    TakeLineView(line: line, perform: perform)
                }
                if hintTake == row.id, !fixCompleted {
                    Text("Select the words to fix.")
                        .font(Brand.Font.historyMeta)
                        .tracking(Brand.Font.Tracking.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .transition(.opacity)
                }
            }
            if let heard = HistoryHeard(row: row) {
                heard
            }
            audioBar
            // ADR 0011 D129
            ViewThatFits(in: .horizontal) {
                actions(showingSymbols: true)
                actions(showingSymbols: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("takes.detail")
        .onChange(of: model.textFocusRequest, initial: true) { _, request in
            if request == row.id {
                hintTake = row.id
            }
        }
        .onChange(of: row.id) {
            hintTake = model.textFocusRequest == row.id ? row.id : nil
        }
    }

    private func actions(showingSymbols: Bool) -> some View {
        HStack(spacing: Brand.Spacing.sm) {
            Button {
                Task { await model.pasteAgain(row.id) }
            } label: {
                title("Paste again", Brand.Symbol.pasteAgain, showingSymbols)
            }
            .buttonStyle(AwaazButtonStyle(kind: row.didNotLand ? .primary : .secondary))
            .disabled(model.pastingAgain != nil)
            .accessibilityIdentifier("takes.pasteAgain")
            .help(HistoryMissedMarker.pasteAgainHelp)
            Button(action: copy) {
                title(
                    showsCopied ? "Copied" : "Copy",
                    showsCopied ? Brand.Symbol.copied : Brand.Symbol.copy, showingSymbols)
            }
            .buttonStyle(.awaaz)
            // ADR 0011 D130
            .contentTransition(.opacity)
            .keyboardShortcut("c")
            .accessibilityIdentifier("takes.copy")
            Button {
                model.textFocusRequest = row.id
            } label: {
                title("Fix a word", Brand.Symbol.fixAWord, showingSymbols)
            }
            .buttonStyle(.awaaz)
            .accessibilityIdentifier("takes.fix")
            Spacer(minLength: Brand.Spacing.sm)
            Button("Delete", action: delete)
                .buttonStyle(.awaazDestructive)
                .accessibilityIdentifier("takes.delete")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func title(_ title: String, _ symbol: String, _ showingSymbol: Bool) -> some View {
        if showingSymbol {
            Label(title, systemImage: symbol)
                .fixedSize()
        } else {
            Text(title)
                .fixedSize()
        }
    }

    private var lines: [TakeLine] {
        let vocabulary = appState.vocabulary
        return TakeLine.lines(
            text: row.finalText, changes: row.dictionaryChanges,
            outcomes: model.outcomes[row.id] ?? [], records: vocabulary.records,
            words: vocabulary.vocabulary.words)
    }

    private func perform(_ action: TakeLine.Action) {
        let vocabulary = appState.vocabulary
        switch action {
        case .undoLearned(let spoken):
            appState.coordinator.learning.undoLearned(spoken: spoken)
        case .setReplacement(let replacement):
            vocabulary.setReplacement(spoken: replacement.spoken, written: replacement.written)
        case .removeLearned(let spoken):
            vocabulary.removeLearned(spoken: spoken)
        case .removeTyped(let spoken):
            vocabulary.removeReplacement(spoken: spoken)
        case .removeWord(let word):
            vocabulary.removeWord(word)
        case .undoAddedWord(let word, let heard):
            vocabulary.undoAddedWord(word, heard: heard)
        }
    }

    private func fix(_ fix: FixAWord, always: Bool) {
        if always, let replacement = fix.replacement {
            appState.vocabulary.setReplacement(
                spoken: replacement.spoken, written: replacement.written)
        }
        model.setFinalText(id: row.id, text: fix.fixedText)
        withAnimation(Brand.Motion.fade) {
            fixCompleted = true
        }
    }

    private var isLoaded: Bool {
        playback.takeID == row.id
    }

    private var isPlaying: Bool {
        isLoaded && playback.isPlaying
    }

    private var audioBar: some View {
        HStack(spacing: Brand.Spacing.md) {
            Button {
                toggle()
            } label: {
                Image(systemName: isPlaying ? Brand.Symbol.pause : Brand.Symbol.play)
                    .font(.system(size: Brand.Journal.playGlyph))
                    .foregroundStyle(Brand.Color.textPrimary)
                    .frame(width: Brand.Journal.playSize, height: Brand.Journal.playSize)
                    .background(Brand.Color.control, in: Circle())
                    .overlay {
                        Circle().strokeBorder(
                            Brand.Color.hairline, lineWidth: Brand.Panel.edgeWidth)
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!row.hasAudio)
            .opacity(row.hasAudio ? 1 : Brand.Control.disabledOpacity)
            .accessibilityLabel(isPlaying ? "Pause" : "Play take from \(row.time)")
            .accessibilityIdentifier("takes.play")
            .keyboardShortcut(.space, modifiers: [])
            // ADR 0011 D355
            TimelineView(.animation(paused: !isPlaying)) { timeline in
                TakeWaveform(
                    levels: row.levels, progress: isLoaded ? playback.progress : nil,
                    seek: { playback.seek(to: $0) }
                )
                .onChange(of: timeline.date) { playback.reconcile() }
            }
            .opacity(row.hasAudio ? 1 : Brand.Control.disabledOpacity)
            if let playbackError {
                Text(playbackError)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(1)
            }
            TimelineView(.animation(paused: !isPlaying)) { _ in
                Text("\(clock(isLoaded ? playback.elapsed : 0)) / \(clock(total))")
                    .font(.system(size: Brand.Window.audioTimeSize, design: .monospaced))
                    .foregroundStyle(Brand.Color.textTertiary)
            }
        }
    }

    private var total: TimeInterval {
        isLoaded ? playback.duration : row.duration.seconds
    }

    // ADR 0011 D131
    private func toggle() {
        let take = model.selected ?? row
        do {
            try playback.toggle(take: take.id) { try model.audio(for: take.id) }
            playbackError = nil
        } catch {
            playbackError = "Playback failed: \(error)"
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded(.down))
        return "\(whole / 60):\(String(format: "%02d", whole % 60))"
    }
}
