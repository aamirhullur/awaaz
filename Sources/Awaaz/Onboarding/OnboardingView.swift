import SwiftUI

/// The first launch window's content: the progress line, the step, and the buttons at the
/// bottom trailing corner, Back beside the primary one.
///
/// The step slides and fades as it changes while the progress line and the buttons stay where
/// they are, so they sit in a layer of their own over it. Each step lays itself out around a
/// hidden copy of its own chrome, so the outgoing and incoming steps overlap at their resting
/// frames and nothing reflows as the chrome comes and goes.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            page
                .id(model.flow.page)
                .transition(OnboardingStepTransition(model: model, reduceMotion: reduceMotion))
            chrome
        }
        .padding(Brand.Window.onboardingInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.Color.background)
    }

    /// The step with room held for the chrome it shows.
    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.flow.showsProgress {
                progress
                    .hidden()
                    .accessibilityHidden(true)
            }
            step
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if showsFooter {
                footer
                    .hidden()
                    .disabled(true)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The progress line and the buttons, outside the step's transition.
    private var chrome: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.flow.showsProgress {
                progress
                    .animation(Brand.Motion.fade, value: model.flow.step)
            }
            Spacer(minLength: 0)
            if showsFooter {
                footer
            }
        }
    }

    @ViewBuilder private var step: some View {
        switch model.flow.step {
        case .welcome: OnboardingWelcomeStep(model: model)
        case .permissions: OnboardingPermissionsStep(model: model)
        case .key: OnboardingKeyStep(model: model)
        case .tryIt, .done: OnboardingTakeStep(model: model)
        }
    }

    private var progress: some View {
        OnboardingProgress(step: model.flow.step)
            .padding(.bottom, Brand.Window.onboardingProgressBottom)
    }

    /// The welcome step has its button in the middle; the try-it step completes itself.
    private var showsFooter: Bool {
        model.flow.step != .welcome && model.flow.step != .tryIt
    }

    private var footer: some View {
        HStack(spacing: Brand.Spacing.sm) {
            Spacer()
            if model.flow.showsBack {
                // No Escape shortcut: Escape cancels a take, which the try-it step invites.
                Button("Back") {
                    withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                        model.back()
                    }
                }
            }
            trailingButtons
        }
        .buttonBorderShape(.capsule)
        .padding(.top, Brand.Spacing.md)
    }

    @ViewBuilder private var trailingButtons: some View {
        switch (model.flow.mode, model.flow.step) {
        case (.somethingChanged, _):
            primary("Done", action: model.finish)
        case (.firstLaunch, .permissions), (.firstLaunch, .key):
            primary("Continue") {
                withAnimation(Brand.Motion.stepChange(reduceMotion: reduceMotion)) {
                    model.advance()
                }
            }
        case (.firstLaunch, .done):
            Button("Open Takes", action: model.openTakes)
            primary("Done", action: model.finish)
        case (.firstLaunch, .welcome), (.firstLaunch, .tryIt):
            EmptyView()
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canContinue)
    }
}
