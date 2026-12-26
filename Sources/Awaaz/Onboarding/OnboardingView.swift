import SwiftUI

// ADR 0011 D193
struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let _ = BenchCount.hit("OnboardingView")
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

    private var showsFooter: Bool {
        model.flow.step != .welcome && model.flow.step != .tryIt
    }

    private var footer: some View {
        HStack(spacing: Brand.Spacing.sm) {
            Spacer()
            if model.flow.showsBack {
                // ADR 0011 D194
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
