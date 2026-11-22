import SwiftUI

// ADR 0011 D187
struct OnboardingStepTransition: Transition {
    let model: OnboardingModel
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let slide = model.flow.travel.slide(reduceMotion: reduceMotion)
        // ADR 0011 D188
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(x: -phase.value * slide * Brand.Window.onboardingStepSlide)
    }
}

extension Brand.Motion {
    static func stepChange(reduceMotion: Bool) -> Animation {
        animation(stepChange, Reduced.stepChange, reduceMotion: reduceMotion)
    }
}
