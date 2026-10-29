import AwaazCore
import SwiftUI

/// Step 3: the key, drawn large, the link that records another, and the Globe key row while the
/// key uses Fn. A new key fades the glyphs, the copy and the Globe card in place.
struct OnboardingKeyStep: View {
    let model: OnboardingModel

    var body: some View {
        let hotkey = model.hotkey
        let grants = model.grants
        let recording = model.recorder.isRecording
        VStack(alignment: .leading, spacing: 0) {
            OnboardingHeading(
                title: "Your key",
                subtitle: recording
                    ? Settings.Hotkey.onboardingRecording
                    : hotkey.onboardingInstruction(toggles: model.toggles),
                link: OnboardingLink(title: Settings.Hotkey.onboardingSwitch(recording: recording))
                {
                    withAnimation(Brand.Motion.fade) {
                        model.switchKey()
                    }
                })
            OnboardingKeyCaps(hotkey: hotkey, recorder: model.recorder)
                .frame(maxWidth: .infinity)
                .padding(.top, Brand.Spacing.xs + Brand.Spacing.xxs)
                .padding(
                    .bottom, model.recorder.problem == nil ? Brand.Spacing.lg : Brand.Spacing.sm)
            if let problem = model.recorder.problem {
                Text(problem)
                    .font(Brand.Font.historyMeta)
                    .foregroundStyle(Brand.Color.danger)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, Brand.Spacing.lg)
                    .transition(.opacity)
            }
            if model.flow.showsGlobeRow(grants) {
                OnboardingCard {
                    OnboardingGlobeRow(model: model)
                }
                .transition(.opacity)
                if !grants.isGlobeKeyDone {
                    Text("This row turns green by itself when the setting changes.")
                        .font(Brand.Font.historyMeta)
                        .tracking(Brand.Font.Tracking.historyMeta)
                        .foregroundStyle(Brand.Color.textTertiary)
                        .padding(.top, Brand.Spacing.xs + Brand.Spacing.xxs)
                        .padding(.leading, Brand.Spacing.xxs)
                        .transition(.opacity)
                }
            }
        }
        // The card and the hint fade in and out where they stand as the setting changes.
        .animation(Brand.Motion.fade, value: grants.isGlobeKeyDone)
        .animation(Brand.Motion.fade, value: hotkey)
        .onDisappear { model.recorder.stop() }
    }
}
