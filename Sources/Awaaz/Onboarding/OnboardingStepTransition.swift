import SwiftUI

/// A page arriving and leaving: the incoming page slides in 16 pt from the side it travels from
/// as it fades in, the outgoing one slides 16 pt the other way as it fades out. Under Reduce
/// motion every change crossfades in place. The landing keeps its page and runs no transition;
/// OnboardingTakeStep changes it in place.
///
/// It reads the travel from the model as the transition runs rather than holding a copy: a
/// removed step keeps the transition it was last drawn with, which knows only the change that
/// brought it in, not the one taking it away.
struct OnboardingStepTransition: Transition {
    let model: OnboardingModel
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let slide = model.flow.travel.slide(reduceMotion: reduceMotion)
        // willAppear is -1 and didDisappear 1: in from the travel side, out against it.
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(x: -phase.value * slide * Brand.Window.onboardingStepSlide)
    }
}

extension Brand.Motion {
    /// A step change: stepChange, or its crossfade under Reduce motion.
    static func stepChange(reduceMotion: Bool) -> Animation {
        animation(stepChange, Reduced.stepChange, reduceMotion: reduceMotion)
    }
}
