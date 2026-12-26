import SwiftUI

// ADR 0011 D189
struct OnboardingTakeStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isTryIt: Bool {
        model.flow.step == .tryIt
    }

    var body: some View {
        let _ = BenchCount.hit("OnboardingTakeStep")
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if isTryIt {
                    OnboardingHeading(
                        title: "Try it",
                        subtitle: model.hotkey.onboardingTryIt(toggles: model.toggles),
                        trailing: OnboardingLink(title: "Skip") {
                            withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                                model.skip()
                            }
                        }
                    )
                    .transition(.opacity)
                } else {
                    OnboardingHeading(
                        title: "That is the whole app.",
                        subtitle: model.hotkey.onboardingDone(toggles: model.toggles)
                    )
                    .transition(.opacity)
                }
            }
            if isTryIt || !model.flow.text.isEmpty {
                field
                    // ADR 0011 D190
                    .zIndex(1)
            }
            ZStack(alignment: .topLeading) {
                if isTryIt {
                    Text("The pill appears at the bottom of the screen. The words land here.")
                        .font(Brand.Font.historyMeta)
                        .tracking(Brand.Font.Tracking.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .padding(.top, Brand.Spacing.sm + Self.fieldOverhang)
                        .padding(.leading, Brand.Spacing.xxs)
                        .transition(.opacity)
                } else {
                    OnboardingMenuBarStrip()
                        .padding(.top, Brand.Window.onboardingStripTop)
                        .transition(.opacity)
                }
            }
        }
        // ADR 0005 D8
        .defaultFocus($isFocused, true)
        .onAppear {
            if isTryIt {
                isFocused = true
            }
        }
        .onChange(of: model.appState.history.rows.first?.id) {
            withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                model.historyChanged()
            }
        }
        .onChange(of: model.flow.text) { old, new in
            withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                model.textChanged(from: old, to: new)
            }
        }
    }

    private static let fieldOverhang =
        Brand.Window.onboardingFieldHeight - Brand.Window.onboardingDoneFieldHeight

    // ADR 0011 D191
    private var field: some View {
        Text(model.flow.text)
            .font(Brand.Font.settingsBody)
            .lineSpacing(Brand.Spacing.xxs)
            .foregroundStyle(Brand.Color.textPrimary)
            .textSelection(.enabled)
            .padding(.horizontal, Brand.Spacing.md)
            .padding(.vertical, Brand.Spacing.sm + Brand.Spacing.xxs)
            .frame(
                maxWidth: .infinity, minHeight: Brand.Window.onboardingDoneFieldHeight,
                alignment: .topLeading
            )
            .frame(height: isTryIt ? Brand.Window.onboardingDoneFieldHeight : nil, alignment: .top)
            .opacity(isTryIt ? 0 : 1)
            .allowsHitTesting(!isTryIt)
            .accessibilityHidden(isTryIt)
            .overlay(alignment: .top) {
                if isTryIt {
                    TextEditor(text: $model.flow.text)
                        .font(Brand.Font.settingsBody)
                        .foregroundStyle(Brand.Color.textPrimary)
                        .scrollContentBackground(.hidden)
                        .focused($isFocused)
                        .focusEffectDisabled()
                        .padding(.horizontal, Brand.Spacing.sm - 1)
                        .padding(.vertical, Brand.Spacing.sm + Brand.Spacing.xxs)
                        .frame(height: Brand.Window.onboardingFieldHeight)
                        .accessibilityLabel("Try it")
                        .transition(.opacity)
                }
            }
            .modifier(
                OnboardingField(
                    isFocused: isFocused && isTryIt,
                    drawnHeight: isTryIt ? Brand.Window.onboardingFieldHeight : nil))
    }
}
