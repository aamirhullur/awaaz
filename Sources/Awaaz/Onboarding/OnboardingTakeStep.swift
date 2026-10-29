import SwiftUI

/// Steps 4 and 5 on one page. Try it: a real field, focused on arrival so the focus guard sees an
/// editable field in the frontmost app; the step completes itself when the first take lands, as
/// history gains a row or, with the store closed, the field gains words. Done: the sentence that
/// landed, where the app lives now, and the way to Takes.
///
/// The landing changes the page in place: the
/// headings crossfade, the one field keeps its place and settles from the try-it height to the
/// sentence's, drawn over the menu bar strip so it uncovers it, and the strip fades in where it
/// rests. The field only ever holds the done step's room, drawing taller on the try-it step, so
/// nothing under it moves. After Skip the done step is a page of its own, without the field.
struct OnboardingTakeStep: View {
    @Bindable var model: OnboardingModel
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isTryIt: Bool {
        model.flow.step == .tryIt
    }

    var body: some View {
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
                    // Over the strip, which it uncovers as it settles from the try-it height.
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
        // The field, not the first button, takes the focus as the window becomes key, so the
        // take has an editable field to land in.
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

    /// How far the try-it field draws below the room it holds.
    private static let fieldOverhang =
        Brand.Window.onboardingFieldHeight - Brand.Window.onboardingDoneFieldHeight

    /// The one field: the sentence sets its room, hidden under the editor on the try-it step,
    /// and the field draws at the try-it height until the landing settles it.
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
