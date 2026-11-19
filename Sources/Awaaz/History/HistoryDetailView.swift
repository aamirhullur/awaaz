import AppKit
import AwaazCore
import AwaazStore
import SwiftUI

/// The open take, inside its row's card: the final
/// text, selectable so words can be fixed, with a line under it for each thing learning from
/// fixes or the dictionary did to it; the same line the closed take has, app, length and Did
/// not land; what it heard, where that differs in its words; the player; and the take's
/// actions, Paste again (primary when it did not land), Copy, Fix a word and Delete. Opened
/// by the menu's Fix a Word, and until the first fix is made, a hint under the text says what
/// to do.
struct HistoryDetailView: View {
    let row: HistoryRow
    let model: HistoryModel
    let playback: AudioPlayback
    /// Whether Copy reads Copied, for `Brand.Timing.copiedHold` after a copy.
    var showsCopied = false
    var copy: () -> Void = {}
    var delete: () -> Void = {}
    @State private var playbackError: String?
    /// The take the menu's Fix a Word opened, which shows the hint under its text.
    @State private var hintTake: HistoryRow.ID?
    /// Whether a fix has ever been made; the hint goes for good after the first.
    @AppStorage(SettingsKey.fixCompleted) private var fixCompleted = false
    @Environment(AppState.self) private var appState

    var body: some View {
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
            // In a row too narrow for them, the buttons drop their symbols rather than cut
            // their titles short.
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

    /// The take's actions: Paste again first, primary when the take did not land, then Copy
    /// and Fix a word, and Delete at the far end.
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
            // A crossfade on the fade motion, 160 ms ease-out, not the symbol's own replace
            // choreography, which takes three times that and read as slow.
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

    /// A button's title, with its symbol while there is room for it.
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

    /// The lines under the take's text: what fixes to it taught and what the dictionary changed
    /// in it.
    private var lines: [TakeLine] {
        let vocabulary = appState.vocabulary
        return TakeLine.lines(
            text: row.finalText, changes: row.dictionaryChanges,
            outcomes: model.outcomes[row.id] ?? [], records: vocabulary.records,
            words: vocabulary.vocabulary.words)
    }

    /// A line's action: the notice's Undo through learning, the rest as the Dictionary page and
    /// Fix a word make them.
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

    /// Writes the fixed text to this take; Always also saves the replacement, so later takes
    /// come out right.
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

    /// Whether the loaded audio is this take's.
    private var isLoaded: Bool {
        playback.takeID == row.id
    }

    private var isPlaying: Bool {
        isLoaded && playback.isPlaying
    }

    /// The player: a disc to play or pause, the take's waveform with the playhead, and the
    /// elapsed and total time.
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
            TakeWaveform(
                levels: row.levels, progress: isLoaded ? playback.progress : nil,
                seek: { playback.seek(to: $0) }
            )
            .opacity(row.hasAudio ? 1 : Brand.Control.disabledOpacity)
            if let playbackError {
                Text(playbackError)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .lineLimit(1)
            }
            Text("\(clock(isLoaded ? playback.elapsed : 0)) / \(clock(total))")
                .font(.system(size: Brand.Window.audioTimeSize, design: .monospaced))
                .foregroundStyle(Brand.Color.textTertiary)
        }
    }

    /// The file's length once it is loaded, the record's before that.
    private var total: TimeInterval {
        isLoaded ? playback.duration : row.duration.seconds
    }

    /// Plays or pauses the selected take, read from the model now rather than from `row`: the
    /// space shortcut's action can be the one SwiftUI installed for an earlier selection, which
    /// played the first take shown whatever was selected (seen 2026-09-24).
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
