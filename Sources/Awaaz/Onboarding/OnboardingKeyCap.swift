import AwaazCore
import SwiftUI

/// The chosen key drawn large, a cap per key as it is printed on the keyboard: the globe over
/// fn, the option glyph over option, a letter on its own. While a new key is recorded the caps
/// follow the modifiers held, and an empty dashed cap waits for the first.
struct OnboardingKeyCaps: View {
    let hotkey: AwaazCore.Settings.Hotkey
    let recorder: HotkeyRecorderModel

    var body: some View {
        let faces = recorder.isRecording ? recorder.held.sorted().map(\.face) : hotkey.faces
        HStack(spacing: Brand.Spacing.md) {
            if faces.isEmpty {
                OnboardingKeyCap(face: nil)
                    .transition(.opacity)
            }
            ForEach(Array(faces.enumerated()), id: \.offset) { _, face in
                OnboardingKeyCap(face: face)
                    .transition(.opacity)
            }
        }
        .animation(Brand.Motion.stateSwap, value: faces)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(recorder.isRecording ? "Recording a new key" : hotkey.keyName)
    }
}

/// One large key cap, or with no face the dashed one a recording waits on.
struct OnboardingKeyCap: View {
    let face: KeyCapFace?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: Brand.Window.onboardingKeyCapRadius, style: .continuous)
        VStack(spacing: Brand.Spacing.xs - 1) {
            if let face {
                if let symbol = face.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: Brand.Window.onboardingKeyCapSymbolSize))
                        .foregroundStyle(Brand.Color.textPrimary)
                        // The replace effect scales; Reduce motion keeps the fade alone.
                        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    Text(face.label)
                        .font(Brand.Font.onboardingKeyCap)
                        .foregroundStyle(Brand.Color.textSecondary)
                        .contentTransition(.opacity)
                } else {
                    Text(face.label)
                        .font(
                            .system(
                                size: face.label.count > 1
                                    ? Brand.Window.onboardingKeyCapSymbolSize - 6
                                    : Brand.Window.onboardingKeyCapSymbolSize + 4,
                                weight: .medium)
                        )
                        .foregroundStyle(Brand.Color.textPrimary)
                        .lineLimit(1)
                }
            } else {
                Text("press keys")
                    .font(Brand.Font.onboardingKeyCap)
                    .foregroundStyle(Brand.Color.textTertiary)
            }
        }
        .padding(.horizontal, Brand.Spacing.md)
        .frame(
            minWidth: Brand.Window.onboardingKeyCapSize,
            minHeight: Brand.Window.onboardingKeyCapSize,
            maxHeight: Brand.Window.onboardingKeyCapSize
        )
        .background(face == nil ? Color.clear : Brand.Window.onboardingControl, in: shape)
        .overlay {
            if face == nil {
                shape.strokeBorder(
                    Brand.Color.accent,
                    style: StrokeStyle(lineWidth: Brand.Panel.edgeWidth * 2, dash: [5, 4]))
            } else {
                shape.strokeBorder(Brand.Color.separator, lineWidth: Brand.Panel.edgeWidth)
            }
        }
        .background {
            if face != nil {
                shape.fill(Brand.Color.separator)
                    .offset(y: Brand.Window.onboardingKeyCapDepth)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(face?.spoken ?? "Waiting for keys")
    }
}
