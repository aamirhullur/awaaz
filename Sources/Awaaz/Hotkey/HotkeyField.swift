import AwaazCore
import SwiftUI

/// The push-to-talk key in Settings: its keys in small caps, which a click turns into a
/// recording of the next keys pressed. Escape or a second click ends it with the key as it was.
struct HotkeyField: View {
    @Environment(AppState.self) private var appState
    @State private var recorder = HotkeyRecorderModel()

    var body: some View {
        let defaultKey = AppFlavor.current.defaultSettings.hotkey
        VStack(alignment: .trailing, spacing: Brand.Spacing.xs) {
            HStack(spacing: Brand.Spacing.xs) {
                if !recorder.isRecording, appState.settings.hotkey != defaultKey {
                    Button {
                        appState.settings.hotkey = defaultKey
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Brand.Color.textTertiary)
                    .help("Use \(defaultKey.name) again")
                    .accessibilityLabel("Use \(defaultKey.name) again")
                    .accessibilityIdentifier("settings.keys.dictate.reset")
                }
                Button {
                    recorder.toggle(in: appState)
                } label: {
                    field
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    recorder.isRecording
                        ? "Recording a new key" : "Dictate key, \(appState.settings.hotkey.name)"
                )
                .accessibilityHint(recorder.isRecording ? "Escape cancels" : "Click to change")
                .accessibilityIdentifier("settings.keys.dictate")
            }
            if let problem = recorder.problem {
                Text(problem)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear { recorder.stop() }
    }

    private var field: some View {
        // A capsule like the shortcut recorders under it.
        let shape = Capsule(style: .continuous)
        return HStack(spacing: Brand.Spacing.xs) {
            if recorder.isRecording {
                if recorder.held.isEmpty {
                    Text("Press keys")
                        .foregroundStyle(Brand.Color.textTertiary)
                        .padding(.horizontal, Brand.Spacing.xs)
                } else {
                    caps(recorder.held.sorted().map(\.face))
                }
            } else {
                caps(appState.settings.hotkey.faces)
            }
        }
        .font(Brand.Font.historyMeta)
        .padding(.vertical, Brand.Spacing.xxs + 1)
        .padding(.horizontal, Brand.Spacing.sm)
        .frame(minWidth: 120, minHeight: 26)
        .background(Brand.Color.surfaceElevated, in: shape)
        .overlay {
            shape.strokeBorder(
                recorder.isRecording ? Brand.Color.accent : Brand.Color.separator,
                lineWidth: recorder.isRecording ? 1.5 : Brand.Panel.edgeWidth)
        }
        .contentShape(shape)
        .animation(Brand.Motion.stateSwap, value: recorder.isRecording)
    }

    private func caps(_ faces: [KeyCapFace]) -> some View {
        ForEach(faces, id: \.self) { face in
            SmallKeyCap(face: face)
        }
    }
}

/// One key in a small cap: a modifier's glyph and name, or an ordinary key's character.
struct SmallKeyCap: View {
    let face: KeyCapFace

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.Radius.xs, style: .continuous)
        HStack(spacing: Brand.Spacing.xxs) {
            if let symbol = face.symbol {
                Image(systemName: symbol)
                    .imageScale(.small)
            }
            Text(face.symbol == nil ? face.label : face.spoken.lowercased())
                .fontWeight(face.symbol == nil ? .semibold : .regular)
        }
        .foregroundStyle(Brand.Color.textPrimary)
        .padding(.horizontal, Brand.Spacing.xs + Brand.Spacing.xxs)
        .padding(.vertical, Brand.Spacing.xxs)
        .background(Brand.Color.well, in: shape)
        .overlay { shape.strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth) }
        .accessibilityElement()
        .accessibilityLabel(face.spoken)
    }
}
